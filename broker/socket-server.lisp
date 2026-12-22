;;;; One socket for each owner: which are open, their connections, and lines in and out.
;;;;
;;;; Who may do what with a descriptor:
;;;;
;;;; - The accept thread owns its listener, and each connection until that has a
;;;;   thread of its own, which then owns it. Only the owner reads, writes and closes the socket,
;;;;   once.
;;;; - Another thread may only shut it down and mark the connection ended, while it holds the
;;;;   lock and the connection is still registered (SHUT-DOWN and the cut-off). The owner forgets
;;;;   and closes it in one hold of the lock. So nobody shuts down a number that has come to mean
;;;;   another file. ENDED is set by the owner, and under the socket lock by another thread in
;;;;   SHUT-DOWN and the cut-off.
;;;; - To have something written, another thread leaves it in the connection's outbox (POST), and
;;;;   wakes the owner with a byte in the connection's pipe. Both only under the lock, and while
;;;;   the connection is registered. The owner takes the whole outbox and the byte in one hold of
;;;;   the lock, and closes both ends of the pipe together with the socket. So the pipe has one
;;;;   byte while the outbox has a message, and else none.
;;;; - The one lock guards the table of open sockets, the connections of each, and the outbox and
;;;;   pipe of each connection. Nothing under it can wait for a client or another thread: no read
;;;;   or write of a socket, and no function of the caller. The pipe's one byte always has room
;;;;   when it is written, and is there when it is read.
;;;; - Nobody waits for a thread. One that is busy in the handler finds out when it next asks
;;;;   for a line or answers, and its descriptors stay its own until then.

(defpackage #:postal-broker/socket-server
  (:use #:cl)
  (:import-from #:postal-broker/core/launch-id
                #:launch-id #:launch-id-text #:launch-directory #:*socket-name*)
  (:import-from #:postal-broker/core/protocol
                #:message-line #:protocol-error #:make-protocol-error #:closes-connection-p)
  (:import-from #:postal-broker/condition-text #:condition-text)
  (:import-from #:sb-bsd-sockets
                #:local-socket #:socket-file-descriptor #:socket-bind #:socket-listen
                #:socket-accept #:socket-send #:socket-shutdown #:socket-close)
  (:export #:make-socket-server #:open-launch-socket #:close-launch-socket
           #:socket-open-p #:open-launches #:listener-owners #:owner-text
           #:next-line #:answer #:post #:end-connection #:cut-off
           #:connection-role #:socket-server-answer-limit #:socket-place))

(in-package #:postal-broker/socket-server)

(defconstant +backlog+ 128)
(defconstant +connection-limit+ 64)
(defconstant +line-limit+ (* 1024 1024)
  "The octets that a line may have, without its newline.")

(defstruct (socket-server (:constructor %make-socket-server) (:predicate nil) (:copier nil))
  (runtime-directory nil :type string :read-only t)
  (handler nil :type function :read-only t)
  (report nil :type function :read-only t)
  (hello-limit nil :type real :read-only t)
  (answer-limit nil :type real :read-only t)
  (outbox-events 1000 :type real :read-only t)
  (outbox-bytes (* 8 1024 1024) :type real :read-only t)
  (lock (sb-thread:make-mutex :name "postal sockets") :read-only t)
  (listeners (make-hash-table :test #'equal) :read-only t))

(defstruct (listener (:predicate nil) (:copier nil))
  (owner nil :read-only t)
  (socket nil :type local-socket :read-only t)
  (connections '() :type list))

(defun owner-text (owner)
  "The text that keys OWNER's listener: a launch ID's text, or the keyword's name."
  (if (typep owner 'launch-id)
      (launch-id-text owner)
      (ecase owner
        (:human "human")
        (:admin "admin"))))

(deftype octets () '(simple-array (unsigned-byte 8) (*)))

(defun make-octets (length)
  (make-array length :element-type '(unsigned-byte 8)))

(defstruct (connection (:predicate nil) (:copier nil))
  "The octets of BUFFER from START to FILL have arrived and are not read yet. HELLO-DEADLINE is
NIL once the first line has arrived. Closing the listener or cutting off the connection sets
ENDED from another thread, under the socket lock. OUTBOX has the posted messages, the newest
first, and WAKE-INPUT and WAKE-OUTPUT are the ends of the pipe that announces them. ROLE is that
of the accepted hello, NIL before one."
  (server nil :type socket-server :read-only t)
  (socket nil :type local-socket :read-only t)
  (wake-input nil :type fixnum :read-only t)
  (wake-output nil :type fixnum :read-only t)
  (outbox '() :type list)
  (outbox-count 0 :type fixnum)
  (outbox-bytes 0 :type fixnum)
  (hello-deadline nil :type (or null real))
  (role nil :type (member nil :adapter :hook :human :admin))
  (ended nil :type boolean)
  (buffer (make-octets 0) :type octets)
  (start 0 :type fixnum)
  (fill 0 :type fixnum))

(defun make-socket-server (runtime-directory handler report
                           &key (hello-limit 5) (answer-limit 5)
                             (outbox-events 1000) (outbox-bytes (* 8 1024 1024)))
  "A server without any open socket. HANDLER is called with an owner and a connection, in a
thread of its own for each connection, and loops over NEXT-LINE and ANSWER. The connection
closes when it returns or fails. REPORT is called with an owner and a text, from any thread,
when a handler or a whole listener's socket fails. The limits are in seconds: for the first line,
counted from the moment that the connection was accepted, and for a client to take an answer.
OUTBOX-EVENTS and OUTBOX-BYTES bound a bounded POST's outbox."
  (%make-socket-server :runtime-directory runtime-directory :handler handler :report report
                       :hello-limit hello-limit :answer-limit answer-limit
                       :outbox-events outbox-events :outbox-bytes outbox-bytes))

(defmacro with-lock ((server) &body body)
  `(sb-thread:with-mutex ((socket-server-lock ,server)) ,@body))

(defun report (server listener problem condition)
  "Never fails: when REPORT itself does, there is nobody left to tell."
  (handler-case (funcall (socket-server-report server) (listener-owner listener)
                         (format nil "~A: ~A" problem (condition-text condition)))
    (serious-condition () nil)))

(defmacro reason-of (&body body)
  "NIL, or the text of the error that ended BODY."
  `(handler-case (progn ,@body nil)
     (error (condition) (condition-text condition))))

(defun start-thread (kind listener work)
  (sb-thread:make-thread work :name (format nil "postal ~A ~A" kind
                                            (owner-text (listener-owner listener)))))

(defun close-descriptor (socket)
  "Linux frees the number even when close fails, so the garbage collector must never close it
again."
  (sb-ext:cancel-finalization socket)
  (ignore-errors (socket-close socket)))

;;; Waiting

(defun deadline (seconds)
  (+ (get-internal-real-time) (* seconds internal-time-units-per-second)))

(sb-alien:define-alien-type pollfd
  (sb-alien:struct pollfd
    (descriptor sb-alien:int)
    (events sb-alien:short)
    (returned-events sb-alien:short)))

(defconstant +poll-in+ 1)
(defconstant +poll-out+ 4)

(defun poll-once (socket events pipe milliseconds)
  "Wait for EVENTS of the descriptor SOCKET and for a byte in PIPE, which -1 leaves out. Return
:PIPE, :SOCKET, or NIL when the time is over or a signal came, as from the garbage collector. A
hangup or a failure of the socket also counts as ready."
  (sb-alien:with-alien ((polled (sb-alien:array pollfd 2)))
    (flet ((watch (index descriptor events)
             (let ((entry (sb-alien:deref polled index)))
               (setf (sb-alien:slot entry 'descriptor) descriptor
                     (sb-alien:slot entry 'events) events
                     (sb-alien:slot entry 'returned-events) 0)))
           (ready-p (index)
             (/= 0 (sb-alien:slot (sb-alien:deref polled index) 'returned-events))))
      (watch 0 socket events)
      (watch 1 pipe +poll-in+)
      (let* ((count (sb-alien:alien-funcall
                     (sb-alien:extern-alien "poll" (function sb-alien:int (sb-alien:* pollfd)
                                                             sb-alien:unsigned-long
                                                             sb-alien:int))
                     (sb-alien:cast polled (sb-alien:* pollfd)) 2 milliseconds))
             (errno (sb-alien:get-errno)))
        (cond ((plusp count) (if (ready-p 1) :pipe :socket))
              ((and (minusp count) (/= errno sb-posix:eintr))
               (error "poll failed: ~A" (sb-int:strerror errno))))))))

(defun wait-until-usable (connection direction deadline)
  "Return :SOCKET when the socket can be read or written, or has been shut down. For :INPUT, a
message in the outbox also ends the wait, and comes first: :PIPE. NIL after DEADLINE, even if
there is something. Without a deadline there is no limit."
  (loop with socket = (socket-file-descriptor (connection-socket connection))
        for left = (and deadline (- deadline (get-internal-real-time)))
        while (or (null left) (plusp left))
        thereis (let ((milliseconds (if left
                                        (ceiling (* 1000 left) internal-time-units-per-second)
                                        -1)))
                  (ecase direction
                    (:input (poll-once socket +poll-in+ (connection-wake-input connection)
                                       milliseconds))
                    (:output (poll-once socket +poll-out+ -1 milliseconds))))))

(defmacro unless-client-left (&body body)
  "The value of BODY, or NIL when a system call in it fails because the client has gone."
  `(handler-case (progn ,@body)
     ((or sb-posix:syscall-error sb-bsd-sockets:socket-error) (condition)
       (unless (member (etypecase condition
                         (sb-posix:syscall-error (sb-posix:syscall-errno condition))
                         (sb-bsd-sockets:socket-error
                          (sb-bsd-sockets::socket-error-errno condition)))
                       (list sb-posix:epipe sb-posix:econnreset))
         (error condition)))))

;;; Answers

(defun octets-of (answer)
  "ANSWER, an answer or a line of octets, as a line of octets with its newline."
  (let ((line (if (typep answer 'octets) answer (message-line answer))))
    (replace (make-array (1+ (length line)) :element-type '(unsigned-byte 8)
                                            :initial-element (char-code #\Newline))
             line)))

(defun write-octets (connection octets)
  "True when the client took all OCTETS in time. One deadline covers every part."
  (loop with deadline = (deadline (socket-server-answer-limit (connection-server connection)))
        with sent = 0
        do (incf sent (or (socket-send (connection-socket connection)
                                       (subseq octets sent (min (length octets) (+ sent 65536)))
                                       nil :nosignal t :dontwait t)
                          0))
        until (= sent (length octets))
        always (wait-until-usable connection :output deadline)))

(defun end-connection (connection)
  "Make NEXT-LINE return NIL from now on. The connection's own thread may call this; another
thread sets ENDED under the socket lock in SHUT-DOWN and the cut-off."
  (setf (connection-ended connection) t))

(defun answer (connection answer)
  "Send ANSWER, a result or error of the protocol or a posted message, and return true while the
connection goes on. It ends with an error that closes connections, and when the client has left
or takes too long. True means that the system has the whole line, not that the client has read
it. Only the connection's own thread may call this."
  (let ((goes-on (and (not (connection-ended connection))
                      (unless-client-left (write-octets connection (octets-of answer)))
                      (not (and (typep answer 'protocol-error) (closes-connection-p answer))))))
    (unless goes-on
      (end-connection connection))
    goes-on))

;;; Lines

(defun make-room (connection)
  "Move the unread octets to a new buffer when this one is full, or drop it when all are read.
The new one has room for as many again, so that the cost of moving stays in proportion to what
arrives. But it never has room for more than the longest line and its newline."
  (let* ((start (connection-start connection))
         (fill (connection-fill connection))
         (unread (- fill start)))
    (when (or (zerop unread) (= fill (length (connection-buffer connection))))
      (setf (connection-buffer connection)
            (replace (make-octets (min (1+ +line-limit+) (max 4096 (* 2 unread))))
                     (connection-buffer connection) :start2 start :end2 fill)
            (connection-start connection) 0
            (connection-fill connection) unread))))

(defun receive (connection)
  "Add what has arrived to the buffer. NIL when nothing will come any more."
  (make-room connection)
  (let* ((buffer (connection-buffer connection))
         (fill (connection-fill connection))
         (count (unless-client-left
                  (sb-sys:with-pinned-objects (buffer)
                    (sb-posix:read (socket-file-descriptor (connection-socket connection))
                                   (sb-sys:sap+ (sb-sys:vector-sap buffer) fill)
                                   (- (length buffer) fill))))))
    (and count
         (plusp count)
         (incf (connection-fill connection) count))))

(defun take-line (connection newline)
  (prog1 (subseq (connection-buffer connection) (connection-start connection) newline)
    (setf (connection-start connection) (1+ newline)
          (connection-hello-deadline connection) nil)))

;;; The outbox

(defun move-wake-byte (system-call descriptor)
  "Read or write the one byte that means that the outbox has a message. The caller holds the lock."
  (let ((byte (make-octets 1)))
    (sb-sys:with-pinned-objects (byte)
      (funcall system-call descriptor (sb-sys:vector-sap byte) 1))))

(defun cut-off-connection (connection)
  "Empty CONNECTION's outbox, mark it ended and shut its socket down. The caller holds the
lock. It never waits for the client."
  (when (connection-outbox connection)
    (move-wake-byte #'sb-posix:read (connection-wake-input connection)))
  (setf (connection-outbox connection) '()
        (connection-outbox-count connection) 0
        (connection-outbox-bytes connection) 0
        (connection-ended connection) t)
  (reason-of (socket-shutdown (connection-socket connection) :direction :io))
  nil)

(defun cut-off (server owner connection)
  "Empty CONNECTION's outbox, end it and shut its socket down, for the publisher to drop a
subscriber. CONNECTION must be one of OWNER's. It never waits for the client."
  (with-lock (server)
    (let ((listener (find-listener server owner)))
      (when (and listener (member connection (listener-connections listener)))
        (cut-off-connection connection))))
  nil)

(defun take-outbox (connection)
  "Empty the outbox, and return its messages, the oldest first. The bound counts what is queued
and not yet taken; a taken batch being written is not counted."
  (with-lock ((connection-server connection))
    (let ((messages
            (when (connection-outbox connection)
              (move-wake-byte #'sb-posix:read (connection-wake-input connection))
              (reverse (shiftf (connection-outbox connection) '())))))
      (setf (connection-outbox-count connection) 0
            (connection-outbox-bytes connection) 0)
      messages)))

(defun write-outbox (connection)
  "Send the posted messages, until the connection ends."
  (loop for message in (take-outbox connection)
        while (answer connection message)))

;;; The next line

(defun next-line (connection)
  "The octets of the client's next line, or NIL when the connection has ended: the client has
left, the listener was closed, or the client broke a limit, which this answers. Until it has a line
it also sends what was posted, and does so before it returns one that has already arrived. After
the first line it waits without limit. A line that was found just before the close may still come
back after it. Only the connection's own thread may call this."
  (loop with searched = 0               ; of the unread octets
        do (write-outbox connection)
        until (connection-ended connection)
        do (let ((newline (position (char-code #\Newline) (connection-buffer connection)
                                    :start (+ (connection-start connection) searched)
                                    :end (connection-fill connection))))
             (when newline
               (return (take-line connection newline)))
             (setf searched (- (connection-fill connection) (connection-start connection)))
             (if (> searched +line-limit+)
                 (answer connection (make-protocol-error
                                     :too-long (format nil "a line may have ~D octets"
                                                       +line-limit+)))
                 (ecase (wait-until-usable connection :input
                                           (connection-hello-deadline connection))
                   (:pipe)              ; the next round sends the outbox
                   (:socket (unless (receive connection)
                              (end-connection connection)))
                   ((nil) (answer connection
                                  (make-protocol-error
                                   :hello-required "no message arrived in time"))))))))

;;; Which sockets are open

(defun find-listener (server owner)
  "The caller holds the lock."
  (gethash (owner-text owner) (socket-server-listeners server)))

(defun registered-p (server listener)
  "The caller holds the lock. The owner may have another listener by now."
  (eq listener (find-listener server (listener-owner listener))))

(defun socket-open-p (server owner)
  (with-lock (server)
    (and (find-listener server owner) t)))

(defun listener-owners (server)
  "Every open listener's owner, launch or not."
  (with-lock (server)
    (loop for listener being the hash-values of (socket-server-listeners server)
          collect (listener-owner listener))))

(defun open-launches (server)
  "The IDs of the launches whose socket is open."
  (with-lock (server)
    (loop for listener being the hash-values of (socket-server-listeners server)
          for owner = (listener-owner listener)
          when (typep owner 'launch-id)
            collect owner)))

;;; Connections

(defun release-connection (server listener connection)
  "Free the connection's place, if it has one, and close it, so that the place is free when the
client sees the end."
  (with-lock (server)
    (setf (listener-connections listener)
          (remove connection (listener-connections listener)))
    (close-descriptor (connection-socket connection))
    (dolist (end (list (connection-wake-input connection) (connection-wake-output connection)))
      (ignore-errors (sb-posix:close end)))))

(defun serve-connection (server listener connection)
  "What the connection's thread does."
  (unwind-protect
       (handler-case (funcall (socket-server-handler server)
                              (listener-owner listener) connection)
         (serious-condition (condition)
           (report server listener "a connection failed" condition)))
    (release-connection server listener connection)))

(defun register-connection (server listener connection)
  "True, or the reason that it got no place: :CLOSED or :FULL."
  (with-lock (server)
    (cond ((not (registered-p server listener)) :closed)
          ((>= (length (listener-connections listener)) +connection-limit+) :full)
          (t (push connection (listener-connections listener))
             t))))

(defun refuse-connection (connection)
  "One attempt to say why, which never waits. A new socket has room for it."
  (ignore-errors
   (socket-send (connection-socket connection)
                (octets-of (make-protocol-error :too-many-connections
                                                (format nil "a launch can have ~D connections"
                                                        +connection-limit+)))
                nil :nosignal t :dontwait t)))

(defun connection-for (server socket)
  "A connection for SOCKET, just accepted, with a pipe of its own."
  (multiple-value-bind (wake-input wake-output) (sb-posix:pipe)
    (make-connection :server server :socket socket
                     :wake-input wake-input :wake-output wake-output
                     :hello-deadline (deadline (socket-server-hello-limit server)))))

(defun place-connection (server listener connection)
  "Give CONNECTION a place and a thread, or close it. True while the listener is open."
  (let ((place (register-connection server listener connection)))
    (if (eq place t)
        (handler-case (start-thread "connection" listener
                                    (lambda ()
                                      (serve-connection server listener connection)))
          (serious-condition (condition)
            (release-connection server listener connection)
            (report server listener "a connection got no thread" condition)))
        (unwind-protect (when (eq place :full)
                          (refuse-connection connection))
          (release-connection server listener connection)))
    (not (eq place :closed))))

(defun take-connection (server listener socket)
  "Serve SOCKET, just accepted, or close it. True while the listener is open, as far as is known."
  (let ((connection (handler-case (connection-for server socket)
                      (serious-condition (condition)
                        (close-descriptor socket)
                        (report server listener "a connection got no pipe" condition)
                        nil))))
    (or (null connection)
        (place-connection server listener connection))))

(defun line-size (message)
  "The octets of MESSAGE's line, without its newline."
  (length (if (typep message 'octets) message (message-line message))))

(defun post (server owner connection message &key bounded)
  "Leave MESSAGE, a wake or a line of octets for example, for CONNECTION's own thread to send
as soon as it is not busy. Return NIL, :OVERFLOWED, or the reason when CONNECTION is no longer one
of the owner's. With BOUNDED, an outbox that would pass its count or byte bound is emptied and the
connection is shut down. NIL does not mean that the client gets it: the connection may end first.
Any thread may call this, and it never waits for a client."
  (let ((size (and bounded (line-size message))))
    (with-lock (server)
      (let ((listener (find-listener server owner)))
        (cond ((not (and listener
                         (member connection (listener-connections listener))))
               "the connection has gone")
              ((and bounded
                    (or (> (1+ (connection-outbox-count connection))
                           (socket-server-outbox-events server))
                        (> (+ (connection-outbox-bytes connection) size)
                           (socket-server-outbox-bytes server))))
               (cut-off-connection connection)
               :overflowed)
              (t (unless (connection-outbox connection)
                   (move-wake-byte #'sb-posix:write (connection-wake-output connection)))
                 (push message (connection-outbox connection))
                 (incf (connection-outbox-count connection))
                 (incf (connection-outbox-bytes connection) (or size 0))
                 nil))))))

;;; Listeners

(defun shut-down (server listener)
  "Forget LISTENER and wake each thread that waits on one of its sockets. A failure stops
nothing. Return the reasons of all. The caller holds the lock."
  (remhash (owner-text (listener-owner listener))
           (socket-server-listeners server))
  (flet ((wake (socket)
           (reason-of (socket-shutdown socket :direction :io))))
    (remove nil (cons (wake (listener-socket listener))
                      (loop for connection in (listener-connections listener)
                            do (setf (connection-ended connection) t)
                            collect (wake (connection-socket connection)))))))

(defun accept-connections (server listener)
  "What the accept thread does. When it ends without having been told to, the listener's owner
must not look open: the next check opens it again."
  (let ((accepting (listener-socket listener))
        (problem nil)
        (untold nil))
    (unwind-protect
         (handler-case (loop for socket = (socket-accept accepting)
                             while (or (null socket) ; interrupted
                                       (take-connection server listener socket)))
           (serious-condition (condition)
             (setf problem condition)))
      (with-lock (server)
        (when (registered-p server listener)
          (setf untold t)
          (shut-down server listener))
        (close-descriptor accepting))
      (when untold
        (report server listener "the socket no longer accepts connections" problem)))))

(defun delete-stale-socket (path)
  (handler-case (sb-posix:unlink path)
    (sb-posix:syscall-error (condition)
      (unless (= (sb-posix:syscall-errno condition) sb-posix:enoent)
        (error condition)))))

(defun socket-place (owner runtime-directory)
  "The directory and file name of OWNER's socket."
  (if (typep owner 'launch-id)
      (values (launch-directory owner runtime-directory) *socket-name*)
      (ecase owner
        (:human (values runtime-directory "human.sock"))
        (:admin (values runtime-directory "admin.sock")))))

(defun listen-in (directory-descriptor name)
  "A listening socket named NAME in the open directory. Each path leads through the descriptor,
so a link in place of the directory is never followed."
  (let ((path (format nil "/proc/self/fd/~D/~A" directory-descriptor name))
        (socket (make-instance 'local-socket :type :stream))
        (listening nil))
    (unwind-protect
         (progn
           (delete-stale-socket path)
           ;; Linux gives the file the mode of the socket, less the umask. So it is never open to
           ;; others, and the umask, which all threads share, stays as it is. The second call
           ;; gives back what the umask took.
           (sb-posix:fchmod (socket-file-descriptor socket) #o600)
           (socket-bind socket path)
           (sb-posix:chmod path #o600)
           (socket-listen socket +backlog+)
           (setf listening t)
           socket)
      (unless listening
        (close-descriptor socket)))))

(defun open-listener (directory name)
  (let ((descriptor (sb-posix:open directory (logior sb-posix:o-directory sb-posix:o-nofollow))))
    (unwind-protect (listen-in descriptor name)
      (sb-posix:close descriptor))))

(defun register-listener (server owner socket)
  "Start to accept connections. The caller holds the lock, so the thread cannot end before it is
registered."
  (let ((key (owner-text owner))
        (entry (make-listener :owner owner :socket socket)))
    (handler-bind ((serious-condition (lambda (condition)
                                        (declare (ignore condition))
                                        (close-descriptor socket))))
      (start-thread "accept" entry
                    (lambda () (accept-connections server entry))))
    (setf (gethash key (socket-server-listeners server)) entry)))

(defun open-launch-socket (server owner)
  "NIL when OWNER's socket is open now, or else the reason that it is not. One that is open
already stays as it is. A stale socket is replaced, but a missing directory is not created."
  (with-lock (server)
    (unless (find-listener server owner)
      (multiple-value-bind (directory name)
          (socket-place owner (socket-server-runtime-directory server))
        (reason-of
          (register-listener server owner (open-listener directory name)))))))

(defun close-launch-socket (server owner)
  "Wake and end the threads that wait on the owner's sockets, without waiting for them. Whatever
fails, the owner is no longer open. Return NIL, or the reasons of what failed. The file stays."
  (with-lock (server)
    (let* ((listener (find-listener server owner))
           (reasons (and listener (shut-down server listener))))
      (and reasons
           (format nil "~{~A~^; ~}" reasons)))))

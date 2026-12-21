;;;; One socket for each launch: which are open, their connections, and lines in and out.
;;;;
;;;; Who may do what with a descriptor:
;;;;
;;;; - The accept thread owns its launch's listener, and each connection until that has a
;;;;   thread of its own, which then owns it. Only the owner reads, writes and closes it, once.
;;;; - Another thread may only shut it down, while it holds the lock and the socket is still
;;;;   registered. The owner forgets and closes it in one hold of the lock. So nobody shuts
;;;;   down a number that has come to mean another file.
;;;; - The one lock guards the table of open sockets and the connections of each. Nothing under it
;;;;   can wait for a client or another thread: no read, no write, and no function of the caller.
;;;; - Nobody waits for a thread. One that is busy in the handler finds out when it next asks
;;;;   for a line or answers, and its descriptor stays its own until then.

(defpackage #:postal-broker/socket-server
  (:use #:cl)
  (:import-from #:postal-broker/core/launch-id
                #:launch-id-text #:launch-directory #:*socket-name*)
  (:import-from #:postal-broker/core/protocol
                #:message-line #:protocol-error #:make-protocol-error #:closes-connection-p)
  (:import-from #:postal-broker/condition-text #:condition-text)
  (:import-from #:sb-bsd-sockets
                #:local-socket #:socket-file-descriptor #:socket-bind #:socket-listen
                #:socket-accept #:socket-send #:socket-shutdown #:socket-close)
  (:export #:make-socket-server #:open-launch-socket #:close-launch-socket
           #:socket-open-p #:open-launches #:next-line #:answer #:end-connection
           #:socket-server-answer-limit))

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
  (lock (sb-thread:make-mutex :name "postal sockets") :read-only t)
  (launch-sockets (make-hash-table :test #'equal) :read-only t))

(defstruct (launch-socket (:predicate nil) (:copier nil))
  (launch-id nil :read-only t)
  (listener nil :type local-socket :read-only t)
  (connections '() :type list))

(deftype octets () '(simple-array (unsigned-byte 8) (*)))

(defun make-octets (length)
  (make-array length :element-type '(unsigned-byte 8)))

(defstruct (connection (:predicate nil) (:copier nil))
  "The octets of BUFFER from START to FILL have arrived and are not read yet. HELLO-DEADLINE is
NIL once the first line has arrived. Closing the launch sets ENDED from another thread."
  (socket nil :type local-socket :read-only t)
  (answer-limit nil :type real :read-only t)
  (hello-deadline nil :type (or null real))
  (ended nil :type boolean)
  (buffer (make-octets 0) :type octets)
  (start 0 :type fixnum)
  (fill 0 :type fixnum))

(defun make-socket-server (runtime-directory handler report
                           &key (hello-limit 5) (answer-limit 5))
  "A server without any open socket. HANDLER is called with a launch ID and a connection, in a
thread of its own for each connection, and loops over NEXT-LINE and ANSWER. The connection
closes when it returns or fails. REPORT is called with a launch ID and a text, from any thread,
when a handler or a whole launch's socket fails. The limits are in seconds: for the first line,
counted from the moment that the connection was accepted, and for a client to take an answer."
  (%make-socket-server :runtime-directory runtime-directory :handler handler :report report
                       :hello-limit hello-limit :answer-limit answer-limit))

(defmacro with-lock ((server) &body body)
  `(sb-thread:with-mutex ((socket-server-lock ,server)) ,@body))

(defun report (server launch-socket problem condition)
  "Never fails: when REPORT itself does, there is nobody left to tell."
  (handler-case (funcall (socket-server-report server) (launch-socket-launch-id launch-socket)
                         (format nil "~A: ~A" problem (condition-text condition)))
    (serious-condition () nil)))

(defmacro reason-of (&body body)
  "NIL, or the text of the error that ended BODY."
  `(handler-case (progn ,@body nil)
     (error (condition) (condition-text condition))))

(defun start-thread (kind launch-socket work)
  (sb-thread:make-thread work :name (format nil "postal ~A ~A" kind
                                            (launch-id-text (launch-socket-launch-id
                                                             launch-socket)))))

(defun close-descriptor (socket)
  "Linux frees the number even when close fails, so the garbage collector must never close it
again."
  (sb-ext:cancel-finalization socket)
  (ignore-errors (socket-close socket)))

;;; Waiting

(defun deadline (seconds)
  (+ (get-internal-real-time) (* seconds internal-time-units-per-second)))

(defun wait-until-usable (connection direction deadline)
  "True when the socket can be read or written, or has been shut down. NIL after DEADLINE, even
if it can. Without a deadline there is no limit."
  (let ((seconds (and deadline
                      (/ (- deadline (get-internal-real-time)) internal-time-units-per-second))))
    (and (or (null seconds) (plusp seconds))
         (sb-sys:wait-until-fd-usable (socket-file-descriptor (connection-socket connection))
                                      direction seconds nil))))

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
  (let ((line (message-line answer)))
    (replace (make-array (1+ (length line)) :element-type '(unsigned-byte 8)
                                            :initial-element (char-code #\Newline))
             line)))

(defun write-octets (connection octets)
  "True when the client took all OCTETS in time. One deadline covers every part."
  (loop with deadline = (deadline (connection-answer-limit connection))
        with sent = 0
        do (incf sent (or (socket-send (connection-socket connection)
                                       (subseq octets sent (min (length octets) (+ sent 65536)))
                                       nil :nosignal t :dontwait t)
                          0))
        until (= sent (length octets))
        always (wait-until-usable connection :output deadline)))

(defun end-connection (connection)
  "Make NEXT-LINE return NIL from now on. Only the connection's own thread may call this."
  (setf (connection-ended connection) t))

(defun answer (connection answer)
  "Send ANSWER, a result or error of the protocol, and return true while the connection goes on.
It ends with an error that closes connections, and when the client has left or takes too long.
True means that the system has the whole answer, not that the client has read it. Only the
connection's own thread may call this."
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

(defun next-line (connection)
  "The octets of the client's next line, or NIL when the connection has ended: the client has
left, the launch was closed, or the client broke a limit, which this answers. After the first
line it waits without limit. A line that was found just before the close may still come back
after it. Only the connection's own thread may call this."
  (loop with searched = 0               ; of the unread octets
        until (connection-ended connection)
        do (let ((newline (position (char-code #\Newline) (connection-buffer connection)
                                    :start (+ (connection-start connection) searched)
                                    :end (connection-fill connection))))
             (when newline
               (return (take-line connection newline)))
             (setf searched (- (connection-fill connection) (connection-start connection)))
             (cond ((> searched +line-limit+)
                    (answer connection (make-protocol-error
                                        :too-long (format nil "a line may have ~D octets"
                                                          +line-limit+))))
                   ((not (wait-until-usable connection :input
                                            (connection-hello-deadline connection)))
                    (answer connection (make-protocol-error
                                        :hello-required "no message arrived in time")))
                   ((not (receive connection))
                    (end-connection connection))))))

;;; Which sockets are open

(defun find-launch-socket (server launch-id)
  "The caller holds the lock."
  (gethash (launch-id-text launch-id) (socket-server-launch-sockets server)))

(defun registered-p (server launch-socket)
  "The caller holds the lock. The launch may have another socket by now."
  (eq launch-socket (find-launch-socket server (launch-socket-launch-id launch-socket))))

(defun socket-open-p (server launch-id)
  (with-lock (server)
    (and (find-launch-socket server launch-id) t)))

(defun open-launches (server)
  "The IDs of the launches whose socket is open."
  (with-lock (server)
    (loop for launch-socket being the hash-values of (socket-server-launch-sockets server)
          collect (launch-socket-launch-id launch-socket))))

;;; Connections

(defun release-connection (server launch-socket connection)
  "Free the connection's place and close it, so that the place is free when the client sees the
end."
  (with-lock (server)
    (setf (launch-socket-connections launch-socket)
          (remove connection (launch-socket-connections launch-socket)))
    (close-descriptor (connection-socket connection))))

(defun serve-connection (server launch-socket connection)
  "What the connection's thread does."
  (unwind-protect
       (handler-case (funcall (socket-server-handler server)
                              (launch-socket-launch-id launch-socket) connection)
         (serious-condition (condition)
           (report server launch-socket "a connection failed" condition)))
    (release-connection server launch-socket connection)))

(defun register-connection (server launch-socket connection)
  "True, or the reason that it got no place: :CLOSED or :FULL."
  (with-lock (server)
    (cond ((not (registered-p server launch-socket)) :closed)
          ((>= (length (launch-socket-connections launch-socket)) +connection-limit+) :full)
          (t (push connection (launch-socket-connections launch-socket))
             t))))

(defun refuse-connection (connection)
  "One attempt to say why, which never waits. A new socket has room for it."
  (ignore-errors
   (socket-send (connection-socket connection)
                (octets-of (make-protocol-error :too-many-connections
                                                (format nil "a launch can have ~D connections"
                                                        +connection-limit+)))
                nil :nosignal t :dontwait t)))

(defun take-connection (server launch-socket socket)
  "Give SOCKET, just accepted, a place and a thread, or close it. True while the launch is open."
  (let* ((connection (make-connection
                      :socket socket :answer-limit (socket-server-answer-limit server)
                      :hello-deadline (deadline (socket-server-hello-limit server))))
         (place (register-connection server launch-socket connection)))
    (if (eq place t)
        (handler-case (start-thread "connection" launch-socket
                                    (lambda ()
                                      (serve-connection server launch-socket connection)))
          (serious-condition (condition)
            (release-connection server launch-socket connection)
            (report server launch-socket "a connection got no thread" condition)))
        (unwind-protect (when (eq place :full)
                          (refuse-connection connection))
          (close-descriptor socket)))
    (not (eq place :closed))))

;;; Launches

(defun shut-down (server launch-socket)
  "Forget LAUNCH-SOCKET and wake each thread that waits on one of its sockets. A failure stops
nothing. Return the reasons of all. The caller holds the lock."
  (remhash (launch-id-text (launch-socket-launch-id launch-socket))
           (socket-server-launch-sockets server))
  (flet ((wake (socket)
           (reason-of (socket-shutdown socket :direction :io))))
    (remove nil (cons (wake (launch-socket-listener launch-socket))
                      (loop for connection in (launch-socket-connections launch-socket)
                            do (setf (connection-ended connection) t)
                            collect (wake (connection-socket connection)))))))

(defun accept-connections (server launch-socket)
  "What the accept thread does. When it ends without having been told to, the launch must not
look open: the next check opens it again."
  (let ((listener (launch-socket-listener launch-socket))
        (problem nil)
        (untold nil))
    (unwind-protect
         (handler-case (loop for socket = (socket-accept listener)
                             while (or (null socket) ; interrupted
                                       (take-connection server launch-socket socket)))
           (serious-condition (condition)
             (setf problem condition)))
      (with-lock (server)
        (when (registered-p server launch-socket)
          (setf untold t)
          (shut-down server launch-socket))
        (close-descriptor listener))
      (when untold
        (report server launch-socket "the socket no longer accepts connections" problem)))))

(defun delete-stale-socket (path)
  (handler-case (sb-posix:unlink path)
    (sb-posix:syscall-error (condition)
      (unless (= (sb-posix:syscall-errno condition) sb-posix:enoent)
        (error condition)))))

(defun listen-in (directory-descriptor)
  "A listening socket in the open directory. Each path leads through the descriptor, so a link
in place of the directory is never followed."
  (let ((path (format nil "/proc/self/fd/~D/~A" directory-descriptor *socket-name*))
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

(defun open-listener (directory)
  (let ((descriptor (sb-posix:open directory (logior sb-posix:o-directory sb-posix:o-nofollow))))
    (unwind-protect (listen-in descriptor)
      (sb-posix:close descriptor))))

(defun register-listener (server launch-id listener)
  "Start to accept connections. The caller holds the lock, so the thread cannot end before it is
registered."
  (let ((key (launch-id-text launch-id))
        (launch-socket (make-launch-socket :launch-id launch-id :listener listener)))
    (handler-bind ((serious-condition (lambda (condition)
                                        (declare (ignore condition))
                                        (close-descriptor listener))))
      (start-thread "accept" launch-socket
                    (lambda () (accept-connections server launch-socket))))
    (setf (gethash key (socket-server-launch-sockets server)) launch-socket)))

(defun open-launch-socket (server launch-id)
  "NIL when the launch's socket is open now, or else the reason that it is not. One that is open
already stays as it is. A stale socket is replaced, but a missing directory is not created."
  (with-lock (server)
    (unless (find-launch-socket server launch-id)
      (reason-of
        (register-listener server launch-id
                           (open-listener (launch-directory
                                           launch-id
                                           (socket-server-runtime-directory server))))))))

(defun close-launch-socket (server launch-id)
  "Wake and end the threads that wait on the launch's sockets, without waiting for them. Whatever
fails, the launch is no longer open. Return NIL, or the reasons of what failed. The file stays."
  (with-lock (server)
    (let* ((launch-socket (find-launch-socket server launch-id))
           (reasons (and launch-socket (shut-down server launch-socket))))
      (and reasons
           (format nil "~{~A~^; ~}" reasons)))))

(in-package #:postal-broker/tests)
(in-suite :broker)

;;;; FiveAM loses a check that runs in another thread. So handlers and other threads only take
;;;; notes, and the test's own thread checks them.

(defun make-notes ()
  (list nil))

(defun note (item notes)
  (sb-ext:atomic-push item (car notes)))

(defun await-semaphore (semaphore)
  (or (sb-thread:wait-on-semaphore semaphore :timeout 10)
      (error "A semaphore was not signalled.")))

;;; Threads and descriptors

(defun threads-of (launch &optional (kind ""))
  "The server's threads for the launch ID LAUNCH, or for every launch when it is empty."
  (flet ((of-launch-p (thread)
           (let ((name (or (sb-thread:thread-name thread) "")))
             (and (eql 0 (search (format nil "postal ~A" kind) name))
                  (search launch name :from-end t)))))
    (remove-if-not #'of-launch-p (sb-thread:list-all-threads))))

(defun blocked-in-p (thread call)
  "Whether the kernel has THREAD waiting in the system call CALL."
  (let ((number (ecase call (:poll 7) (:accept 43) (:futex 202)))) ; x86-64
    (eql 0 (search (format nil "~D " number)
                   (ignore-errors
                    (uiop:read-file-line (format nil "/proc/self/task/~D/syscall"
                                                 (sb-thread::thread-os-tid thread))))))))

(defun await-blocked (kind call &optional (count 1))
  "Wait until a@1-2 has COUNT threads of KIND, and each waits in CALL."
  (wait-until (lambda ()
                (let ((threads (threads-of "a@1-2" kind)))
                  (and (= count (length threads))
                       (every (lambda (thread) (blocked-in-p thread call)) threads))))))

(defun open-descriptors ()
  (length (postal-broker/runtime-files::directory-entries "/proc/self/fd")))

;;; The server

(defparameter *request-id* "0d5c1c1e-31f5-4c38-a7a4-6a5b5f6f0c11")

(defun text-result (text)
  (hello-result *request-id* text))

(defun text (octets)
  (sb-ext:octets-to-string octets :external-format :utf-8))

(defun echo (launch-id connection)
  "Answer each line with its text. Two texts make the handler fail."
  (declare (ignore launch-id))
  (loop for line = (next-line connection)
        while line
        do (let ((text (text line)))
             (cond ((string= text "fail") (error "The handler failed."))
                   ((string= text "exhaust") (error 'storage-condition))
                   (t (answer connection (text-result text)))))))

(defun open-launch (server directory text)
  "Make the launch TEXT, open its socket, and return its ID."
  (let ((id (make-launch directory text)))
    (is (null (open-launch-socket server id)))
    id))

(defun call-with-socket-server (work &key (handler #'echo) (reports (make-notes) reports-p)
                                       (hello-limit 30) (answer-limit 30))
  (with-runtime-directory (directory)
    (let ((before (open-descriptors))
          (server (make-socket-server directory handler
                                      (lambda (id text)
                                        (note (list (launch-id-text id) text) reports))
                                      :hello-limit hello-limit :answer-limit answer-limit)))
      (unwind-protect (funcall work server directory (open-launch server directory "a@1-2"))
        (dolist (id (open-launches server))
          (close-launch-socket server id)))
      (wait-until (lambda ()
                    (and (null (threads-of ""))
                         (= before (open-descriptors)))))
      (unless reports-p
        (is (null (car reports)))))))

(defmacro with-socket-server ((server directory id &rest settings) &body body)
  "Evaluate BODY while the launch ID, a@1-2, has its socket open. Afterwards no thread and no
descriptor may be left, and nothing may have been reported unless SETTINGS has :REPORTS. The
time limits are longer than any wait of a test, so that none ends by them unless it says so."
  `(call-with-socket-server (lambda (,server ,directory ,id)
                              (declare (ignorable ,server ,directory ,id))
                              ,@body)
                            ,@settings))

(defun launch-socket (server id)
  (postal-broker/socket-server::find-launch-socket server id))

(defun connections (server id)
  (postal-broker/socket-server::launch-socket-connections (launch-socket server id)))

(defmacro with-server-lock ((server) &body body)
  `(sb-thread:with-mutex ((postal-broker/socket-server::socket-server-lock ,server))
     ,@body))

(defun descriptor-of (socket)
  (sb-bsd-sockets:socket-file-descriptor socket))

(defun break-listener (server id)
  "Make the listener's descriptor one of /dev/null, so that each system call on it fails from now
on. The accept thread, which already waits in one, keeps the real socket until that returns."
  (await-blocked "accept" :accept)
  (let ((null (sb-posix:open "/dev/null" sb-posix:o-rdonly)))
    (sb-posix:dup2 null (descriptor-of (postal-broker/socket-server::launch-socket-listener
                                        (launch-socket server id))))
    (sb-posix:close null)))

;;; Clients

(defun connect-client (path)
  "It never waits: when the queue is full, the connection is refused."
  (let ((client (make-instance 'sb-bsd-sockets:local-socket :type :stream)))
    (handler-bind ((error (lambda (condition)
                            (declare (ignore condition))
                            (sb-bsd-sockets:socket-close client))))
      (setf (sb-bsd-sockets:non-blocking-mode client) t)
      (sb-bsd-sockets:socket-connect client path)
      (sb-bsd-sockets:socket-make-stream client :input t :external-format :utf-8 :timeout 10)
      client)))

(defun close-client (client)
  (sb-bsd-sockets:socket-close client :abort t))

(defmacro with-open-client ((client form) &body body)
  `(let ((,client ,form))
     (unwind-protect (progn ,@body)
       (close-client ,client))))

(defmacro with-client ((client path) &body body)
  `(with-open-client (,client (connect-client ,path)) ,@body))

(defun call-with-clients (count path work)
  (let ((clients '()))
    (unwind-protect (progn (loop repeat count do (push (connect-client path) clients))
                           (funcall work clients))
      (mapc #'close-client clients))))

(defmacro with-clients ((clients count path) &body body)
  `(call-with-clients ,count ,path (lambda (,clients) ,@body)))

(defun send (client text)
  "Send TEXT, and return true unless the server closed the connection first."
  (loop with octets = (sb-ext:string-to-octets text :external-format :utf-8)
        with sent = 0
        while (< sent (length octets))
        do (let ((count (handler-case
                            (sb-bsd-sockets:socket-send
                             client (subseq octets sent (min (length octets) (+ sent 65536)))
                             nil :nosignal t :dontwait t)
                          (sb-bsd-sockets:socket-error () (return nil)))))
             (cond (count (incf sent count))
                   ((not (sb-sys:wait-until-fd-usable (descriptor-of client) :output 10 nil))
                    (error "The server reads nothing."))))
        finally (return t)))

(defun send-line (client text)
  (send client (format nil "~A~%" text)))

(defun receive (client)
  "The next line, or what there is of it before the end, or :END."
  (handler-case (values (read-line (sb-bsd-sockets:socket-make-stream client) nil :end))
    (sb-int:simple-stream-error () :end)))     ; reset, because the server left octets unread

(defun answered-p (client text)
  (equal (receive client) (text (answer-line (text-result text)))))

(defun served-p (client text)
  (and (send-line client text)
       (answered-p client text)))

(defun refused-p (client code)
  "Whether CLIENT gets the error CODE and then the end."
  (and (search (format nil "\"code\":~S" code) (receive client))
       (eq :end (receive client))))

;;; Opening and closing

(defun inode (path)
  (sb-posix:stat-ino (sb-posix:lstat path)))

(test a-stale-socket-is-replaced
  (with-socket-server (server directory id) ; MAKE-LAUNCH left a regular file there
    (let* ((path (socket-path id directory))
           (stale (inode path)))
      (with-client (client path)
        (is (served-p client "after a file")))
      (with-temporary-directory (elsewhere)
        (sb-posix:link path (path elsewhere "keeps-the-inode"))
        (is (null (close-launch-socket server id)))
        (is (exists-p path))
        (is (null (open-launch-socket server id)))
        (is (/= stale (inode path))))
      (with-client (client path)
        (is (served-p client "after a socket"))))))

(defun call-with-wrapper (name wrapper work)
  "Call WORK while a call of the function NAME calls WRAPPER with that function and its
arguments instead."
  (sb-int:encapsulate name 'test wrapper)
  (unwind-protect (funcall work)
    (sb-int:unencapsulate name 'test)))

(test the-socket-mode-ignores-the-umask
  (with-socket-server (server directory id)
    (let ((path (socket-path id directory))
          (modes-after-bind (make-notes)))
      (dolist (mask '(0 #o777))
        (close-launch-socket server id)
        (with-umask (mask)
          (call-with-wrapper 'sb-bsd-sockets:socket-bind
                             (lambda (bind &rest arguments)
                               (prog1 (apply bind arguments)
                                 (note (mode path) modes-after-bind)))
                             (lambda ()
                               (is (null (open-launch-socket server id)))))
          (is (= mask (sb-posix:umask mask))))
        (is (= #o600 (mode path))))
      (is (equal '(0 #o600) (car modes-after-bind)) "it is never open to others"))))

(test a-missing-directory-is-not-created
  (with-socket-server (server directory id)
    (let ((missing (parse-launch-id "b@1-2" directory)))
      (is (stringp (open-launch-socket server missing)))
      (is (not (exists-p (launch-directory missing directory))))
      (is (not (socket-open-p server missing)))
      (is (equal (list id) (open-launches server))))))

(test a-socket-is-not-opened-through-a-link
  (with-socket-server (server directory id)
    (let ((linked (parse-launch-id "b@1-2" directory))
          (inode (inode (socket-path id directory))))
      (sb-posix:symlink (launch-directory id directory) (launch-directory linked directory))
      (is (stringp (open-launch-socket server linked)))
      (is (not (socket-open-p server linked)))
      (is (= inode (inode (socket-path id directory)))))))

(test a-second-open-changes-nothing
  (with-socket-server (server directory id)
    (let ((inode (inode (socket-path id directory))))
      (with-client (client (socket-path id directory))
        (is (served-p client "before"))
        (is (null (open-launch-socket server id)))
        (is (= inode (inode (socket-path id directory))))
        (is (served-p client "after"))))))

(test a-second-close-does-nothing
  (with-socket-server (server directory id)
    (is (socket-open-p server id))
    (loop repeat 2
          do (is (null (close-launch-socket server id)))
             (is (not (socket-open-p server id))))))

(test fifty-clients-at-once-are-served
  (with-socket-server (server directory id)
    ;; While the test holds the lock, the server takes one of them from the queue at most.
    (let ((clients (with-server-lock (server)
                     (loop repeat 50 collect (connect-client (socket-path id directory))))))
      (is (every #'served-p clients (mapcar #'princ-to-string clients)))
      (mapc #'close-client clients))))

(test the-backlog-is-128
  (with-socket-server (server directory id)
    (with-server-lock (server)
      (with-client (accepted (socket-path id directory))
        (await-blocked "accept" :futex)
        ;; Linux queues one more than the backlog.
        (with-clients (clients 129 (socket-path id directory))
          (is (= 129 (length clients)))
          (signals sb-bsd-sockets:socket-error
            (connect-client (socket-path id directory))))))))

;;; Lines

(defparameter *line-limit* (* 1024 1024))

(defun long-line (length)
  (make-string length :initial-element #\a))

(test lines-are-cut-at-newlines
  (let ((lines (make-notes)))
    (with-socket-server (server directory id
                         :handler (lambda (id connection)
                                    (declare (ignore id))
                                    (loop for line = (next-line connection)
                                          do (note (and line (text line)) lines)
                                          while line)))
      (flet ((await-lines (count)
               (wait-until (lambda () (= count (length (car lines)))))))
        (with-client (client (socket-path id directory))
          (send client (format nil "one~%two~%~%hal"))
          (await-lines 3)
          (await-blocked "connection" :poll)
          (send client (format nil "ved~%unfinished")))
        (await-lines 5)
        (is (equal '("one" "two" "" "halved" nil) (reverse (car lines))))))))

(test a-line-of-one-mebibyte-passes
  (with-socket-server (server directory id)
    (with-client (client (socket-path id directory))
      (is (served-p client (long-line *line-limit*)))
      (is (served-p client (long-line (floor *line-limit* 2))))
      (is (served-p client "short"))
      (is (> 10000 (length (postal-broker/socket-server::connection-buffer
                            (first (connections server id)))))
          "the large buffer is dropped"))
    (with-client (client (socket-path id directory))
      (send-line client (long-line (1+ *line-limit*)))
      (is (refused-p client "too-long")))))

(test a-two-mebibyte-line-is-refused
  (let ((notes (make-notes)))
    (with-socket-server (server directory id
                         :handler (lambda (id connection)
                                    (declare (ignore id))
                                    (note (list (next-line connection) (next-line connection)
                                                (length (postal-broker/socket-server::connection-buffer
                                                         connection)))
                                          notes)))
      (with-client (client (socket-path id directory))
        (is (not (send-line client (long-line (* 2 *line-limit*)))))
        (is (refused-p client "too-long"))))
    (destructuring-bind ((first second buffer)) (car notes)
      (is (null first))
      (is (null second))
      (is (<= buffer (1+ *line-limit*))))))

(test a-stalled-client-holds-nobody-up
  (with-socket-server (server directory id)
    (with-client (stalled (socket-path id directory))
      (send stalled "half")
      (wait-until (lambda ()
                    (equal '(4) (mapcar #'postal-broker/socket-server::connection-fill
                                        (connections server id)))))
      (await-blocked "connection" :poll)
      (is (null (sb-thread:mutex-owner (postal-broker/socket-server::socket-server-lock server))))
      (with-client (other (socket-path id directory))
        (is (served-p other "other")))
      (send-line stalled " a line")
      (is (answered-p stalled "half a line")))))

;;; Limits

(defun await-no-connection ()
  (wait-until (lambda () (null (threads-of "a@1-2" "connection")))))

(defun check-64-fit (path)
  (with-clients (clients 64 path)
    (is (every (lambda (client) (served-p client "one of 64")) clients))
    (with-client (refused path)
      (is (refused-p refused "too-many-connections")))
    (is (every (lambda (client) (served-p client "still")) clients))))

(test the-65th-connection-is-refused
  (with-socket-server (server directory id)
    (check-64-fit (socket-path id directory))
    (await-no-connection)
    (check-64-fit (socket-path id directory))))

(defun end-connections-in-every-way (path rounds)
  "True when each went as it should. An error is returned, because it would end this Lisp if it
left the thread."
  (flet ((each-round (end)
           (loop repeat rounds
                 always (with-client (client path)
                          (funcall end client)))))
    (handler-case
        (and (each-round (constantly t))
             (each-round (lambda (client) (served-p client "leaves")))
             (each-round (lambda (client)
                           (send-line client "fail")
                           (eq :end (receive client))))
             (each-round (lambda (client)
                           (send client (long-line (1+ *line-limit*)))
                           (refused-p client "too-long"))))
      (error (condition) condition))))

(test slots-are-freed-however-a-connection-ends
  (let ((reports (make-notes)))
    (with-socket-server (server directory id :reports reports)
      (let* ((path (socket-path id directory))
             (threads (loop repeat 4
                            collect (sb-thread:make-thread #'end-connections-in-every-way
                                                           :arguments (list path 20)))))
        (dolist (thread threads)
          (is (eq t (sb-thread:join-thread thread :timeout 30 :default :late))))
        (await-no-connection)
        (check-64-fit path)))
    (is (= 80 (length (car reports))) "each failure of the handler, and nothing else")))

(test the-limits-are-five-seconds-by-default
  (let ((server (make-socket-server "/nowhere" #'echo #'list)))
    (is (= 5 (postal-broker/socket-server::socket-server-hello-limit server)))
    (is (= 5 (postal-broker/socket-server::socket-server-answer-limit server)))))

(test a-silent-client-is-closed
  (with-socket-server (server directory id :hello-limit 0.5)
    (with-client (talker (socket-path id directory))
      (is (served-p talker "in time"))
      (loop repeat 2                    ; the second is refused long after the talker's deadline
            do (with-client (silent (socket-path id directory))
                 (is (refused-p silent "hello-required"))))
      (is (= 1 (length (connections server id))) "a slot is free as soon as the client sees the end")
      (is (served-p talker "no limit any more")))))

(test a-trickling-client-gets-no-more-time
  (with-socket-server (server directory id :hello-limit 0.5)
    (with-client (client (socket-path id directory))
      (let ((sent (loop repeat 500
                        while (send client "x")
                        count t
                        do (sleep 0.02))))
        (is (< 1 sent 500)))
      (is (refused-p client "hello-required")))))

(defun read-slowly (client pause)
  "Read until the end, with PAUSE seconds between the parts, and return the number of characters."
  (loop with part = (make-string 32768)
        for count = (handler-case
                        (read-sequence part (sb-bsd-sockets:socket-make-stream client))
                      (sb-int:simple-stream-error () 0))
        sum count
        while (= count (length part))
        do (sleep pause)))

(defun check-cut-off-answer (read)
  "Check that the server gives up its answer to a client that reads by READ."
  (let ((notes (make-notes))
        (length (* 4 1024 1024)))
    (with-socket-server (server directory id
                         :answer-limit 0.5
                         :handler (lambda (id connection)
                                    (declare (ignore id))
                                    (next-line connection)
                                    (note (answer connection (text-result (long-line length)))
                                          notes)
                                    (note (next-line connection) notes)))
      (with-client (client (socket-path id directory))
        (send client (format nil "go~%one more~%"))
        (is (< 0 (funcall read client) length))))
    (is (equal '(nil nil) (car notes)))))

(test a-client-that-does-not-read-is-closed
  (check-cut-off-answer (lambda (client)
                          (wait-until (lambda () (threads-of "a@1-2" "connection")))
                          (await-no-connection)
                          (read-slowly client 0))))

(test a-slow-reader-gets-no-more-time
  ;; The whole answer would take over 2.5 s.
  (check-cut-off-answer (lambda (client) (read-slowly client 0.02))))

;;; Closing while threads wait

(test closing-ends-the-waiting-threads
  (let ((answering (sb-thread:make-semaphore)))
    (with-socket-server (server directory id
                         :handler (lambda (id connection)
                                    (when (equalp (next-line connection)
                                                  (sb-ext:string-to-octets "long"))
                                      (sb-thread:signal-semaphore answering)
                                      (answer connection (text-result (long-line 1000000))))
                                    (echo id connection)))
      (let ((other (open-launch server directory "b@1-2")))
        (with-client (reader (socket-path id directory))
          (with-client (writer (socket-path id directory))
            (send-line writer "long")
            (await-semaphore answering)
            (await-blocked "accept" :accept)
            (await-blocked "connection" :poll 2) ; one reads, the other writes
            (is (null (close-launch-socket server id)))
            (wait-until (lambda () (null (threads-of "a@1-2"))))
            (is (eq :end (receive reader)))))
        (is (null (open-launch-socket server id)))
        (dolist (id (list id other))
          (with-client (client (socket-path id directory))
            (send-line client "first")
            (is (served-p client "second") "~A" (launch-id-text id))))))))

(test a-connection-accepted-while-closing-is-closed
  (let ((notes (make-notes)))
    (with-socket-server (server directory id :handler (lambda (id connection)
                                                        (declare (ignore id))
                                                        (note connection notes)))
      (with-open-client (client (with-server-lock (server)
                             (prog1 (connect-client (socket-path id directory))
                               (await-blocked "accept" :futex) ; it has accepted the client
                               (postal-broker/socket-server::shut-down
                                server (launch-socket server id)))))
        (is (eq :end (receive client)))))
    (is (null (car notes)))))

(test closing-does-not-wait-for-a-busy-handler
  (let ((busy (sb-thread:make-semaphore))
        (release (sb-thread:make-semaphore)))
    (with-socket-server (server directory id
                         :handler (lambda (id connection)
                                    (declare (ignore id connection))
                                    (sb-thread:signal-semaphore busy)
                                    (sb-thread:wait-on-semaphore release :timeout 20)))
      (with-client (client (socket-path id directory))
        (await-semaphore busy)
        (let* ((descriptor (descriptor-of (postal-broker/socket-server::connection-socket
                                           (first (connections server id)))))
               (files '()))
          (is (null (close-launch-socket server id)))
          (is (eq :end (receive client)))
          (unwind-protect
               (progn
                 (loop repeat 5 do (push (sb-posix:open "/dev/null" sb-posix:o-rdonly) files))
                 (is (= 1 (length (threads-of "a@1-2" "connection"))))
                 (is (not (member descriptor files)) "its number is not free yet")
                 (sb-thread:signal-semaphore release)
                 (await-no-connection)
                 (is (every #'sb-posix:fstat files) "nothing else was closed"))
            (sb-thread:signal-semaphore release)
            (mapc #'sb-posix:close files)))))))

(test a-closed-launch-delivers-no-further-line
  (let ((first-read (sb-thread:make-semaphore))
        (release (sb-thread:make-semaphore))
        (notes (make-notes)))
    (with-socket-server (server directory id
                         :handler (lambda (id connection)
                                    (declare (ignore id))
                                    (note (next-line connection) notes)
                                    (sb-thread:signal-semaphore first-read)
                                    (sb-thread:wait-on-semaphore release :timeout 20)
                                    (note (next-line connection) notes)))
      (with-client (client (socket-path id directory))
        (send client (format nil "one~%two~%"))
        (await-semaphore first-read)
        (close-launch-socket server id)
        (sb-thread:signal-semaphore release)
        (await-no-connection)))
    (is (equalp (list nil (sb-ext:string-to-octets "one")) (car notes)))))

;;; Failures

(test a-socket-that-fails-to-close-is-forgotten
  (with-socket-server (server directory id)
    (with-client (client (socket-path id directory))
      (is (served-p client "before"))
      (break-listener server id)
      (is (stringp (close-launch-socket server id)))
      (is (not (socket-open-p server id)))
      (is (eq :end (receive client)))
      (with-client (late (socket-path id directory)) ; it wakes the accept thread
        (is (eq :end (receive late)))))))

(test a-dead-accept-thread-closes-the-launch
  (let ((reports (make-notes)))
    (with-socket-server (server directory id :reports reports)
      (with-client (client (socket-path id directory))
        (is (served-p client "before"))
        (break-listener server id)
        (with-client (last-accepted (socket-path id directory))
          (wait-until (lambda () (not (socket-open-p server id))))
          (is (eq :end (receive client))))
        (wait-until (lambda () (null (threads-of "a@1-2"))))
        (is (equal '("a@1-2") (mapcar #'first (car reports)))))
      (is (null (open-launch-socket server id)))
      (with-client (client (socket-path id directory))
        (is (served-p client "again"))))))

(test a-failing-handler-ends-only-its-connection
  (let ((reports (make-notes)))
    (with-socket-server (server directory id :reports reports)
      (with-client (other (socket-path id directory))
        (is (served-p other "before"))
        (dolist (failure '("fail" "exhaust"))
          (with-client (client (socket-path id directory))
            (send-line client failure)
            (is (eq :end (receive client)))))
        (is (served-p other "after"))))
    (is (equal '("a@1-2" "a@1-2") (mapcar #'first (car reports))))
    (is (search "The handler failed." (second (second (car reports)))))))

(test a-failing-report-changes-nothing
  (with-socket-server (server directory id :reports nil) ; so that NOTE fails
    (with-client (client (socket-path id directory))
      (send-line client "fail")
      (is (eq :end (receive client))))
    (with-client (client (socket-path id directory))
      (is (served-p client "after")))))

(defun call-without-new-threads (condition work)
  "Call WORK while starting a thread signals CONDITION."
  (call-with-wrapper 'sb-thread:make-thread
                     (lambda (&rest arguments)
                       (declare (ignore arguments))
                       (error condition))
                     work))

(test a-thread-that-cannot-start-leaves-nothing-behind
  (let ((reports (make-notes)))
    (with-socket-server (server directory id :reports reports)
      (with-client (client (socket-path id directory))
        (is (served-p client "before"))
        (call-without-new-threads
         "There are no more threads."
         (lambda ()
           (let ((other (make-launch directory "b@1-2")))
             (is (search "no more threads" (open-launch-socket server other)))
             (is (not (socket-open-p server other))))))
        (dolist (condition '("There are no more threads." storage-condition))
          (call-without-new-threads
           condition
           (lambda ()
             (with-client (unlucky (socket-path id directory))
               (is (eq :end (receive unlucky)))))))
        (is (= 1 (length (connections server id))))
        (is (served-p client "after"))))
    (is (equal '("a@1-2" "a@1-2") (mapcar #'first (car reports))))))

(defmacro with-sigpipe-noted ((notes) &body body)
  `(progn
     (sb-sys:enable-interrupt sb-unix:sigpipe (lambda (signal info context)
                                                (declare (ignore signal info context))
                                                (note :sigpipe ,notes)))
     (unwind-protect (progn ,@body)
       (sb-sys:enable-interrupt sb-unix:sigpipe :ignore)))) ; as SBCL has it

(test a-client-that-leaves-before-its-answer
  (let ((left (sb-thread:make-semaphore))
        (notes (make-notes)))
    (with-sigpipe-noted (notes)
      (with-socket-server (server directory id
                           :handler (lambda (id connection)
                                      (declare (ignore id))
                                      (next-line connection)
                                      (sb-thread:wait-on-semaphore left :timeout 20)
                                      (note (list :answer (answer connection (text-result "x")))
                                            notes)))
        (with-client (client (socket-path id directory))
          (send-line client "question"))
        (sb-thread:signal-semaphore left)
        (wait-until (lambda () (car notes)))))
    (is (equal '((:answer nil)) (car notes)))))

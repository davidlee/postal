(in-package #:postal-broker/tests)
(in-suite :wakes)

;;;; POST, the outbox and the pipe of a connection. Handlers and other threads only take notes, and
;;;; the test's own thread checks them. No test waits for a limit of the server, except where it
;;;; says so.

;;; Messages and what a client sees

(defparameter *hint-id* "6f1d0a52-9c0e-4f6b-8d34-2b7a5c9e1f08")

(defun a-wake (conversation)
  (make-wake-request *hint-id* (princ-to-string conversation)))

(defun wake-text (conversation)
  "The line that a client gets for the wake of CONVERSATION."
  (text (message-line (a-wake conversation))))

(defun answer-line (text)
  "The line that a client gets for the answer to the line TEXT in ECHO."
  (text (message-line (text-result text))))

(defun post-wake (server id connection conversation)
  "What POST returns. It fails the test when POST waits."
  (within (5)
    (post server id connection (a-wake conversation))))

(defun next-received (client &optional (limit 3))
  "The next line at CLIENT, :END at its end, or :NOTHING when none comes within LIMIT seconds."
  (if (or (listen (sb-bsd-sockets:socket-make-stream client))
          (sb-sys:wait-until-fd-usable (descriptor-of client) :input limit nil))
      (receive client)
      :nothing))

(defun receive-lines (client count)
  "The next COUNT lines at CLIENT, or fewer ending with :END or :NOTHING when no more come."
  (loop for round below count
        for line = (next-received client)
        collect line
        until (keywordp line)))

;;; Servers and connections

(defun noting-echo (notes &optional hold)
  "A handler that notes its connection and then echoes, as ECHO does. When the first line is
`hold`, it waits for the release of HOLD before it answers."
  (lambda (id connection)
    (note connection notes)
    (let ((line (next-line connection)))
      (when line
        (when (and hold (string= "hold" (text line)))
          (sb-thread:signal-semaphore (hold-reached hold))
          (sb-thread:wait-on-semaphore (hold-released hold) :timeout 20))
        (answer connection (text-result (text line))))
      (echo id connection))))

(defun serve-and-take (client notes)
  "Serve CLIENT once, and return the connection that the handler noted last."
  (is (served-p client "hello"))
  (first (car notes)))

(defun call-with-busy-connection (work &key (opening (format nil "hold~%")))
  "Call WORK with the server, the launch ID, the connection, its client and its hold. The handler
of the connection has read the first line, which is OPENING's first, and waits before it answers.
The hold is released when WORK ends."
  (let ((hold (make-hold))
        (notes (make-notes)))
    (with-socket-server (server directory id :handler (noting-echo notes hold))
      (with-client (client (socket-path id directory))
        (send client opening)
        (await-held hold)
        (unwind-protect (funcall work server id (first (car notes)) client hold)
          (release hold))))))

(defmacro with-busy-connection ((server id connection client hold &rest settings) &body body)
  "Evaluate BODY while the handler of CONNECTION waits at its first line. SETTINGS are those of
CALL-WITH-BUSY-CONNECTION."
  `(call-with-busy-connection (lambda (,server ,id ,connection ,client ,hold)
                                (declare (ignorable ,server ,id ,connection ,client ,hold))
                                ,@body)
                              ,@settings))

(defun settles-at-p (count)
  "True when this Lisp has COUNT open descriptors, if need be after a moment."
  (handler-case (wait-until (lambda () (= count (open-descriptors))) 2)
    (error () nil)))

(defun test-thread (work)
  "A thread of the test, which the server does not count among its own."
  (sb-thread:make-thread work :name "test thread"))

(defun call-in-thread (work)
  "What WORK returns when it runs in a thread of its own, or :LATE."
  (sb-thread:join-thread (test-thread work) :timeout 5 :default :late))

;;; A post reaches the thread

(test a-post-reaches-a-thread-that-waits
  (let ((notes (make-notes)))
    (with-socket-server (server directory id :handler (noting-echo notes))
      (with-client (client (socket-path id directory))
        (let ((connection (serve-and-take client notes)))
          (dotimes (round 2)
            (await-blocked "connection" :poll)
            (is (null (post-wake server id connection round)))
            (is (equal (list (wake-text round)) (receive-lines client 1))))
          ;; A client that stalls in the middle of a line gets its wake too.
          (send client "in two")
          (wait-until (lambda ()
                        (/= (postal-broker/socket-server::connection-start connection)
                            (postal-broker/socket-server::connection-fill connection))))
          (await-blocked "connection" :poll)
          (is (null (post-wake server id connection "stalled")))
          (is (equal (list (wake-text "stalled")) (receive-lines client 1)))
          (send-line client " parts")
          (is (answered-p client "in two parts")))))))

(test a-post-reaches-a-thread-that-is-busy
  (with-busy-connection (server id connection client hold)
    (is (null (post-wake server id connection 1)))
    (is (null (post-wake server id connection 2)))
    (release hold)
    (is (equal (list (answer-line "hold") (wake-text 1) (wake-text 2))
               (receive-lines client 3)))))

(test the-answer-to-the-hello-goes-out-first
  (with-busy-connection (server id connection client hold)
    (is (null (call-in-thread (lambda () (post-wake server id connection 1)))))
    (release hold)
    (is (equal (list (answer-line "hold") (wake-text 1)) (receive-lines client 2)))))

(test a-post-goes-out-before-a-line-that-has-arrived
  (with-busy-connection (server id connection client hold
                         :opening (format nil "hold~%two~%three~%"))
    (is (null (post-wake server id connection 1)))
    (release hold)
    (is (equal (list (answer-line "hold") (wake-text 1) (answer-line "two") (answer-line "three"))
               (receive-lines client 4)))))

;;; A post to a connection that is not there

(test a-post-to-a-connection-that-has-gone-gives-a-reason
  (let ((notes (make-notes))
        (hold (make-hold)))
    (with-socket-server (server directory id :handler (noting-echo notes hold))
      (let ((path (socket-path id directory))
            (other-id (open-launch server directory "b@1-2")))
        (with-client (neighbour path)
          (is (null (post-wake server id (serve-and-take neighbour notes) 0)) "a live connection")
          (is (equal (list (wake-text 0)) (receive-lines neighbour 1)))
          (let ((gone (with-client (leaver path)
                        (serve-and-take leaver notes))))
            (wait-until (lambda () (not (member gone (connections server id)))))
            (is (stringp (post-wake server id gone 1)) "the client left")
            ;; What a thread finds in its outbox goes out before the answer to a later line.
            (is (served-p neighbour "no post came before this"))))
        (with-client (bystander (socket-path other-id directory))
          (serve-and-take bystander notes)
          (with-client (busy path)
            (send-line busy "hold")
            (await-held hold)
            (let ((connection (first (car notes))))
              (unwind-protect
                   (progn
                     (is (null (close-launch-socket server id)))
                     (is (stringp (post-wake server id connection 2)) "the launch is closed")
                     (is (null (open-launch-socket server id)))
                     (is (stringp (post-wake server id connection 3)) "the launch is open again")
                     (is (stringp (post-wake server other-id connection 4)) "another launch")
                     (is (served-p bystander "nor here")))
                (release hold)))))))))

;;; Many posts

(defparameter *posters* 8)
(defparameter *posts-each* 200)
(defparameter *lines-between* 100 "The lines that a client sends while the wakes arrive.")

(defun start-posters (server id connection failures start)
  "Threads that wait for START and then each post *POSTS-EACH* wakes, whose conversations are
POSTER/N. A post that gives a reason or fails is noted in FAILURES."
  (loop for poster below *posters*
        collect (let ((poster poster))
                  (test-thread
                   (lambda ()
                     (await-semaphore start)
                     (dotimes (n *posts-each*)
                       (let ((reason (handler-case
                                         (post server id connection
                                               (a-wake (format nil "~D/~D" poster n)))
                                       (error (condition) (condition-text condition)))))
                         (when reason
                           (note reason failures)))))))))

(defun receive-while-requesting (client count)
  "Send *LINES-BETWEEN* lines, one before each line that it reads, and return the COUNT lines that
come, or fewer with :END or :NOTHING at the end."
  (loop for round below count
        for line = (progn (when (< round *lines-between*)
                            (send-line client (format nil "request ~D" round)))
                          (next-received client))
        collect line
        until (keywordp line)))

(test posts-from-many-threads-arrive-once-and-in-order
  (let ((notes (make-notes))
        (failures (make-notes))
        (start (sb-thread:make-semaphore))
        (wakes (make-hash-table :test #'equal)))
    (dotimes (poster *posters*)
      (dotimes (n *posts-each*)
        (setf (gethash (wake-text (format nil "~D/~D" poster n)) wakes) (cons poster n))))
    (with-socket-server (server directory id :handler (noting-echo notes))
      (with-client (client (socket-path id directory))
        (let* ((connection (serve-and-take client notes))
               (posters (start-posters server id connection failures start))
               (lines (progn (sb-thread:signal-semaphore start *posters*)
                             (receive-while-requesting client (+ *lines-between*
                                                                 (* *posters* *posts-each*))))))
          (dolist (poster posters)
            (is (not (eq :late (sb-thread:join-thread poster :timeout 20 :default :late)))))
          (is (null (car failures)))
          (is (equal (loop for request below *lines-between*
                           collect (answer-line (format nil "request ~D" request)))
                     (remove-if (lambda (line) (gethash line wakes)) lines))
              "each answer once, in order")
          (dotimes (poster *posters*)
            (is (equal (loop for n below *posts-each* collect n)
                       (loop for line in lines
                             for (from . n) = (gethash line wakes)
                             when (eql from poster) collect n))
                "the wakes of poster ~D, once each and in order" poster)))))))

(test a-post-never-waits-however-many
  (let ((count 66000))                  ; the pipe has room for 65536 octets
    (with-busy-connection (server id connection client hold)
      (is (= count (within (5)
                     (loop for n below count
                           count (null (post server id connection (a-wake n)))))))
      (release hold)
      (let ((lines (receive-lines client (1+ count))))
        (is (equal (answer-line "hold") (first lines)))
        (is (every (lambda (line n)
                     (and (stringp line)
                          (search (format nil "\"conversation\":\"~D\"" n) line)))
                   (rest lines) (loop for n below count collect n))
            "each message once, in order")))))

(test a-client-that-does-not-read-a-post-is-closed
  (let ((notes (make-notes)))
    (with-socket-server (server directory id :answer-limit 0.5 :handler (noting-echo notes))
      (with-client (reader (socket-path id directory))
        (let ((connection (serve-and-take reader notes))
              (long (make-string 500000 :initial-element #\a)))
          (await-blocked "connection" :poll)
          (dotimes (round 4)
            (is (null (post-wake server id connection long))))
          (sb-sys:wait-until-fd-usable (descriptor-of reader) :input 5 nil) ; it has begun to write
          (await-blocked "connection" :poll) ; for the room to write more
          (is (null (sb-thread:mutex-owner
                     (postal-broker/socket-server::socket-server-lock server))))
          (with-client (other (socket-path id directory))
            (is (served-p other "meanwhile")))
          (await-no-connection)
          (is (stringp (post-wake server id connection "late"))))))))

;;; A stop, and a hangup

(test a-stop-with-a-full-outbox-leaves-nothing
  (with-busy-connection (server id connection client hold)
    (dotimes (round 5)
      (is (null (post-wake server id connection round))))
    (is (null (close-launch-socket server id)))
    (release hold)
    (is (equal '(:end) (receive-lines client 5)) "no wake after the close")
    (await-no-connection)))

(defparameter *hang-ups* 10 "The clients that hang up in one round.")
(defparameter *hang-up-rounds* 5)

(defun hang-up-round (server id notes path order)
  "Serve *HANG-UPS* clients, whose threads wait in POLL. While the test holds the server's lock, all
hang up and a post to each connection waits for the lock: the hangup first, or the post first,
as ORDER says, :HANG-UP or :POST. Return what the posts gave: NIL, a reason, or an error."
  (let ((clients (loop repeat *hang-ups* collect (connect-client path)))
        (posters '()))
    (unwind-protect
         (progn
           (dolist (client clients)
             (serve-and-take client notes))
           (await-blocked "connection" :poll *hang-ups*)
           (let ((connections (copy-list (connections server id))))
             (flet ((hang-up ()
                      (mapc #'close-client clients))
                    (start-posts ()
                      (setf posters (loop for connection in connections
                                          collect (let ((connection connection))
                                                    (test-thread
                                                     (lambda ()
                                                       (handler-case
                                                           (post server id connection
                                                                 (a-wake "late"))
                                                         (error (condition)
                                                           (list :error condition))))))))
                      (wait-until (lambda ()
                                    (every (lambda (poster) (blocked-in-p poster :futex))
                                           posters)))))
               (with-server-lock (server)
                 (ecase order
                   (:hang-up (hang-up)
                    (await-blocked "connection" :futex *hang-ups*) ; they queue first
                    (start-posts))
                   (:post (start-posts) (hang-up)))))
             (await-no-connection)
             (loop for poster in posters
                   collect (sb-thread:join-thread poster :timeout 10 :default :late))))
      (mapc #'close-client clients))))

(test a-hangup-together-with-a-post
  (let ((notes (make-notes)))
    (with-socket-server (server directory id :handler (noting-echo notes))
      (dolist (order '(:hang-up :post))
        (dotimes (round *hang-up-rounds*)
          (is (every (lambda (result) (or (null result) (stringp result)))
                     (hang-up-round server id notes (socket-path id directory) order))
              "the posts of round ~D, ~A first, gave a reason or NIL" round order))))))

;;; Descriptors

(test a-connection-uses-three-descriptors
  (with-socket-server (server directory id)
    (let ((before (open-descriptors))
          (count 10))
      (with-clients (clients count (socket-path id directory))
        (is (every #'served-p clients (mapcar #'princ-to-string clients)))
        (is (= (* 3 count) (- (open-descriptors) before count))
            "the socket, and both ends of the pipe"))
      (is (settles-at-p before) "all are back after the clients left"))))

(test no-descriptor-is-left-however-a-connection-ends
  (let ((reports (make-notes))
        (notes (make-notes))
        (hold (make-hold)))
    (with-socket-server (server directory id :reports reports :handler (noting-echo notes hold))
      (let ((before (open-descriptors))
            (path (socket-path id directory)))
        (flet ((check (count what)
                 (is (settles-at-p count) "after ~A" what)))
          (with-client (client path)
            (is (served-p client "leaves")))
          (check before "an end by the client")
          (with-client (client path)
            (is (served-p client "hello"))
            (send-line client "fail")
            (is (eq :end (next-received client))))
          (check before "a failing handler")
          (with-clients (clients 64 path)
            (is (every #'served-p clients (mapcar #'princ-to-string clients)))
            (with-client (refused path)
              (is (refused-p refused "too-many-connections")))
            (check (+ before (* 64 4)) "a refused connection"))
          (check before "the end of 64 connections")
          (call-without-new-threads "There are no more threads."
                                    (lambda ()
                                      (with-client (unlucky path)
                                        (is (eq :end (next-received unlucky))))))
          (check before "a connection that got no thread")
          (with-client (busy path)
            (send-line busy "hold")
            (await-held hold)
            (let ((connection (first (car notes))))
              (unwind-protect
                   (progn
                     (dotimes (round 3)
                       (is (null (post-wake server id connection round))))
                     (is (null (close-launch-socket server id))))
                (release hold)))
            (await-no-connection))
          (is (null (open-launch-socket server id)))
          (check before "a close of the launch with posts waiting"))))
    (is (= 2 (length (car reports))) "the failing handler, and the connection without a thread")))

(test a-connection-that-gets-no-pipe-is-closed-and-the-next-is-served
  (let ((reports (make-notes)))
    (with-socket-server (server directory id :reports reports)
      (let ((path (socket-path id directory)))
        ;; SB-POSIX:PIPE itself is inline, so a wrapper of it would never be called.
        (call-with-wrapper 'postal-broker/socket-server::connection-for
                           (lambda (&rest arguments)
                             (declare (ignore arguments))
                             (error "There is no pipe."))
                           (lambda ()
                             (with-client (client path)
                               (is (eq :end (next-received client))))))
        (with-client (client path)
          (is (served-p client "next")))))
    (is (= 1 (length (car reports))))
    (is (search "got no pipe" (second (first (car reports)))))))

;;; The garbage collector

(defun call-with-collections (work)
  "Call WORK while another thread collects garbage without a pause."
  (let* ((stop (list nil))
         (collector (test-thread (lambda ()
                                   (loop until (car stop)
                                         do (sb-ext:gc))))))
    (unwind-protect (funcall work)
      (setf (car stop) t)
      (sb-thread:join-thread collector :timeout 10 :default nil))))

(defun seconds-since (time)
  (/ (- (get-internal-real-time) time) internal-time-units-per-second))

(test the-garbage-collector-does-not-end-a-wait
  (let ((notes (make-notes)))
    (with-socket-server (server directory id :handler (noting-echo notes))
      (with-client (client (socket-path id directory))
        (let ((connection (serve-and-take client notes)))
          (await-blocked "connection" :poll)
          (dotimes (round 50)
            (sb-ext:gc))
          (is (= 1 (length (threads-of "a@1-2" "connection"))))
          (is (null (post-wake server id connection "after")))
          (is (equal (list (wake-text "after")) (receive-lines client 1))))))
    (with-socket-server (server directory id :hello-limit 0.2)
      (call-with-collections
       (lambda ()
         (with-client (silent (socket-path id directory))
           (let* ((started (get-internal-real-time))
                  (refused (within (6) (refused-p silent "hello-required"))))
             (is (eq t refused))
             (is (<= 0.15 (seconds-since started) 2)))))))))

;;; A descriptor that was given away

(defun churn-files (stop foreign)
  "Open and close files and pipes until STOP. Note each pipe that holds a byte that nobody wrote."
  (loop until (car stop)
        do (let ((null (sb-posix:open "/dev/null" sb-posix:o-wronly)))
             (multiple-value-bind (read-end write-end) (sb-posix:pipe)
               (unwind-protect
                    (loop repeat 20
                          do (when (sb-sys:wait-until-fd-usable read-end :input 0.0005 nil)
                               (note read-end foreign)))
                 (sb-posix:close read-end)
                 (sb-posix:close write-end)))
             (sb-posix:close null))))

(defun post-until (stop current server id errors)
  "Post to the connection in CURRENT until STOP. Note the text of each error."
  (loop until (car stop)
        do (let ((connection (car current)))
             (when connection
               (handler-case (post server id connection (a-wake "x"))
                 (error (condition) (note (condition-text condition) errors)))))))

(test no-post-reaches-a-descriptor-that-was-given-away
  (let ((notes (make-notes))
        (foreign (make-notes))
        (errors (make-notes))
        (failures (make-notes))
        (stop (list nil))
        (current (list nil)))
    (with-socket-server (server directory id :handler (noting-echo notes))
      (let ((threads (append (loop repeat 4
                                   collect (test-thread (lambda () (churn-files stop foreign))))
                             (loop repeat 4
                                   collect (test-thread
                                            (lambda ()
                                              (post-until stop current server id errors)))))))
        (unwind-protect
             (loop with end = (+ (get-internal-real-time) (* 0.5 internal-time-units-per-second))
                   while (< (get-internal-real-time) end)
                   do (with-client (client (socket-path id directory))
                        (if (served-p client "x")
                            (setf (car current) (first (car notes)))
                            (note :unserved failures))))
          (setf (car stop) t)
          (dolist (thread threads)
            (is (not (eq :late (sb-thread:join-thread thread :timeout 10 :default :late))))))))
    (is (null (car failures)))
    (is (null (car foreign)) "no pipe of the test held a byte")
    (is (null (car errors)))))

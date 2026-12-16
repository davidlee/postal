(in-package #:postal-broker/tests)
(in-suite :broker)

;;;; The path and the check. A failure is injected by wrapping a function of another module, which
;;;; no compiler can have inlined, and its message in the log or in the error proves that it was
;;;; reached.

(defparameter *run* "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e")
(defparameter *new-run* "22222222-2222-4222-8222-222222222222")

;;; The broker

(defun server (broker)
  (postal-broker/broker::broker-server broker))

(defun state-lock-held-p (broker)
  (sb-thread:holding-mutex-p (postal-broker/broker::broker-lock broker)))

(defun wait-for-the-end (broker launch-id connection)
  "A handler that answers nothing."
  (declare (ignore broker launch-id))
  (loop while (next-line connection)))

(defun call-with-broker (work &key (handler #'wait-for-the-end) (watch-log (constantly nil)))
  (with-runtime-directory (directory)
    (with-test-database (store)
      (let* ((log (make-notes))
             (broker (make-broker store directory handler
                                  (lambda (line)
                                    (note line log)
                                    (funcall watch-log line)))))
        (unwind-protect (funcall work broker directory log)
          (dolist (id (open-launches (server broker)))
            (close-launch-socket (server broker) id))
          (wait-until (lambda () (null (threads-of "")))))))))

(defmacro with-broker ((broker directory log &rest settings) &body body)
  "Evaluate BODY with a broker on a runtime directory and a database of its own. LOG is bound to the
notes of its log. Postmodern's current connection is the broker's."
  `(call-with-broker (lambda (,broker ,directory ,log)
                       (declare (ignorable ,directory ,log))
                       ,@body)
                     ,@settings))

(defun check (broker log)
  "Do one check, and return the lines that it logged, oldest first."
  (setf (car log) '())
  (check-launches broker)
  (reverse (car log)))

(defun logged-p (line &rest texts)
  "Whether LINE has each of TEXTS."
  (every (lambda (text) (search text line)) texts))

;;; Launches

(defun register (directory name &key (pid (sb-posix:getpid)) (run *run*) (project "postal")
                                  (later 0))
  "Write the registration of NAME@PID-1, a process that runs, and make the launch's directory.
With LATER, the file names a process that started that many ticks after it. Return the ID."
  (let ((id (parse-launch-id (format nil "~A@~D-1" name pid) directory)))
    (write-file (registration-path directory id)
                (format nil "{\"version\": 1, \"run\": ~S, \"boot\": ~S, \"pid_namespace\": ~D,
                              \"start_ticks\": ~D, \"project\": ~S, \"worktree\": \"/tmp/a b\",
                              \"harness\": \"claude\", \"confinement\": \"jailed\"}"
                        run (boot) (pid-namespace)
                        (+ later (stat-start-ticks (stat-line pid))) project))
    (unless (exists-p (launch-directory id directory))
      (sb-posix:mkdir (launch-directory id directory) #o700))
    id))

(defun make-live (broker directory name &rest settings)
  "A launch that a check has registered. The socket is open."
  (let ((id (apply #'register directory name settings)))
    (check-launches broker)
    (unless (socket-open-p (server broker) id)
      (error "~A is not live." name))
    id))

(defun make-ended (broker directory name)
  "A live launch whose process has ended since the last check."
  (with-process (process "sleep" "60")
    (make-live broker directory name :pid (sb-ext:process-pid process))))

(defun live-p (id)
  (let ((stored (read-launch id)))
    (and stored (not (stored-launch-retired-p stored)))))

(defun retired-p (id)
  (let ((stored (read-launch id)))
    (and stored (stored-launch-retired-p stored))))

(defun snapshot (broker directory &rest ids)
  "All that a change of the launches could change. The server's own object stands for an open
socket, so another socket shows too."
  (loop for id in ids
        collect (list (row id)
                      (gethash (launch-id-text id) (postal-broker/broker::broker-memory broker))
                      (launch-socket (server broker) id)
                      (remaining-files directory id))))

;;; Injected failures

(defparameter *failure* "the injected failure")

(defun call-with-failing-commit (work)
  "Call WORK while PostgreSQL itself refuses each commit that changed a launch."
  (pomo:execute (format nil "create or replace function fail() returns trigger language plpgsql as
                             $$ begin raise exception '~A'; end $$" *failure*))
  (pomo:execute "create constraint trigger fail after insert or update on launches
                 deferrable initially deferred for each row execute function fail()")
  (unwind-protect (funcall work)
    (pomo:execute "drop trigger fail on launches")))

(defun call-with-failure (failure work)
  "Call WORK while FAILURE fails: :COMMIT, or a function, after it has done its work."
  (if (eq failure :commit)
      (call-with-failing-commit work)
      (call-with-wrapper failure
                         (lambda (function &rest arguments)
                           (apply function arguments)
                           (error *failure*))
                         work)))

(defun call-with-notes-of-calls (names make-note work)
  "Call WORK while each call of a function in NAMES first calls MAKE-NOTE with its name and
arguments."
  (if names
      (call-with-wrapper (first names)
                         (lambda (function &rest arguments)
                           (apply make-note (first names) arguments)
                           (apply function arguments))
                         (lambda () (call-with-notes-of-calls (rest names) make-note work)))
      (funcall work)))

;;; The path

(defun due-change (change broker directory)
  "Make a launch for which the next check has a CHANGE to make. Return its ID and the fact's name."
  (ecase change
    (:registration (values (register directory "a") "launch-registered"))
    (:run (prog1 (make-live broker directory "a")
            (register directory "a" :run *new-run*)))
    (:retirement (make-ended broker directory "a"))))

(test a-failure-before-the-commit-changes-nothing
  (dolist (change '(:registration :run :retirement))
    (dolist (failure '(read-launch read-registration observe store-fact :commit))
      (with-broker (broker directory log)
        (let* ((id (due-change change broker directory))
               (before (snapshot broker directory id))
               (lines (call-with-failure failure (lambda () (check broker log)))))
          (is (= 1 (length lines)) "~A, ~A: no fact" change failure)
          (is (logged-p (first lines) (launch-id-text id) *failure*))
          (is (equal before (snapshot broker directory id)) "~A, ~A" change failure)
          (is (= 1 (length (check broker log))) "the change was due")
          (is (not (equal before (snapshot broker directory id)))))))))

(defun hello (run)
  (make-hello *request-id* run :adapter "11111111-1111-4111-8111-111111111111" 1 :any))

(defun say-hello (broker directory id connection run)
  "Take the path as a request does."
  (change-launch broker id
                 (lambda (state)
                   (declare (ignore state))
                   (make-hello-received connection (hello run)
                                        (values (read-registration directory id))))))

(defun connections-in-memory (broker id)
  (mapcar #'attachment-connection
          (gethash (launch-id-text id) (postal-broker/broker::broker-memory broker))))

(test a-failure-before-the-commit-keeps-the-memory
  (dolist (failure '(read-launch read-registration store-fact :commit))
    (with-broker (broker directory log)
      (let* ((id (make-live broker directory "a"))
             (memory (postal-broker/broker::broker-memory broker)))
        (flet ((connections ()
                 (connections-in-memory broker id)))
          (say-hello broker directory id :first *run*)
          (is (equal '(:first) (connections)))
          (register directory "a" :run *new-run*)
          (let ((before (snapshot broker directory id)))
            (setf (car log) '())
            (is (equal *failure*
                       (handler-case (call-with-failure
                                      failure
                                      (lambda () (say-hello broker directory id :second *new-run*)))
                         (cl-postgres:database-error (condition)
                           (cl-postgres:database-error-message condition))
                         (error (condition) (princ-to-string condition)))))
            (is (equal before (snapshot broker directory id)) "~A" failure)
            (is (null (car log))))
          (say-hello broker directory id :second *new-run*)
          (is (equal '(:second :first) (connections)))
          (is (equal *new-run* (column id :run)))
          (dolist (connection '(:first :second))
            (change-launch broker id (constantly (make-connection-closed connection))))
          (is (zerop (hash-table-count memory)) "a launch without attachments takes no memory"))))))

(test the-memory-is-replaced-under-the-lock
  (let ((seen (make-notes)) (broker-and-id '()))
    (with-broker (broker directory log
                  :watch-log (lambda (line)
                               (when (logged-p line "run-started")
                                 (destructuring-bind (broker id) broker-and-id
                                   (note (list (state-lock-held-p broker)
                                               (connections-in-memory broker id))
                                         seen)))))
      (let ((id (make-live broker directory "a")))
        (setf broker-and-id (list broker id))
        (register directory "a" :run *new-run*)
        (say-hello broker directory id :connection *new-run*)))
    (is (equal '((t (:connection))) (car seen)))))

(defun steps-of-check (change)
  "What a check that makes CHANGE does, in order, each with whether the state lock was held. The log
also says whether another connection can see the fact."
  (let ((steps (make-notes)) (the-broker nil) (column nil) (launch nil) (database nil))
    (flet ((note-step (name &rest more)
             (note (list* name (state-lock-held-p the-broker) more) steps)))
      (with-broker (broker directory log
                    :watch-log (lambda (line)
                                 (declare (ignore line))
                                 (when the-broker
                                   (note-step 'log (with-connection (database)
                                                     (and (column launch column) :seen))))))
        (setf launch (due-change change broker directory)
              column (if (eq change :retirement) :retired-at :registered-at)
              database (pomo:query "select current_database()" :single)
              the-broker broker)
        (call-with-notes-of-calls
         '(live-launches read-launch read-registration observe store-fact
           open-launch-socket close-launch-socket delete-launch-files)
         (lambda (name &rest arguments)
           (declare (ignore arguments))
           (note-step name))
         (lambda () (check-launches broker)))))
    (reverse (car steps))))

(test the-path-keeps-its-order
  (let ((under-the-lock '((live-launches t) (read-launch t) (read-registration t) (observe t)
                          (store-fact t) (log t :seen))))
    (is (equal (append under-the-lock '((open-launch-socket nil)))
               (steps-of-check :registration)))
    (is (equal (append under-the-lock '((close-launch-socket nil) (delete-launch-files nil)))
               (steps-of-check :retirement)))))

(test a-failed-effect-does-not-stop-the-next
  (dolist (failure (list (lambda () *failure*) (lambda () (error *failure*))))
    (with-broker (broker directory log)
      (let* ((id (make-ended broker directory "a"))
             (lines (call-with-wrapper 'close-launch-socket
                                       (lambda (close &rest arguments)
                                         (apply close arguments)
                                         (funcall failure))
                                       (lambda () (check broker log)))))
        (is (= 2 (length lines)))
        (is (logged-p (second lines) (launch-id-text id) *failure*))
        (is (retired-p id))
        (is (null (remaining-files directory id)))
        (is (null (check broker log))))))
  (with-broker (broker directory log)
    (make-ended broker directory "a")
    (let ((lines (call-with-failure
                  'close-launch-socket
                  (lambda ()
                    (call-with-failure 'delete-launch-files (lambda () (check broker log)))))))
      (is (= 3 (length lines)))
      (is (logged-p (second lines) "close-socket" *failure*))
      (is (logged-p (third lines) "delete-files" *failure*)))))

;;; Which launches live

(test a-present-launch-is-registered-and-served
  (with-broker (broker directory log :handler (lambda (broker id connection)
                                                (declare (ignore broker))
                                                (echo id connection)))
    (let ((id (register directory "a")))
      ;; A new thread has no current connection.
      (sb-thread:join-thread (sb-thread:make-thread (lambda () (check-launches broker))))
      (is (live-p id))
      (with-client (client (socket-path id directory))
        (is (served-p client "before"))
        (let ((before (snapshot broker directory id)))
          (is (null (check broker log)))
          (is (equal before (snapshot broker directory id))))
        (is (served-p client "after"))))))

(test a-gone-launch-is-retired
  (with-broker (broker directory log)
    (with-process (process "sleep" "60")
      (let ((id (make-live broker directory "a" :pid (sb-ext:process-pid process))))
        (with-client (client (socket-path id directory))
          (wait-until (lambda () (connections (server broker) id)))
          (end-process process)
          (check-launches broker)
          (is (eq :end (receive client))))
        (is (retired-p id))
        (is (not (socket-open-p (server broker) id)))
        (is (null (remaining-files directory id)))
        (let ((row (row id)))
          (is (null (check broker log)))
          (is (equal row (row id))))))))

(test only-its-own-process-retires-a-launch
  (with-broker (broker directory log)
    (let* ((others (list (make-live broker directory "a") (make-live broker directory "c")))
           (ended (make-ended broker directory "b"))
           (before (apply #'snapshot broker directory others)))
      (check-launches broker)
      (is (retired-p ended))
      (is (equal before (apply #'snapshot broker directory others))))))

(test the-stored-process-decides
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a")))
      (register directory "a" :later 1 :run *new-run*)
      (let ((lines (check broker log)))
        (is (= 1 (length lines)))
        (is (logged-p (first lines) (registration-path directory id) "another process")))
      (is (live-p id) "the file names a process that has gone")
      (is (equal *run* (column id :run)))
      (register directory "a")
      (pomo:execute "update launches set start_ticks = start_ticks + 1")
      (check-launches broker)
      (is (retired-p id) "the file names a process that is present"))))

(test a-launch-without-a-good-file-stays-live
  (with-broker (broker directory log)
    (let* ((id (make-live broker directory "a"))
           (before (row id)))
      (write-file (registration-path directory id) "{}")
      (is (= 1 (length (check broker log))))
      (is (equal before (row id)))
      (sb-posix:unlink (registration-path directory id))
      (is (null (check broker log)))
      (is (equal before (row id)))
      (is (socket-open-p (server broker) id)))))

(defun conclusions-of-check (broker)
  "What a check passes to DECIDE about each process, with the evidence."
  (let ((conclusions (make-notes)))
    (call-with-notes-of-calls '(make-check)
                              (lambda (name registration &rest conclusion)
                                (declare (ignore name registration))
                                (note conclusion conclusions))
                              (lambda () (check-launches broker)))
    (car conclusions)))

(test a-launch-of-another-namespace-is-left-alone
  (with-broker (broker directory log)
    (let ((id (make-ended broker directory "a")))
      (pomo:execute "update launches set pid_namespace = pid_namespace + 1, boot = $1" *run*)
      (is (equal '((:unknown)) (conclusions-of-check broker)))
      (is (live-p id))
      (is (equal '(:socket :directory :registration) (remaining-files directory id))))))

(test a-process-that-is-not-known-changes-nothing
  (with-broker (broker directory log)
    (let ((id (with-process (process "sleep" "60")
                (register directory "a" :pid (sb-ext:process-pid process)))))
      (write-file (registration-path directory id) "{}")
      (is (equal '((:unknown)) (conclusions-of-check broker)))
      (is (null (read-launch id)))
      (is (equal '(:directory :registration) (remaining-files directory id))))))

(test a-launch-that-ended-unseen-is-cleared-away
  (with-broker (broker directory log)
    (let ((id (with-process (process "sleep" "60")
                (register directory "a" :pid (sb-ext:process-pid process)))))
      (is (null (check broker log)))
      (is (null (read-launch id)))
      (is (null (remaining-files directory id))))))

(test each-launch-is-checked-once
  (with-broker (broker directory log)
    (let ((checked (make-notes))
          (without-file (make-live broker directory "a"))
          (with-file (make-live broker directory "b"))
          (retired (make-ended broker directory "c"))
          (new (register directory "d")))
      (check-launches broker)
      (is (retired-p retired))
      (sb-posix:unlink (registration-path directory without-file))
      (call-with-notes-of-calls '(read-launch)
                                (lambda (name id)
                                  (declare (ignore name))
                                  (note (launch-id-text id) checked))
                                (lambda () (check-launches broker)))
      (is (equal (mapcar #'launch-id-text (list without-file with-file new))
                 (sort (car checked) #'string<))))))

;;; What the next check repairs

(test the-next-check-opens-the-socket
  (with-broker (broker directory log)
    (let ((id (register directory "a")))
      (sb-posix:rmdir (launch-directory id directory))
      (check-launches broker)
      (is (live-p id))
      (is (not (socket-open-p (server broker) id)))
      (is (not (exists-p (launch-directory id directory))))
      (sb-posix:mkdir (launch-directory id directory) #o700)
      (check-launches broker)
      (with-client (client (socket-path id directory))
        (is (not (null client)))))))

(test the-next-check-finishes-a-retirement
  (with-broker (broker directory log)
    (let ((id (make-ended broker directory "a")))
      ;; The broker stopped between the commit and the effects.
      (close-launch-socket (server broker) id)
      (store-facts pomo:*database*
                   (list :launch-retired :launch (launch-id-text id) :evidence :rebooted))
      (is (equal '(:socket :directory :registration) (remaining-files directory id)))
      (is (null (check broker log)))
      (is (null (remaining-files directory id)))))
  (with-broker (broker directory log)
    (let* ((id (make-ended broker directory "a"))
           (foreign (path (launch-directory id directory) "foreign")))
      (write-file foreign)
      (check-launches broker)
      (is (retired-p id))
      (is (equal '(:directory :registration) (remaining-files directory id)))
      (sb-posix:unlink foreign)
      (check-launches broker)
      (is (null (remaining-files directory id))))))

(test a-launch-that-stopped-accepting-is-opened-again
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a")))
      (setf (car log) '())
      ;; ACCEPT fails from now on, also when the thread calls it only later.
      (sb-bsd-sockets:socket-shutdown
       (postal-broker/socket-server::launch-socket-listener (launch-socket (server broker) id))
       :direction :io)
      (wait-until (lambda () (car log)))
      (is (logged-p (first (car log)) (launch-id-text id) "no longer accepts"))
      (is (not (socket-open-p (server broker) id)))
      (is (null (check broker log)))
      (is (socket-open-p (server broker) id))
      (is (live-p id)))))

;;; Failures

(test a-bad-launch-does-not-stop-the-check
  (with-broker (broker directory log)
    (let ((good (loop for name in '("a" "c" "e") collect (register directory name)))
          (failing (register directory "b"))
          (bad (register directory "d")))
      (write-file (registration-path directory bad) "{}")
      (write-file (path directory "registrations" "not-a-launch.json"))
      (store-facts pomo:*database* (list* :launch-registered :launch "not-a-launch"
                                          (cdddr *registered*)))
      (let ((lines (call-with-wrapper 'observe
                                      (let ((calls 0))
                                        (lambda (observe pid)
                                          (if (= 2 (incf calls))
                                              (error *failure*)
                                              (funcall observe pid))))
                                      (lambda () (check broker log)))))
        ;; The order of the files is the file system's, so any of the four can be the one.
        (is (= 1 (count-if (lambda (line) (logged-p line *failure*)) lines)))
        (is (= 1 (count-if (lambda (line) (logged-p line "not-a-launch: ")) lines)))
        (is (= 2 (count-if (lambda (line) (logged-p line "bad file ")) lines)))
        (is (= 3 (count-if (lambda (line) (logged-p line "launch-registered ")) lines))))
      (check-launches broker)
      (is (every #'live-p (cons failing good)))
      (is (= 4 (length (open-launches (server broker))))))))

(test only-an-error-makes-a-bad-launch
  (with-broker (broker directory log)
    (let ((id (register directory "a")))
      (signals storage-condition
        (call-with-wrapper 'observe
                           (lambda (observe pid)
                             (declare (ignore observe pid))
                             (error 'storage-condition))
                           (lambda () (check-launches broker))))
      (is (null (car log)))
      (is (null (read-launch id))))))

(defun check-loses-the-store (broker log backend &optional (name 'live-launches) (call 1))
  "Check that a check signals the error when the connection is lost just after call number CALL of
the function NAME, and logs nothing. Lost means for good, so the broker can do no more."
  (let ((calls 0))
    (setf (car log) '())
    (signals cl-postgres:database-error
      (call-with-wrapper name
                         (lambda (function &rest arguments)
                           (multiple-value-prog1 (apply function arguments)
                             (when (= call (incf calls))
                               (end-backend backend))))
                         (lambda ()
                           (call-with-notes-of-calls
                            '(usable-p)
                            (lambda (name store)
                              (declare (ignore name store))
                              (is (state-lock-held-p broker)))
                            (lambda () (check-launches broker))))))
    (is (= call calls) "nothing after it")
    (is (null (car log)))))

(test a-lost-connection-ends-the-check
  (dolist (loss '((live-launches) (read-registration 2) (observe 2) (store-fact)))
    (with-broker (broker directory log)
      (let* ((ids (list (make-live broker directory "a")
                        (make-live broker directory "b")
                        (if (equal loss '(store-fact))
                            (make-ended broker directory "c")
                            (make-live broker directory "c"))))
             (database (pomo:query "select current_database()" :single))
             (before (apply #'snapshot broker directory ids)))
        (apply #'check-loses-the-store broker log (backend) loss)
        (with-connection (database)
          (is (equal before (apply #'snapshot broker directory ids)) "~A" loss))
        (signals cl-postgres:database-error (check-launches broker))
        (is (null (car log)))))))

(test unreadable-registrations-stop-no-live-launch
  (with-broker (broker directory log)
    (let ((live (make-live broker directory "a"))
          (ended (make-ended broker directory "b"))
          (new (register directory "c"))
          (registrations (path directory "registrations"))
          (elsewhere (path directory "elsewhere")))
      (close-launch-socket (server broker) live)
      (sb-posix:rename registrations elsewhere)
      (write-file registrations)
      (let ((lines (check broker log)))
        (is (= 1 (count-if (lambda (line) (logged-p line "cannot be listed")) lines))))
      (is (null (check broker log)))
      (is (socket-open-p (server broker) live))
      (is (live-p live))
      (is (retired-p ended) "its process decides, not its file")
      (is (null (read-launch new)))
      (is (equal '(:directory) (remaining-files directory new)))
      (sb-posix:unlink registrations)
      (sb-posix:rename elsewhere registrations)
      (check-launches broker)
      (is (live-p new))
      (is (null (remaining-files directory ended))))))

;;; The log

(defun check-logged-once (broker log &rest texts)
  "Check that a check logs one line, with TEXTS, and the next two log nothing."
  (let ((lines (check broker log)))
    (is (= 1 (length lines)) "~S" lines)
    (is (apply #'logged-p (first lines) texts) "~S" lines))
  (loop repeat 2
        do (is (null (check broker log)))))

(test a-lasting-problem-is-logged-once
  (with-broker (broker directory log)
    (let* ((id (make-live broker directory "a"))
           (file (registration-path directory id))
           (good (path directory "good"))
           (bad (path directory "bad")))
      (sb-posix:rename file good)
      (write-file bad "{}")
      (flet ((put (source)
               "Make SOURCE the file. It keeps its inode and its time."
               (when (exists-p file) (sb-posix:unlink file))
               (when source (sb-posix:link source file))))
        (put bad)
        (check-logged-once broker log file)
        (dolist (repaired (list good nil))
          (put repaired)
          (is (null (check broker log)))
          (put bad)
          (check-logged-once broker log file))
        (sb-posix:utime file 1 1)
        (check-logged-once broker log file)
        (put nil)
        (write-file file "{\"another\": 1}")
        (sb-posix:utime file 1 1)
        (check-logged-once broker log file)
        (put good)
        (is (null (check broker log)))
        (register directory "a" :later 1)
        (check-logged-once broker log file "another process")
        (put good)
        (is (null (check broker log)))))))

(defun check-logged-again (broker log break repair &rest texts)
  "Check that the problem that BREAK makes is logged once, and again after REPAIR."
  (loop repeat 2
        do (funcall break)
           (apply #'check-logged-once broker log texts)
           (funcall repair)
           (is (null (check broker log))))
  (is (zerop (hash-table-count (postal-broker/broker::broker-problems broker)))))

(test a-lasting-problem-of-a-launch-is-logged-once
  (with-broker (broker directory log)
    (let* ((id (make-live broker directory "a"))
           (launch-directory (launch-directory id directory))
           (bad-name (path directory "registrations" "x")))
      (check-logged-again broker log
                          (lambda ()
                            (close-launch-socket (server broker) id)
                            (sb-posix:unlink (socket-path id directory))
                            (sb-posix:rmdir launch-directory))
                          (lambda () (sb-posix:mkdir launch-directory #o700))
                          (launch-id-text id) "open-socket")
      (check-logged-again broker log
                          (lambda () (write-file bad-name))
                          (lambda () (sb-posix:unlink bad-name))
                          bad-name)
      (call-with-failure 'observe
                         (lambda () (check-logged-once broker log (launch-id-text id) *failure*))))
    (let ((id (register directory "c")))
      (sb-posix:rmdir (launch-directory id directory))
      (is (= 2 (length (check broker log))) "the fact and the problem")
      (call-with-failure 'observe
                         (lambda ()
                           (is (= 1 (count-if (lambda (line)
                                                (logged-p line (launch-id-text id) *failure*))
                                              (check broker log)))
                               "another problem of the same launch")))
      (sb-posix:mkdir (launch-directory id directory) #o700))
    (let* ((id (make-ended broker directory "b"))
           (foreign (path (launch-directory id directory) "foreign")))
      (write-file foreign)
      (is (= 2 (length (check broker log))) "the fact and the problem")
      (is (null (check broker log)))
      (sb-posix:unlink foreign)
      (is (null (check broker log)))
      (is (zerop (hash-table-count (postal-broker/broker::broker-problems broker)))))))

(test each-fact-is-one-log-line
  (with-broker (broker directory log)
    (with-process (process "sleep" "60")
      (let* ((pid (sb-ext:process-pid process))
             (ticks (stat-start-ticks (stat-line pid)))
             (id (register directory "a" :pid pid :project "a\"b\\c")))
        (flet ((run-values (run)
                 (format nil "run=~S project=\"a\\\"b\\\\c\" worktree=\"/tmp/a b\" ~
                              harness=\"claude\" confinement=\"jailed\"" run))
               (check-line (control &rest arguments)
                 (let ((lines (check broker log)))
                   (is (equal (list (apply #'format nil control arguments)) lines)))
                 (is (null (check broker log)))))
          (check-line "launch-registered a@~D-1 boot=~S pid-namespace=~D start-ticks=~D ~A"
                      pid (boot) (pid-namespace) ticks (run-values *run*))
          (change-launch broker id
                         (constantly (make-report-received
                                      :connection *run*
                                      (make-report-conversation *request-id* "né"))))
          (is (equal (list (format nil "conversation-changed a@~D-1 conversation=\"né\"" pid))
                     (car log)))
          (register directory "a" :pid pid :project "a\"b\\c" :run *new-run*)
          (check-line "run-started a@~D-1 ~A conversation=null" pid (run-values *new-run*))
          (end-process process)
          (check-line "launch-retired a@~D-1 evidence=process-ended" pid))))))

(test a-log-line-is-one-line
  (with-broker (broker directory log)
    (write-file (path directory "registrations"
                      (format nil "a~%launch-retired b~Cc" (code-char 133))))
    (check-logged-once broker log "a launch-retired b c")))

(test a-failing-log-changes-nothing
  (with-broker (broker directory log :watch-log (lambda (line)
                                                  (declare (ignore line))
                                                  (error *failure*)))
    (is (socket-open-p (server broker) (make-live broker directory "a")))
    (let ((ended (make-ended broker directory "b")))
      (check-launches broker)
      (is (null (remaining-files directory ended)))
      (is (= 3 (length (car log)))))))

(test a-report-of-the-server-is-logged
  (with-broker (broker directory log :handler (lambda (broker id connection)
                                                (declare (ignore broker id connection))
                                                (error *failure*)))
    (let ((id (make-live broker directory "a")))
      (setf (car log) '())
      (with-client (client (socket-path id directory))
        (is (eq :end (receive client))))
      (is (= 1 (length (car log))))
      (is (logged-p (first (car log)) (launch-id-text id) *failure*)))))

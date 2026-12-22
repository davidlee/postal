(in-package #:postal-broker/tests)

;;;; A broker with a directory, a database and a log of its own, its launches, and its failures.

(defparameter *run* "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e")
(defparameter *new-run* "22222222-2222-4222-8222-222222222222")
(defparameter *instance* "11111111-1111-4111-8111-111111111111")

;;; The broker

(defun server (broker)
  (postal-broker/broker::broker-server broker))

(defun state-lock-held-p (broker)
  (sb-thread:holding-mutex-p (postal-broker/broker::broker-lock broker)))

(defun call-with-broker (work &key (watch-log (constantly nil)) limits)
  (with-runtime-directory (directory)
    (with-test-database (store)
      (let* ((log (make-notes))
             (broker (apply #'make-broker store directory (lambda (line)
                                                            (note line log)
                                                            (funcall watch-log line))
                            limits)))
        (with-connection ((pomo:query "select current_database()" :single))
          (unwind-protect (funcall work broker directory log)
            (dolist (owner (listener-owners (server broker)))
              (close-launch-socket (server broker) owner))
            (wait-until (lambda () (null (threads-of ""))))))))))

(defmacro with-broker ((broker directory log &rest settings) &body body)
  "Evaluate BODY with a broker on a runtime directory and a database of its own. LOG is bound to the
notes of its log. Postmodern's current connection is not the broker's, which may be in use by
another thread, so it sees only what is committed."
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
                                  (later 0) (harness "claude") (worktree "/tmp/a b")
                                  (confinement "jailed") (send-cap nil))
  "Write the registration of NAME@PID-1, a process that runs, and make the launch's directory.
With LATER, the file names a process that started that many ticks after it. SEND-CAP, when
not NIL, is written as the send_cap field. Return the ID."
  (let ((id (parse-launch-id (format nil "~A@~D-1" name pid) directory)))
    (write-file (registration-path directory id)
                (format nil "{\"version\": 1, \"run\": ~S, \"boot\": ~S, \"pid_namespace\": ~D,
                              \"start_ticks\": ~D, \"project\": ~S, \"worktree\": ~S,
                              \"harness\": ~S, \"confinement\": ~S~@[, \"send_cap\": ~D~]}"
                        run (boot) (pid-namespace)
                        (+ later (stat-start-ticks (stat-line pid))) project
                        worktree harness confinement send-cap))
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

(defun call-with-ending-launches (broker directory launches work)
  "Call WORK with the IDs of live launches, one for each of LAUNCHES (a name, or a list of a name
and keys of REGISTER), and a function that ends the process of one of them. The next check then
retires that launch, and no other."
  (labels ((start (launches ids processes)
             (if launches
                 (destructuring-bind (name &rest settings) (if (listp (first launches))
                                                              (first launches)
                                                              (list (first launches)))
                   (with-process (process "sleep" "60")
                     (start (rest launches)
                            (cons (apply #'make-live broker directory name
                                         :pid (sb-ext:process-pid process) settings)
                                  ids)
                            (cons process processes))))
                 (let ((ids (reverse ids)) (processes (reverse processes)))
                   (funcall work ids
                            (lambda (id)
                              (end-process (nth (position id ids :test #'eq) processes))))))))
    (start launches '() '())))

(defmacro with-ending-launches ((broker directory end &rest launches) &body body)
  "Evaluate BODY with END a function that ends the process of a launch, and each of LAUNCHES,
(VARIABLE NAME . SETTINGS), the ID of a live launch with that name and those keys of REGISTER."
  `(call-with-ending-launches ,broker ,directory
                              (list ,@(loop for (nil name . settings) in launches
                                            collect `(list ,name ,@settings)))
                              (lambda (ids ,end)
                                (declare (ignorable ,end))
                                (destructuring-bind ,(mapcar #'first launches) ids
                                  (declare (ignorable ,@(mapcar #'first launches)))
                                  ,@body))))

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

(defun call-with-failure (failure work &optional (condition *failure*))
  "Call WORK while FAILURE fails: :COMMIT, or a function, after it has done its work. The function
signals CONDITION, a text or a type."
  (if (eq failure :commit)
      (call-with-failing-commit work)
      (call-with-wrapper failure
                         (lambda (function &rest arguments)
                           (apply function arguments)
                           (error condition))
                         work)))

(defun broker-backend (broker)
  "The number of the server's process for the broker's own connection, which must be idle."
  (let ((pomo:*database* (postal-broker/broker::broker-store broker)))
    (backend)))

(defun call-losing-the-reply-to-commit (broker work)
  "Call WORK. When PostgreSQL has carried out a COMMIT of the broker, the broker's connection is
lost. What the broker gets in place of the reply is the driver's own error."
  (let ((backend (broker-backend broker)))
    (call-with-wrapper 'cl-postgres:exec-query
                       (lambda (exec-query connection query &rest arguments)
                         (multiple-value-prog1 (apply exec-query connection query arguments)
                           (when (and (eq connection (postal-broker/broker::broker-store broker))
                                      (equal query "COMMIT"))
                             (end-backend backend)
                             (funcall exec-query connection "select 1"))))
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

;;; The next broker

(defun call-with-next-broker (broker directory work &key limits (log #'identity))
  "Call WORK with a new broker on the database and the runtime directory of BROKER, as after a
restart. BROKER is stopped, which joins its referee runs, and its store is closed first. The new
broker has LIMITS, the keys of MAKE-BROKER (the registry, the referee limit, the thread starter),
and LOG, all in place before its first check, which it has done, so that its sockets are open.
However WORK ends, the new broker is stopped and its threads have ended before its store is
closed."
  (stop-broker broker)
  (ignore-errors (close-store (postal-broker/broker::broker-store broker)))
  (let* ((store (open-store (connection-arguments (pomo:query "select current_database()"
                                                              :single))))
         (next (apply #'make-broker store directory log limits)))
    (unwind-protect (progn (check-launches next)
                           (funcall work next))
      (stop-broker next)
      (wait-until (lambda () (null (threads-of ""))))
      (ignore-errors (close-store store)))))

;;; The memory

(defun hello (run)
  (make-hello *request-id* run :adapter *instance* 1 :any))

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

(defun undetached (broker)
  (postal-broker/broker::broker-undetached broker))

(defun await-empty-memory (broker)
  "Wait until no connection is attached to any launch."
  (wait-until (lambda () (zerop (hash-table-count (postal-broker/broker::broker-memory broker))))))

;;; Threads that wait for the state lock

(defun waiting-for-state-lock-p (broker thread)
  "Whether THREAD waits for the state lock at this moment, as SBCL itself records it."
  (eq (postal-broker/broker::broker-lock broker) (sb-thread::thread-waiting-for thread)))

(defun await-at-state-lock (broker &optional (count 1))
  "Wait until COUNT threads wait for the state lock."
  (wait-until (lambda ()
                (= count (count-if (lambda (thread) (waiting-for-state-lock-p broker thread))
                               (sb-thread:list-all-threads))))))

;;; Messages. Each is made from the text of its fields, as a client would send it.

(defun hello-line (&key (run *run*) (role "adapter") (id *request-id*) (version 1)
                        (instance *instance*) (started 1) wake)
  "WAKE, \"any\" or \"conversation\", says how the adapter can be woken. NIL leaves the field out."
  (format nil "{\"type\":\"hello\",\"id\":~S,\"version\":~D,\"run\":~S,\"role\":~S~@[,~A~]}"
          id version run role
          (and (equal role "adapter")
               (format nil "\"instance\":~S,\"started\":~D~@[,\"wake\":~S~]"
                       instance started wake))))

(defun report-line (conversation &optional (id *request-id*))
  (format nil "{\"type\":\"report-conversation\",\"id\":~S,\"conversation\":~S}" id conversation))

(defun turn-line (conversation turn &optional (id *request-id*))
  (format nil "{\"type\":\"report-turn\",\"id\":~S,\"conversation\":~S,\"turn\":~S}"
          id conversation turn))

(defvar *requests* 0 "How many request IDs the tests have made.")

(defun next-request-id ()
  "A request ID that no other has been, and no test fixes."
  (format nil "11111111-0000-4000-8000-~12,'0D" (incf *requests*)))

(defun json-line (pairs)
  "The JSON object of PAIRS, a list of alternating keys and values, with its keys in that order."
  (format nil "{~{~A~^,~}}"
          (loop for (key value) on pairs by #'cddr
                collect (format nil "~A:~A" (com.inuoe.jzon:stringify key)
                                (com.inuoe.jzon:stringify value)))))

(defun reverse-pairs (pairs)
  "PAIRS, alternating keys and values, with the last pair first."
  (loop for (key . value) in (reverse (loop for (key value) on pairs by #'cddr
                                            collect (cons key value)))
        collect key
        collect value))

(defun request-line (type fields &key (id (next-request-id)) reversed)
  "The line of a request of TYPE with FIELDS, alternating names and values, and a new ID unless
one is given. REVERSED puts the keys in the opposite order."
  (let ((pairs (list* "type" type "id" id fields)))
    (json-line (if reversed (reverse-pairs pairs) pairs))))

(defun notice-line (deliveries &optional (id *request-id*))
  (request-line "report-notice" (list "deliveries" (coerce deliveries 'vector)) :id id))

(defun line-id (line)
  "The ID of the request in LINE."
  (gethash "id" (com.inuoe.jzon:parse line)))

(defun exchange (client line)
  "Send LINE, and return the answer as a table, or :END."
  (send-line client line)
  (let ((answer (receive client)))
    (if (stringp answer)
        (com.inuoe.jzon:parse answer)
        answer)))

(defun code-of (answer)
  "The code of an error, or NIL for a result."
  (and (hash-table-p answer) (values (gethash "code" answer))))

(defun accepted-p (client line)
  "Whether LINE gets a result."
  (let ((answer (exchange client line)))
    (and (hash-table-p answer) (equal "result" (gethash "type" answer)))))

(defun greeted-p (client &rest fields)
  "Whether the hello with FIELDS, those of HELLO-LINE, is accepted."
  (accepted-p client (apply #'hello-line fields)))

;;; The human's and admin's sockets and their hellos

(defun owner-socket-path (owner directory)
  "The path of OWNER's socket: a launch ID's socket, or the human's or admin's."
  (if (keywordp owner)
      (multiple-value-bind (socket-directory name) (socket-place owner directory)
        (path socket-directory name))
      (socket-path owner directory)))

(defun owner-hello-line (owner &key (id *request-id*))
  "The hello line of the human or admin OWNER, with only type, id, version and role."
  (json-line (list "type" "hello" "id" id "version" 1 "role"
                   (ecase owner
                     (:human "human")
                     (:admin "admin")))))

(defun owner-greeted-p (client owner)
  "Whether CLIENT, on OWNER's socket, is accepted after the hello of OWNER."
  (if (keywordp owner)
      (accepted-p client (owner-hello-line owner))
      (greeted-p client)))

(defmacro with-owner-client ((client owner directory) &body body)
  "Evaluate BODY with CLIENT, greeted as OWNER (:human or :admin), on OWNER's socket."
  `(with-client (,client (owner-socket-path ,owner ,directory))
     (is (owner-greeted-p ,client ,owner))
     ,@body))

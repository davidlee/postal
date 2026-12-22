(in-package #:postal-broker/tests)

;;;; The broker as a program. Each process gets a runtime directory and a database of its own, and
;;;; never one of the user's.

(defun broker-environment (directory database interval &key (notify "") environment)
  "The whole environment of a broker. Nothing of ours that could lead to another directory or
database is passed on. POSTAL_NOTIFY is NOTIFY, blank unless given. ENVIRONMENT, a list of
NAME=value texts, is added last: a variable of it replaces one of the same name."
  (unless (and (eql 0 (search "/tmp/postal-" directory))
               (eql 0 (search "postal_test_" database)))
    (error "~A and ~A are not a test's own directory and database." directory database))
  (append (remove-if (lambda (variable)
                       (some (lambda (prefix) (eql 0 (search prefix variable)))
                             (append '("PG" "POSTAL_" "XDG_RUNTIME_DIR=")
                                     (mapcar (lambda (entry)
                                               (subseq entry 0 (1+ (position #\= entry))))
                                             environment))))
                     (sb-ext:posix-environ))
          (loop for name in '("PGHOST" "PGPORT" "PGUSER")
                collect (format nil "~A=~A" name (required-env name)))
          (list (format nil "PGDATABASE=~A" database)
                (format nil "POSTAL_RUNTIME_DIR=~A" directory)
                (format nil "POSTAL_CHECK_INTERVAL_MS=~A" interval)
                (format nil "POSTAL_NOTIFY=~A" notify))
          environment))

(defparameter *end-with-the-test*
  "(sb-thread:make-thread (lambda ()
                            (read-line *standard-input* nil)
                            (sb-ext:exit :code 99 :abort t)))"
  "A form that ends the broker when its input closes, at the latest when this Lisp ends.")

(defparameter *load-the-broker*
  '("(require :asdf)"
    "(handler-bind ((warning #'muffle-warning))
       (let ((*standard-output* (make-broadcast-stream)))
         (asdf:load-system \"postal-broker\")))")
  "What the start script does too. Only a broker with FORMS needs it earlier.")

(defun call-with-broker-process (work directory database &key forms (interval 100) (log :stream)
                                                  (notify "") environment)
  (call-with-process work "sbcl"
                     `("--noinform" "--non-interactive"
                       ,@(loop for form in `(,*end-with-the-test*
                                             ,@(and forms (append *load-the-broker* forms)))
                               collect "--eval" collect form)
                       "--load" ,(namestring (asdf:system-relative-pathname
                                              "postal-broker" "scripts/start.lisp")))
                     :environment (broker-environment directory database interval :notify notify
                                                                           :environment environment)
                     :error log))

(defmacro with-broker-process ((broker directory database &rest settings) &body body)
  "Evaluate BODY while BROKER, a process, runs on DIRECTORY and DATABASE. FORMS, if any, are evaluated
after the broker was loaded and before it starts. INTERVAL is in milliseconds. LOG is a stream for the
broker's log; without it, AWAIT-LOG reads the log."
  `(call-with-broker-process (lambda (,broker) ,@body) ,directory ,database ,@settings))

(defun await-log (broker text)
  "Read the log until a line has TEXT, and return that line."
  (within (20)
    (loop for line = (read-line (sb-ext:process-error broker) nil)
          while line
          when (search text line)
            return line
          finally (error "The log ended without ~S." text))))

(defmacro with-started-broker ((broker directory database &rest settings) &body body)
  `(with-broker-process (,broker ,directory ,database ,@settings)
     (await-log ,broker "has started")
     ,@body))

(defun await-exit (process &optional (limit 5))
  "The exit code."
  (wait-until (lambda () (not (sb-ext:process-alive-p process))) limit)
  (sb-ext:process-exit-code process))

(defun signal-pending-p (pid signal)
  (let ((pending (uiop:read-file-lines (format nil "/proc/~D/status" pid))))
    (some (lambda (line)
            (and (member (subseq line 0 (position #\: line)) '("SigPnd" "ShdPnd") :test #'string=)
                 (logbitp (1- signal) (parse-integer line :start (1+ (position #\: line))
                                                          :radix 16))))
          pending)))

(defun send-signal (process &optional (signal sb-posix:sigterm))
  "Send SIGNAL, and wait until a thread of PROCESS has taken it."
  (sb-ext:process-kill process signal)
  (wait-until (lambda () (not (ignore-errors
                               (signal-pending-p (sb-ext:process-pid process) signal))))))

(defun await-launch (id directory)
  "Wait until a client can connect, and return it."
  (wait-until (lambda () (ignore-errors (connect-client (socket-path id directory)))) 10))

;;; The database, from outside the broker

(defmacro with-uncommitted ((database statement) &body body)
  "Evaluate BODY while another connection to DATABASE has carried out STATEMENT and not committed
it. Its locks end with BODY."
  `(with-connection (,database)
     (pomo:execute "begin")
     (pomo:execute ,statement)
     ,@body))

(defmacro with-locked-launches ((database) &body body)
  `(with-uncommitted (,database "lock table launches in exclusive mode")
     ,@body))

(defun backends (database condition)
  "The server's processes for the connections to DATABASE, but for our own, that meet CONDITION."
  (with-admin-connection ()
    (pomo:query (format nil "select pid from pg_stat_activity where datname = $1 and ~A" condition)
                database :column)))

(defun await-database-lock (database)
  "Wait until the broker waits for a lock that the test holds."
  (wait-until (lambda () (backends database "wait_event_type = 'Lock'")) 20))

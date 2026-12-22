;;;; The broker as a program: its settings, its start, its log, its signals and its end.
;;;;
;;;; The main thread does the checks. So whatever leaves them ends the program, and a stop closes the
;;;; sockets only when no check can open them again. The program ends with EXIT-NOW alone, which
;;;; waits for no thread: one that parses a long line may go on for seconds.

(defpackage #:postal-broker/main
  (:use #:cl)
  (:import-from #:postal-broker/core/fields #:control-character-p #:digits-p)
  (:import-from #:postal-broker/condition-text #:condition-text)
  (:import-from #:postal-broker/runtime-files
                #:runtime-directory #:create-runtime-directories #:take-directory-lock)
  (:import-from #:postal-broker/store #:open-store)
  (:import-from #:postal-broker/broker
                #:make-broker #:log-line #:check-launches #:request-stop #:stopping-p #:stop-broker
                #:broker-notifier)
  (:import-from #:postal-broker/notifier #:make-notifier)
  (:export #:write-log #:run-broker #:notify-command #:main))

(in-package #:postal-broker/main)

(defun exit-now (code)
  "End the process as it is: nothing is unwound, and no thread is waited for."
  (sb-ext:exit :code code :abort t))

;;; The log

(defconstant +line-limit+ 4096
  "The octets that Linux takes at once, or not at all, for a pipe that can be written.")

(sb-ext:defglobal *log-lock* (sb-thread:make-mutex :name "postal output"))

(defun write-octets (descriptor octets)
  (sb-sys:with-pinned-objects (octets)
    (sb-posix:write descriptor (sb-sys:vector-sap octets) (length octets))))

(defun write-log (text &optional (descriptor 2))
  "Write TEXT as one line, cut to what one write takes. This never waits, because changes are logged
with the state lock held: a line is lost when nobody reads the log, and when nobody can. One thread at a
time writes, so that what was free when it looked is still free."
  (let ((octets (sb-ext:string-to-octets (substitute-if #\Space #'control-character-p text)
                                         :external-format :utf-8)))
    (sb-thread:with-recursive-lock (*log-lock*)
      (when (sb-sys:wait-until-fd-usable descriptor :output 0 nil)
        (ignore-errors
         (write-octets descriptor
                       (concatenate '(simple-array (unsigned-byte 8) (*))
                                    (subseq octets 0 (min (length octets) (1- +line-limit+)))
                                    '(10))))))))

;;; The signals

(defun on-stop-signal (action)
  "From now on SIGTERM, or an interrupt from the terminal, calls ACTION instead of unwinding the
main thread, as SBCL would. Any thread may have to do that, whatever it was doing, so ACTION may
take no lock."
  (dolist (signal (list sb-posix:sigterm sb-posix:sigint))
    (sb-sys:enable-interrupt signal (lambda (signal info context)
                                      (declare (ignore signal info context))
                                      (funcall action)))))

;;; The broker

(defun check-until-stopped (broker interval)
  "Check, with INTERVAL seconds in between, until a signal asks for a stop. A pipe ends the wait."
  (multiple-value-bind (wakened waker) (sb-posix:pipe)
    (on-stop-signal (lambda ()
                      (unless (stopping-p broker)
                        (request-stop broker)
                        (write-octets waker (make-array 1 :element-type '(unsigned-byte 8)
                                                          :initial-element 0)))))
    (log-line broker "the broker has started")
    (loop until (stopping-p broker)
          do (check-launches broker)
             (sb-sys:wait-until-fd-usable wakened :input interval nil))))

(defun run-broker (directory connection-arguments log &key (interval 1) limits notify-command)
  "Run a broker on the runtime directory DIRECTORY and the database of CONNECTION-ARGUMENTS, those
of CONNECT, and return once a signal has stopped it. INTERVAL is the seconds between two checks. LOG
and LIMITS are the last arguments of MAKE-BROKER. NOTIFY-COMMAND is the notification program, or NIL
for none. Both locks are taken before anything changes, and last until the process ends: nothing may
close their descriptors. Call this once in a process."
  (create-runtime-directories directory)
  (take-directory-lock directory)
  (let ((broker (apply #'make-broker (open-store connection-arguments) directory log limits)))
    (if notify-command
        (setf (broker-notifier broker)
              (make-notifier notify-command (lambda (text) (log-line broker text))))
        (log-line broker "notifications are off: POSTAL_NOTIFY is blank"))
    (check-until-stopped broker interval)
    (log-line broker "the broker stops")
    (stop-broker broker)))

;;; The settings. GETENV returns the value of an environment variable, or NIL.

(defun setting (getenv name &optional default)
  "The variable NAME. An empty one counts as unset."
  (let ((value (funcall getenv name)))
    (cond ((string/= "" (or value "")) value)
          (default)
          (t (error "~A is not set." name)))))

(defun check-interval (&optional (getenv #'sb-posix:getenv))
  "POSTAL_CHECK_INTERVAL_MS, in seconds."
  (let ((text (setting getenv "POSTAL_CHECK_INTERVAL_MS" "1000")))
    (unless (and (digits-p text) (plusp (parse-integer text)))
      (error "POSTAL_CHECK_INTERVAL_MS is ~A, not a positive number." text))
    (/ (parse-integer text) 1000)))

(defun notify-command (&optional (getenv #'sb-posix:getenv))
  "POSTAL_NOTIFY: unset is the system notify-send, blank is NIL (notifications off), an
absolute path is itself, and anything else is an error."
  (let ((value (funcall getenv "POSTAL_NOTIFY")))
    (cond ((null value) "/run/current-system/sw/bin/notify-send")
          (t
           (let ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return #\Page) value)))
             (cond ((string= "" trimmed) nil)
                   ((char= (char trimmed 0) #\/) trimmed)
                   (t (error "POSTAL_NOTIFY is ~A, not an absolute path." trimmed))))))))

(defun database (&optional (getenv #'sb-posix:getenv))
  "The arguments of CONNECT, from PostgreSQL's usual variables. Only the port has a default, so that
a broker never finds a database that nobody named."
  (list :socket-directory (setting getenv "PGHOST")
        :port (parse-integer (setting getenv "PGPORT" "5432"))
        :user (setting getenv "PGUSER")
        :database (setting getenv "PGDATABASE")))

(defun main ()
  "Run the broker that the environment describes, and end the process: with 0 when a signal has
stopped it, and with 1 for any other reason. Until the checks begin there is nothing to finish, so
a signal ends it at once, and PostgreSQL undoes a migration that has not been committed."
  (setf sb-ext:*invoke-debugger-hook* ; whatever nobody handles, in any thread
        (lambda (condition hook)
          (declare (ignore hook))
          (ignore-errors (write-log (format nil "the broker fails: ~A" (condition-text condition))))
          (exit-now 1))
        *error-output* (make-broadcast-stream)) ; a warning must not wait for the log either
  (on-stop-signal (lambda () (exit-now 0)))
  (let ((code 1))
    (unwind-protect (progn (run-broker (runtime-directory) (database) #'write-log
                                       :interval (check-interval)
                                       :notify-command (notify-command))
                           (setf code 0))
      (exit-now code))))

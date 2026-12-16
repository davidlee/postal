(in-package #:postal-broker/tests)

;;;; Processes that a test starts. Each ends with the test, whatever happens in it.

(defun wait-until (condition &optional (limit 5))
  "Call CONDITION until it returns true, and return that. Signal an error after LIMIT seconds."
  (loop with deadline = (+ (get-internal-real-time) (* limit internal-time-units-per-second))
        for value = (funcall condition)
        when value
          return value
        when (> (get-internal-real-time) deadline)
          do (error "Nothing happened within ~A s." limit)
        do (sleep 0.01)))

(defmacro within ((seconds) &body body)
  "The values of BODY. Signal an error after SECONDS, which fails the test. SBCL's own condition is
no error, and would end the whole run."
  `(handler-case (sb-ext:with-timeout ,seconds ,@body)
     (sb-ext:timeout () (error "Nothing happened within ~A s." ,seconds))))

(defun end-process (process)
  "Kill PROCESS and wait, so that its parent, this Lisp, has cleared it away."
  (when (sb-ext:process-alive-p process)
    (sb-ext:process-kill process sb-posix:sigkill))
  (sb-ext:process-wait process))

(defun call-with-process (work program arguments &key (environment (sb-ext:posix-environ)) error)
  (let ((process (sb-ext:run-program program arguments
                                     :search t :wait nil :environment environment
                                     :input :stream :output :stream :error error)))
    (unwind-protect (funcall work process)
      (end-process process)
      (sb-ext:process-close process))))

(defmacro with-process ((process program &rest arguments) &body body)
  "Evaluate BODY with PROCESS running PROGRAM. Its input and output are streams."
  `(call-with-process (lambda (,process) ,@body) ,program (list ,@arguments)))

(defun tell (process line)
  (write-line line (sb-ext:process-input process))
  (finish-output (sb-ext:process-input process)))

(defun hear (process &optional (limit 20))
  "The next line of PROCESS's output. Signal an error when it takes over LIMIT seconds."
  (within (limit)
    (read-line (sb-ext:process-output process))))

(defmacro with-lisp-process ((process form) &body body)
  "Evaluate BODY while another Lisp loads the broker, evaluates FORM, prints its value as one
line, and then waits. It ends at the latest when this Lisp does, because its input closes."
  `(with-process (,process "sbcl" "--noinform" "--non-interactive"
                           "--eval" "(require :asdf)"
                           "--eval" "(let ((*standard-output* (make-broadcast-stream)))
                                       (asdf:load-system \"postal-broker\"))"
                           "--eval" (format nil "(progn (format t \"~~A~~%\" ~A)
                                                        (finish-output)
                                                        (read-line *standard-input* nil))"
                                            ,form))
     ,@body))

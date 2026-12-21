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
        do (sleep 0.002)))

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

;;; A copy of this Lisp in another PID namespace

(defun check-call (name result)
  "RESULT, that of the C function NAME, unless it means a failure."
  (when (minusp result)
    (error "~A fails: ~A" name (sb-int:strerror (sb-alien:get-errno))))
  result)

(defun fork-into-namespaces ()
  "Like fork, but the copy is the first process of a new PID namespace. The new user namespace
allows that without any privilege, and the new mount namespace keeps its mounts from all others."
  (let ((clone 56) (new-user #x10000000) (new-pid #x20000000) (new-mount #x20000)) ; x86-64
    (check-call "clone"
                (sb-alien:alien-funcall
                 (sb-alien:extern-alien "syscall" (function sb-alien:long sb-alien:long
                                                            sb-alien:unsigned-long sb-alien:long
                                                            sb-alien:long sb-alien:long sb-alien:long))
                 clone (logior new-user new-pid new-mount sb-posix:sigchld) 0 0 0 0))))

(defun mount-own-proc ()
  (check-call "mount"
              (sb-alien:alien-funcall
               (sb-alien:extern-alien "mount" (function sb-alien:int sb-alien:c-string
                                                        sb-alien:c-string sb-alien:c-string
                                                        sb-alien:unsigned-long sb-alien:unsigned-long))
               "proc" "/proc" "proc" 14 0))) ; no set-user-ID, devices or programs

(defun print-and-end (work stream)
  "Print what WORK returns, or the text of an error, and end the process at once."
  (unwind-protect
       (progn (sb-alien:alien-funcall ; what SB-POSIX:FORK does in the copy
               (sb-alien:extern-alien "sb_posix_after_fork" (function sb-alien:void)))
              (prin1 (handler-case (funcall work)
                       (error (condition) (condition-text condition)))
                     stream)
              (finish-output stream))
    (sb-ext:exit :abort t)))

(defun call-in-pid-namespace (work &key own-proc)
  "What WORK returns in a copy of this Lisp, as printed there and read here. The copy is the first
process of a new PID namespace, and its /proc is still that of the parent, unless OWN-PROC."
  (multiple-value-bind (reader writer) (sb-posix:pipe)
    (with-open-stream (reader (sb-sys:make-fd-stream reader))
      (let ((pid (with-open-stream (writer (sb-sys:make-fd-stream writer :output t))
                   (sb-impl::finalizer-thread-stop) ; a copy has only the thread that made it
                   (unwind-protect
                        (let ((pid (fork-into-namespaces)))
                          (when (zerop pid)
                            (print-and-end (lambda ()
                                             (when own-proc
                                               (mount-own-proc))
                                             (funcall work))
                                           writer))
                          pid)
                     (sb-impl::finalizer-thread-start)))))
        (unwind-protect (within (20) (read reader))
          (sb-posix:kill pid sb-posix:sigkill)
          (sb-posix:waitpid pid 0))))))

(in-package #:postal-broker/tests)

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

(defun await-no-connection ()
  "Wait until no thread serves a connection."
  (wait-until (lambda () (null (threads-of "" "connection")))))

(defun blocked-in-p (thread call)
  "Whether the kernel has THREAD waiting in the system call CALL."
  (let ((number (ecase call (:poll 7) (:accept 43) (:futex 202)))) ; x86-64
    (eql 0 (search (format nil "~D " number)
                   (ignore-errors
                    (uiop:read-file-line (format nil "/proc/self/task/~D/syscall"
                                                 (sb-thread::thread-os-tid thread))))))))

;;; Failures

(define-condition unprintable (error)
  ((problem :initarg :problem :initform "There is no text." :reader problem))
  (:documentation "An error that signals PROBLEM, a text or a type, when it is printed.")
  (:report (lambda (condition stream)
             (declare (ignore stream))
             (error (problem condition)))))

;;; Replaced functions

(defun call-with-wrapper (name wrapper work)
  "Call WORK while a call of the function NAME calls WRAPPER with that function and its
arguments instead. Wrappers nest: each has a type of its own, and the innermost call of this
function wraps the others."
  (let ((type (gensym "TEST")))
    (sb-int:encapsulate name type wrapper)
    (unwind-protect (funcall work)
      (sb-int:unencapsulate name type))))

(defstruct (hold (:predicate nil) (:copier nil))
  (reached (sb-thread:make-semaphore) :read-only t)
  (released (sb-thread:make-semaphore) :read-only t))

(defun await-held (hold)
  "Wait until the held call has been reached."
  (await-semaphore (hold-reached hold)))

(defun release (hold)
  (sb-thread:signal-semaphore (hold-released hold)))

(defun call-with-held-call (name before work &optional (when (constantly t)))
  (let ((hold (make-hold)) (calls (list 0)))
    (flet ((wait ()
             (sb-thread:signal-semaphore (hold-reached hold))
             (await-semaphore (hold-released hold))))
      (call-with-wrapper name
                         (lambda (function &rest arguments)
                           (let ((first-p (and (apply when arguments)
                                               (zerop (sb-ext:atomic-incf (car calls))))))
                             (when (and first-p before)
                               (wait))
                             (multiple-value-prog1 (apply function arguments)
                               (when (and first-p (not before))
                                 (wait)))))
                         (lambda ()
                           (unwind-protect (funcall work hold)
                             (release hold)))))))

(defmacro with-held-call ((hold name &key before (when '(constantly t))) &body body)
  "Evaluate BODY while the first call of the function NAME, from any thread, whose arguments
satisfy WHEN waits for RELEASE after it has done its work, or BEFORE it. It ends with BODY at the
latest."
  `(call-with-held-call ,name ,before (lambda (,hold) ,@body) ,when))

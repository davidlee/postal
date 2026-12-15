(in-package #:postal-broker/tests)

(defun call-with-temporary-directory (work)
  "`rm` deletes it, because a test may leave names that Lisp pathnames cannot hold. It
does not follow links."
  (let ((path (sb-posix:mkdtemp "/tmp/postal-XXXXXX")))
    (unwind-protect (funcall work path)
      (uiop:run-program (list "rm" "-rf" "--" path)))))

(defmacro with-temporary-directory ((path) &body body)
  "Evaluate BODY with PATH bound to the native name, without a last slash, of a new
empty directory, deleted afterwards."
  `(call-with-temporary-directory (lambda (,path) ,@body)))

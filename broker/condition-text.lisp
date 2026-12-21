;;;; The text of a condition, for a log line or a reason.

(defpackage #:postal-broker/condition-text
  (:use #:cl)
  (:export #:condition-text))

(in-package #:postal-broker/condition-text)

(defun condition-text (condition)
  "The text of CONDITION, or its type when it cannot be printed. This never fails, so a handler's
clause can use it: an error there would leave the handler."
  ;; A database error's detail, context and query can hold mail, so only its code and message
  ;; are printed. cl-postgres's own words are kept, so a grep of old logs still finds them.
  (handler-case
      (if (typep condition 'cl-postgres:database-error)
          (format nil "Database error~@[ ~A~]: ~A"
                  (cl-postgres:database-error-code condition)
                  (cl-postgres:database-error-message condition))
          (princ-to-string condition))
    (serious-condition ()
      (format nil "~A, which cannot be printed" (type-of condition)))))

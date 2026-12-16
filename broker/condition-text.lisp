;;;; The text of a condition, for a log line or a reason.

(defpackage #:postal-broker/condition-text
  (:use #:cl)
  (:export #:condition-text))

(in-package #:postal-broker/condition-text)

(defun condition-text (condition)
  "The text of CONDITION, or its type when it cannot be printed. This never fails, so a handler's
clause can use it: an error there would leave the handler."
  (handler-case (princ-to-string condition)
    (serious-condition ()
      (format nil "~A, which cannot be printed" (type-of condition)))))

(defpackage #:postal-broker/tests
  (:use #:cl #:fiveam)
  (:export #:run-suite))
(in-package #:postal-broker/tests)

(def-suite :broker)

(defun run-suite ()
  "Run every broker test; signal an error when a check fails, so scripts exit
non-zero."
  (unless (run! :broker)
    (error "Broker tests failed.")))

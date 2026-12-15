(defpackage #:postal-broker/tests
  (:use #:cl #:fiveam)
  (:import-from #:postal-broker/core/tests #:run-suite-or-fail)
  (:export #:run-suite))
(in-package #:postal-broker/tests)

(def-suite :broker)

(defun run-suite ()
  "Run every broker test; signal an error when a check fails, so scripts exit
non-zero."
  (run-suite-or-fail :broker))

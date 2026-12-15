(defpackage #:postal-broker/tests
  (:use #:cl #:fiveam)
  (:import-from #:postal-broker/core/tests #:run-suite-or-fail)
  (:import-from #:postal-broker/core/launch-id
                #:parse-launch-id #:launch-id #:launch-id-text)
  (:import-from #:postal-broker/core/decide
                #:stored-launch-boot #:stored-launch-pid-namespace
                #:stored-launch-start-ticks #:stored-launch-run
                #:stored-launch-conversation #:stored-launch-retired-p)
  (:import-from #:postal-broker/store
                #:connect #:open-store #:database-in-use #:close-store
                #:migrate #:newer-database #:with-store-transaction
                #:read-launch #:store-fact)
  (:export #:run-suite))
(in-package #:postal-broker/tests)

(def-suite :broker)

(defun run-suite ()
  "Run every broker test; signal an error when a check fails, so scripts exit
non-zero."
  (run-suite-or-fail :broker))

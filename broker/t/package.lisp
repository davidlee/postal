(defpackage #:postal-broker/tests
  (:use #:cl #:fiveam)
  (:import-from #:postal-broker/core/tests #:run-suite-or-fail)
  (:import-from #:postal-broker/core/launch-id
                #:parse-launch-id #:launch-id-text
                #:launch-directory #:socket-path)
  (:import-from #:postal-broker/core/fields #:uuid-p)
  (:import-from #:postal-broker/core/process
                #:make-process-identity #:conclude #:stat-start-ticks)
  (:import-from #:postal-broker/core/registration
                #:parse-registration #:registration-run)
  (:import-from #:postal-broker/core/protocol #:hello-result #:answer-line)
  (:import-from #:postal-broker/socket-server
                #:make-socket-server #:open-launch-socket #:close-launch-socket
                #:socket-open-p #:open-launches #:next-line #:answer)
  (:import-from #:postal-broker/runtime-files
                #:runtime-directory #:create-runtime-directories
                #:take-directory-lock #:directory-in-use
                #:bad-file-path #:bad-file-inode
                #:bad-file-modified #:bad-file-reason
                #:registered-launches #:read-registration #:delete-launch-files)
  (:import-from #:postal-broker/processes
                #:observe #:boot #:pid-namespace)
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

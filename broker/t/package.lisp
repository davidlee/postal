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
  (:import-from #:postal-broker/core/protocol
                #:make-hello #:make-report-conversation #:hello-result #:message-line
                #:read-request #:make-wake-request)
  (:import-from #:postal-broker/core/mail
                #:letter-sender #:letter-sender-confinement
                #:candidate-id #:candidate-at #:candidate-direction #:candidate-party
                #:agent-launch #:entry-object
                #:request-record-type #:request-record-content #:request-record-result)
  (:import-from #:postal-broker/core/attachments #:attachment-connection #:hint-carrier)
  (:import-from #:postal-broker/core/wakes #:make-wake)
  (:import-from #:postal-broker/condition-text #:condition-text)
  (:import-from #:postal-broker/socket-server
                #:make-socket-server #:open-launch-socket #:close-launch-socket
                #:socket-open-p #:open-launches #:listener-owners #:socket-place
                #:next-line #:answer #:post)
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
                #:stored-launch-conversation #:stored-launch-turn
                #:stored-launch-sends #:stored-launch-send-cap #:stored-launch-retired-p
                #:stored-launch-project #:stored-launch-cap-override
                #:make-check #:make-hello-received #:make-report-received #:make-connection-closed
                #:decide)
  (:import-from #:postal-broker/store
                #:connect #:open-store #:database-in-use #:close-store
                #:migrate #:newer-database #:with-store-transaction
                #:live-launches #:read-launch #:store-fact #:usable-p
                #:new-id #:read-request-record #:read-standing #:read-name-holder
                #:read-name-holders #:read-delivery-prefixes #:read-message-prefixes
                #:message-known-p #:read-original #:read-deliveries #:read-sender
                #:read-inbox #:read-turn-reads #:read-agent
                #:read-project-agents #:read-human-agents #:read-undelivered #:read-open-wakes
                #:read-wake-reads #:read-rally-view #:read-launch-rally)
  (:import-from #:postal-broker/core/rally
                #:rally-view-id #:rally-view-state #:rally-view-referee
                #:rally-view-reference #:rally-view-round-limit #:rally-view-passes
                #:rally-view-holder #:rally-view-parties #:rally-view-notice
                #:rally-view-notice-age #:rally-view-notice-seen-p
                #:rally-view-stop-allowed-since-notice-p #:rally-view-refusals
                #:rally-view-nudges #:rally-view-asked #:rally-view-answered
                #:rally-view-answered-age #:rally-view-ask-again-p #:rally-view-faults
                #:rally-party-launch #:rally-party-name #:rally-party-opener-p
                #:rally-party-label #:rally-party-act-age #:rally-party-turn-age
                #:rally-party-holder-attempt #:make-rally-party #:make-rally-view
                #:stop-attempt-id #:stop-attempt-hold #:stop-attempt-generation
                #:stop-attempt-age #:stop-attempt-outcome)
  (:import-from #:postal-broker/broker
                #:make-broker #:check-launches #:check-rallies #:change-launch #:fact-line
                #:request-stop #:stopping-p #:stop-broker)
  (:import-from #:postal-broker/main #:write-log #:run-broker #:notify-command)
  (:import-from #:postal-broker/notifier
                #:make-notifier #:notify #:stop-notifier
                #:+queue-limit+ #:+run-limit+ #:+poll-interval+ #:+join-limit+)
  (:import-from #:postal-broker/process-runner #:run-program-with-deadline)
  (:export #:run-suites #:run-tests))
(in-package #:postal-broker/tests)

(def-suite :broker :description "Tests inside this Lisp.")
(def-suite :mail :description "Tests of the mailbox inside this Lisp.")
(def-suite :program :description "Tests that start the broker as a program.")
(def-suite :wakes :description "Tests of wakes over a database and sockets, the outbox included.")
(def-suite :human :description "Tests of the human's mailbox, the CLI's sockets and the admin socket, over a database and sockets.")

(def-suite :rally :description "Tests of rallies over a database: their storage, reads and rules.")

(defun run-suites (&optional (suites '(:broker :mail :program :wakes :human :rally)))
  "Run the tests of SUITES. Signal an error when a check fails, so scripts exit non-zero."
  (mapc #'run-suite-or-fail suites))

(defun run-tests (&rest names)
  "Run the broker tests with NAMES, for `just test-only`."
  (dolist (name names)
    (let ((test (find-symbol (string-upcase name) '#:postal-broker/tests)))
      (unless (get-test test)
        (error "There is no test ~A." name))
      (run-suite-or-fail test))))

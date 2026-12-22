(defpackage #:postal-broker/core/tests
  (:use #:cl #:fiveam)
  (:import-from #:postal-broker/core/json
                #:read-object #:json-equal #:json-object)
  (:import-from #:postal-broker/core/fields
                #:field-problem #:unknown-field-problem #:uuid-p #:uuid #:clean-string-p
                #:uuid-prefix-p)
  (:import-from #:postal-broker/core/launch-id
                #:parse-launch-id #:socket-path #:launch-directory #:*socket-name*
                #:launch-id #:launch-id-text #:launch-id-name #:launch-id-pid
                #:launch-id-from)
  (:import-from #:postal-broker/core/process
                #:make-process-identity #:make-observation
                #:stat-start-ticks #:own-pid-namespace-p #:conclude)
  (:import-from #:postal-broker/core/registration
                #:parse-registration #:registration
                #:registration-run #:registration-boot
                #:registration-pid-namespace #:registration-start-ticks
                #:registration-project #:registration-worktree
                #:registration-harness #:registration-confinement
                #:registration-send-cap)
  (:import-from #:postal-broker/core/protocol
                #:request #:request-id
                #:hello #:hello-run #:hello-role #:hello-instance
                #:hello-started #:hello-wake
                #:report-conversation #:report-conversation-conversation
                #:report-turn #:report-turn-turn
                #:report-notice #:report-notice-deliveries
                #:wake-result #:wake-result-outcome #:wake-result-reason
                #:wake-request #:make-wake-request
                #:wake-request-id #:wake-request-conversation
                #:list-agents #:list-agents-all #:list-agents-retired
                #:self-identify #:self-identify-conversation #:self-identify-role
                #:self-identify-summary #:self-identify-refs
                #:send #:send-to #:send-text #:send-quiet #:send-follows
                #:inbox #:reply #:reply-delivery #:reply-text
                #:ack #:ack-deliveries #:status #:status-message
                #:queues #:make-queues #:queues-name #:queues-project #:queues-stranded
                #:thread #:make-thread #:thread-address #:thread-limit #:thread-full
                #:tail #:make-tail #:tail-history #:tail-full
                #:cap #:make-cap #:cap-launch #:cap-set
                #:rally-open #:make-rally-open #:rally-open-with #:rally-open-limit #:rally-open-referee
                #:rally-open-reference #:rally-open-mine #:rally-open-theirs
                #:rally-close #:make-rally-close #:rally-close-rally #:rally-close-text
                #:rally-stop #:make-rally-stop #:rally-stop-rally
                #:rally-show #:rally-show-rally
                #:stop-check #:make-stop-check #:stop-check-attempt
                #:report-interrupt #:make-report-interrupt #:report-interrupt-turn
                #:recorded-request #:recorded-request-content #:make-result
                #:protocol-error #:make-protocol-error #:protocol-error-id
                #:protocol-error-code #:protocol-error-message
                #:hello-result #:owner-hello-result #:report-result #:turn-result
                #:error-code #:make-event
                #:read-request #:closes-connection-p #:message-line
                #:make-wake-result)
  (:import-from #:postal-broker/core/attachments
                #:attachment-connection #:attachment-hello
                #:attach #:detach #:connected-p #:preferred-adapter
                #:carry-hint #:forget-hint #:hint-carrier)
  (:import-from #:postal-broker/core/wakes
                #:make-wake #:make-hint #:make-wake-reads
                #:see #:end-hint #:settle-retired #:take-result #:next-step)
  (:import-from #:postal-broker/core/mail
                #:make-caller #:make-request-record #:make-send-reads
                #:make-stored-delivery #:make-status-delivery #:make-reply-reads #:make-original
                #:make-ack-reads #:make-status-reads #:make-inbox-reads
                #:make-letter #:make-notice #:make-rally-notice #:make-list-agents-reads #:make-agent #:agent-launch
                #:make-self-identify-reads #:make-undelivered #:make-candidate
                #:make-open-request-reads #:make-close-request-reads #:make-stop-request-reads
                #:answer-mail #:strand #:wakes-p #:+human-caller+)
  (:import-from #:postal-broker/core/rally
                #:make-stop-attempt #:stop-attempt-id #:stop-attempt-hold #:stop-attempt-generation
                #:stop-attempt-age #:stop-attempt-outcome
                #:make-rally-party #:rally-party-launch #:rally-party-name #:rally-party-opener-p
                #:rally-party-label #:rally-party-act-age #:rally-party-turn-age
                #:rally-party-holder-attempt
                #:make-rally-view #:rally-view-id #:rally-view-state #:rally-view-referee
                #:rally-view-reference #:rally-view-round-limit #:rally-view-passes
                #:rally-view-holder #:rally-view-parties #:rally-view-notice
                #:rally-view-notice-age #:rally-view-notice-seen-p
                #:rally-view-stop-allowed-since-notice-p #:rally-view-refusals
                #:rally-view-nudges #:rally-view-asked #:rally-view-answered
                #:rally-view-answered-age #:rally-view-ask-again-p #:rally-view-faults
                #:make-open-launch #:make-open-reads #:open-answer
                #:rally-view #:rally-reads #:make-rally-reads #:transition #:transition-bodies #:turn-pass-bodies
                #:rally-tick-bodies #:make-hook-reads #:stop-check-answer #:interrupt-answer
                #:end-bodies #:notice-text #:ask-bodies #:activity-bodies
                #:parse-answer #:referee-answer-turn #:referee-answer-over
                #:referee-answer-parties #:answered-bodies #:close-answer #:stop-answer)
  (:import-from #:postal-broker/core/decide
                #:make-stored-launch #:make-state
                #:stored-launch-turn #:stored-launch-sends #:stored-launch-send-cap
                #:make-turn-reads #:make-launch-caller
                #:make-check #:make-hello-received #:make-report-received
                #:make-mail-received #:make-human-mail-received #:make-wake-result-received
                #:make-connection-closed
                #:process-to-check #:names-another-process-p
                #:make-hook-received #:make-referee-answered #:make-rally-ticked
                #:decide #:decide-human #:decide-rally #:decide-cap #:make-cap-received)
  (:import-from #:postal-broker/core/views
                #:make-view-row #:make-queue-line #:make-queues-reads
                #:view-address #:view-address-kind
                #:thread-answer #:queues-answer)
  (:import-from #:postal-broker/core/events
                #:make-event-launch #:make-event-delivery #:make-event-context #:make-event-rally
                #:fact-events #:event-from-row #:tail-answer)
  (:import-from #:postal-broker/core/notification
                #:notification-text #:notification #:notify-arguments #:+preview-limit+)
  (:export #:run-suite-or-fail))

(in-package #:postal-broker/core/tests)

(def-suite :core)

(defun run-suite-or-fail (suite)
  "Run every test in SUITE; signal an error when a check fails, so scripts
exit non-zero."
  (unless (run! suite)
    (error "Tests failed in suite ~A." suite)))

(defparameter *run-uuid* "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e")
(defparameter *boot-uuid* "c1d7e0a4-3b52-4f0e-8a86-2f4f0b7d9e11")
(defparameter *other-boot-uuid* "00000000-0000-4000-8000-000000000001")

(defun utf8-octets (string)
  (sb-ext:string-to-octets string :external-format :utf-8))

(defun concatenated-octets (&rest parts)
  "The octets of PARTS: strings, as UTF-8, and lists of octets."
  (apply #'concatenate '(vector (unsigned-byte 8))
         (mapcar (lambda (part) (if (stringp part) (utf8-octets part) part))
                 parts)))

(defun chars (&rest codes)
  "A string of the characters with the given character codes."
  (coerce (mapcar #'code-char codes) 'string))

(defun json-string (string)
  "STRING as JSON text, in quotes."
  (com.inuoe.jzon:stringify string))

(defun stat-line (&key (name "postal") (state "S") (start-ticks 48211734))
  "A realistic /proc/PID/stat line of 52 fields. Every numeric field has a
different value, so reading a neighbouring field fails a test."
  (let ((fields
          (append (list "1707857" (format nil "(~A)" name) state)
                  (loop for field from 4 to 52
                        collect (princ-to-string
                                 (if (= field 22)
                                     start-ticks
                                     (+ 1000 field)))))))
    (format nil "~{~A~^ ~}" fields)))

(defun json-object-text (fields &key omit set)
  "JSON text of an object. FIELDS is an alist from a name to the JSON text of its value.
OMIT lists names to leave out; SET is an alist that replaces or adds fields."
  (let ((kept (remove-if (lambda (name)
                           (or (member name omit :test #'string=)
                               (assoc name set :test #'string=)))
                         fields :key #'car)))
    (format nil "{~{~A~^,~}}"
            (loop for (name . value) in (append set kept)
                  collect (format nil "~A:~A" (json-string name) value)))))

(defun refuses-p (function arguments &rest changes)
  "True when FUNCTION signals an error for ARGUMENTS with CHANGES put before them."
  (handler-case (progn (apply function (append changes arguments)) nil)
    (error () t)))

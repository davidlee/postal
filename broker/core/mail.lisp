;;;; The mailbox rules: a request and the data it reads, to a refusal or to facts and a value.

(defpackage #:postal-broker/core/mail
  (:use #:cl)
  (:local-nicknames (#:jzon #:com.inuoe.jzon))
  (:import-from #:postal-broker/core/json #:json-equal)
  (:import-from #:postal-broker/core/fields #:uuid)
  (:import-from #:postal-broker/core/wakes #:wake-status #:see)
  (:import-from #:postal-broker/core/launch-id
                #:launch-id-from #:launch-id-name #:launch-id-text)
  (:import-from #:postal-broker/core/protocol
                #:request-id
                #:recorded-request #:recorded-request-content
                #:send #:send-to #:send-text #:send-quiet #:send-follows
                #:reply #:reply-text
                #:ack #:ack-deliveries
                #:status
                #:self-identify #:self-identify-conversation #:self-identify-role
                #:self-identify-summary #:self-identify-refs
                #:inbox #:list-agents #:list-agents-all
                #:make-result #:message-line)
  (:export #:make-caller #:make-request-record #:make-send-reads #:make-stored-delivery
           #:make-reply-reads #:make-original #:make-ack-reads #:make-status-reads
           #:make-inbox-reads #:make-letter #:make-notice #:make-list-agents-reads
           #:make-agent #:make-self-identify-reads #:make-undelivered
           #:answer-mail #:strand #:*old-run-message* #:+inbox-limit+))

(in-package #:postal-broker/core/mail)

;;; The caller and the read sets

(defstruct (caller
            (:constructor make-caller (launch run conversation turn sends send-cap))
            (:predicate nil)
            (:copier nil))
  "LAUNCH is the ID text of the launch whose input is decided."
  (launch (error "LAUNCH is required.") :type string :read-only t)
  (run (error "RUN is required.") :type uuid :read-only t)
  (conversation (error "CONVERSATION is required.")
                :type (or null string) :read-only t)
  (turn (error "TURN is required.") :type (or null string) :read-only t)
  (sends (error "SENDS is required.") :type (integer 0) :read-only t)
  (send-cap (error "SEND-CAP is required.")
            :type (or null (integer 1 1000)) :read-only t))

(defstruct (request-record
            (:constructor make-request-record (type content result))
            (:predicate nil)
            (:copier nil))
  "A row of requests: TYPE is the request type, CONTENT and RESULT parsed JSON objects."
  (type (error "TYPE is required.") :type string :read-only t)
  (content (error "CONTENT is required.") :type hash-table :read-only t)
  (result (error "RESULT is required.") :type hash-table :read-only t))

(defstruct (recorded-reads (:constructor nil) (:predicate nil) (:copier nil))
  "RECORD is the stored request of this caller and request ID, or NIL."
  (record (error "RECORD is required.") :type (or null request-record) :read-only t))

(defstruct (send-reads (:include recorded-reads) (:predicate nil) (:copier nil))
  "RECIPIENT is the standing of TO, NIL when no such ID is stored. NAME-HOLDER is
the text of a live launch that holds TO's name. MESSAGE and DELIVERY are new IDs."
  (recipient (error "RECIPIENT is required.")
             :type (or null (member :live :retired)) :read-only t)
  (name-holder (error "NAME-HOLDER is required.") :type (or null string) :read-only t)
  (follows-known-p (error "FOLLOWS-KNOWN-P is required.") :type boolean :read-only t)
  (message (error "MESSAGE is required.") :type uuid :read-only t)
  (delivery (error "DELIVERY is required.") :type uuid :read-only t))

(defstruct (stored-delivery
            (:constructor make-stored-delivery (id recipient state wake))
            (:predicate nil)
            (:copier nil))
  "A delivery row: RECIPIENT is the launch's text and STATE its derived state. WAKE is the
status of its row in wakes, NIL without one."
  (id (error "ID is required.") :type uuid :read-only t)
  (recipient (error "RECIPIENT is required.") :type string :read-only t)
  (state (error "STATE is required.")
         :type (member :pending :acknowledged :stranded) :read-only t)
  (wake (error "WAKE is required.") :type (or null wake-status) :read-only t))

(defstruct (original
            (:include stored-delivery)
            (:predicate nil)
            (:copier nil))
  "A stored delivery, with its message. A notice has no sender. REPLY-P: it is a reply. REPLIED-P:
some delivery is a reply to it."
  (message (error "MESSAGE is required.") :type uuid :read-only t)
  (kind (error "KIND is required.") :type string :read-only t)
  (sender (error "SENDER is required.") :type (or null string) :read-only t)
  (sender-standing (error "SENDER-STANDING is required.")
                   :type (or null (member :live :retired)) :read-only t)
  (reply-p (error "REPLY-P is required.") :type boolean :read-only t)
  (replied-p (error "REPLIED-P is required.") :type boolean :read-only t))

(defstruct (reply-reads (:include recorded-reads) (:predicate nil) (:copier nil))
  "ORIGINAL is the delivery replied to, NIL when not stored. MESSAGE and DELIVERY are new IDs.
OPEN-WAKES are the caller's open wakes."
  (original (error "ORIGINAL is required.") :type (or null original) :read-only t)
  (open-wakes (error "OPEN-WAKES is required.") :type list :read-only t)
  (message (error "MESSAGE is required.") :type uuid :read-only t)
  (delivery (error "DELIVERY is required.") :type uuid :read-only t))

(defstruct (ack-reads (:include recorded-reads) (:predicate nil) (:copier nil))
  "DELIVERIES are the stored deliveries for those IDs of the request that are stored.
OPEN-WAKES are the caller's open wakes."
  (deliveries (error "DELIVERIES is required.") :type list :read-only t)
  (open-wakes (error "OPEN-WAKES is required.") :type list :read-only t))

(defstruct (status-reads (:predicate nil) (:copier nil))
  "SENDER is the message's sender text, NIL for a notice or unknown message."
  (sender (error "SENDER is required.") :type (or null string) :read-only t)
  (deliveries (error "DELIVERIES is required.") :type list :read-only t))

(defstruct (inbox-reads
            (:constructor make-inbox-reads (pending open-wakes))
            (:predicate nil)
            (:copier nil))
  "PENDING is the ordered letters and notices, oldest first, up to 51. OPEN-WAKES are the
caller's open wakes."
  (pending (error "PENDING is required.") :type list :read-only t)
  (open-wakes (error "OPEN-WAKES is required.") :type list :read-only t))

(defstruct (letter (:predicate nil) (:copier nil))
  "A message in an inbox."
  (delivery (error "DELIVERY is required.") :type uuid :read-only t)
  (message (error "MESSAGE is required.") :type uuid :read-only t)
  (sent-at (error "SENT-AT is required.") :type string :read-only t)
  (sender (error "SENDER is required.") :type string :read-only t)
  (sender-confinement (error "SENDER-CONFINEMENT is required.") :type string :read-only t)
  (follows (error "FOLLOWS is required.") :type (or null uuid) :read-only t)
  (text (error "TEXT is required.") :type string :read-only t))

(defstruct (notice (:predicate nil) (:copier nil))
  "A stranded notice in an inbox."
  (delivery (error "DELIVERY is required.") :type uuid :read-only t)
  (message (error "MESSAGE is required.") :type uuid :read-only t)
  (sent-at (error "SENT-AT is required.") :type string :read-only t)
  (about (error "ABOUT is required.") :type uuid :read-only t)
  (recipient (error "RECIPIENT is required.") :type string :read-only t))

(defstruct (list-agents-reads
            (:constructor make-list-agents-reads (agents))
            (:predicate nil)
            (:copier nil))
  (agents (error "AGENTS is required.") :type list :read-only t))

(defstruct (agent (:predicate nil) (:copier nil))
  "A launch as LIST-AGENTS shows it. CLAIM-AGE is in seconds."
  (launch (error "LAUNCH is required.") :type string :read-only t)
  (harness (error "HARNESS is required.") :type string :read-only t)
  (worktree (error "WORKTREE is required.") :type string :read-only t)
  (confinement (error "CONFINEMENT is required.") :type string :read-only t)
  (connected-p (error "CONNECTED-P is required.") :type boolean :read-only t)
  (role (error "ROLE is required.") :type (or null string) :read-only t)
  (refs (error "REFS is required.") :type list :read-only t)
  (summary (error "SUMMARY is required.") :type (or null string) :read-only t)
  (claim-age (error "CLAIM-AGE is required.") :type (or null (integer 0)) :read-only t))

(defstruct (self-identify-reads (:include recorded-reads) (:predicate nil) (:copier nil))
  "RUN is the one that the connection's hello named. AGENT is the caller before this claim."
  (run (error "RUN is required.") :type uuid :read-only t)
  (agent (error "AGENT is required.") :type agent :read-only t))

(defstruct (undelivered (:predicate nil) (:copier nil))
  "A pending delivery of a launch that retires, with new IDs for its notice. REPLY-P: it is a
reply."
  (delivery (error "DELIVERY is required.") :type uuid :read-only t)
  (message (error "MESSAGE is required.") :type uuid :read-only t)
  (kind (error "KIND is required.") :type string :read-only t)
  (sender (error "SENDER is required.") :type (or null string) :read-only t)
  (sender-standing (error "SENDER-STANDING is required.")
                   :type (or null (member :live :retired)) :read-only t)
  (reply-p (error "REPLY-P is required.") :type boolean :read-only t)
  (notice (error "NOTICE is required.") :type uuid :read-only t)
  (notice-delivery (error "NOTICE-DELIVERY is required.") :type uuid :read-only t))

;;; Outcomes and shared helpers

(defparameter *conflict-message* "this ID was used for another request")
(defparameter *human-message* "the human mailbox arrives with the CLI")
(defparameter *follows-message* "follows is not a message that this launch sent or received")
(defparameter *not-yours-message*
  "a delivery or message that this request names is not of this launch")
(defparameter *not-replyable-message* "a stranded notice cannot be replied to; use ack")
(defparameter *sender-retired-message*
  "the sender of this message has retired, so there is no one to reply to; use ack")
(defparameter *old-run-message* "a later run has started in this launch")

(defconstant +inbox-limit+ 50
  "The most deliveries that an inbox shows.")
(defconstant +inbox-line-limit+ (* 960 1024)
  "The bytes of the longest answer line that an inbox may make, without its line ending.")
(defconstant +default-send-cap+ 3
  "The send cap of a turn when the launch has no send_cap of its own.")

(defun json-object (&rest keys-and-values)
  "The JSON object with KEYS-AND-VALUES as alternating keys and values."
  (let ((object (make-hash-table :test #'equal)))
    (loop for (key value) on keys-and-values by #'cddr
          do (setf (gethash key object) value))
    object))

(defun json-array (items)
  "ITEMS as a JSON array, never NIL."
  (make-array (length items) :initial-contents items))

(defun json-null (value)
  "VALUE, or JSON null when VALUE is NIL."
  (or value 'null))

(defun launch-name (text)
  "The name part of the launch ID text TEXT."
  (launch-id-name (launch-id-from text)))

(defun live-p (standing)
  "True when STANDING is :LIVE."
  (eq standing :live))

(defun refusal (code message)
  (list :refused code message))

(defun acceptance (bodies value)
  (list :accepted bodies value))

(defun cap-refusal (caller)
  "The refusal of a request that counts when the turn of CALLER has reached its cap, or NIL.
Without a known turn there is no cap, because nothing would ever start a new count."
  (let ((cap (or (caller-send-cap caller) +default-send-cap+)))
    (and (caller-turn caller)
         (>= (caller-sends caller) cap)
         (refusal :cap-reached
                  (format nil "this turn has sent its ~D message~:P. The first reply to each ~
                               delivery and every ack are still free. The count starts again ~
                               with the next turn"
                          cap)))))

(defun send-counted (caller)
  "The body that counts one more send of CALLER, also while its turn is unknown."
  (list :send-counted :sends (1+ (caller-sends caller))))

(defun request-type-name (request)
  (string-downcase (symbol-name (type-of request))))

(defun state-name (state)
  (string-downcase (symbol-name state)))

(defun name-reused-message (launch-id)
  (format nil "a live launch now holds the name ~A, and the message is not sent to it"
          (launch-name (launch-id-text launch-id))))

(defun message-sent-body (message text quiet follows delivery recipient reply-to wake)
  (list :message-sent :message message :kind "message" :text text :quiet quiet
        :follows follows :delivery delivery :recipient recipient :reply-to reply-to :wake wake))

(defun wake-word (status)
  "The \"wake\" of a value: the name of STATUS, a wake-status, or quiet for NIL."
  (if status (state-name status) "quiet"))

(defun wake-fact-word (wake)
  "The \"wake\" of a value for the :WAKE of a fact: a delivery that wakes waits."
  (wake-word (and wake :waiting)))

(defun reply-wakes-p (original)
  "True when a reply to ORIGINAL wakes: only the first reply to a delivery that is no reply."
  (not (or (original-reply-p original) (original-replied-p original))))

(defun agent-object (agent)
  "The JSON object of AGENT."
  (json-object "launch" (agent-launch agent)
               "name" (launch-name (agent-launch agent))
               "harness" (agent-harness agent)
               "worktree" (agent-worktree agent)
               "confinement" (agent-confinement agent)
               "connected" (agent-connected-p agent)
               "role" (json-null (agent-role agent))
               "refs" (json-array (agent-refs agent))
               "summary" (json-null (agent-summary agent))
               "claim_age_s" (json-null (agent-claim-age agent))))

(defun claimed-value (claim old)
  "CLAIM when it is not :UNCHANGED, else OLD."
  (if (eq claim :unchanged) old claim))

(defun claimed-agent (request agent)
  "AGENT after the claim of REQUEST."
  (make-agent :launch (agent-launch agent)
              :harness (agent-harness agent)
              :worktree (agent-worktree agent)
              :confinement (agent-confinement agent)
              :connected-p (agent-connected-p agent)
              :role (claimed-value (self-identify-role request) (agent-role agent))
              :refs (claimed-value (self-identify-refs request) (agent-refs agent))
              :summary (claimed-value (self-identify-summary request) (agent-summary agent))
              :claim-age 0))

;;; The rules of each request

(defun send-answer (caller request reads)
  (let ((to (send-to request))
        (recipient (send-reads-recipient reads))
        (name-holder (send-reads-name-holder reads)))
    (cond ((eq to :human)
           (refusal :human-unavailable *human-message*))
          ((not (live-p recipient))
           (cond (name-holder
                  (refusal :name-reused (name-reused-message to)))
                 (recipient
                  (refusal :recipient-retired
                           (format nil "the launch ~A has retired" (launch-id-text to))))
                 (t
                  (refusal :no-such-launch
                           (format nil "no launch was ever registered with the ID ~A"
                                   (launch-id-text to))))))
          ((and (send-follows request)
                (not (send-reads-follows-known-p reads)))
           (refusal :follows-unknown *follows-message*))
          ((cap-refusal caller))
          (t
           (let ((message (send-reads-message reads))
                 (delivery (send-reads-delivery reads))
                 (wake (not (send-quiet request))))
             (acceptance (list (message-sent-body message (send-text request)
                                                  (send-quiet request) (send-follows request)
                                                  delivery (launch-id-text to) nil wake)
                               (send-counted caller))
                         (json-object "message" message "delivery" delivery
                                      "wake" (wake-fact-word wake))))))))

(defun acknowledgements (deliveries)
  "The bodies that acknowledge those of DELIVERIES that are still pending."
  (loop for delivery in deliveries
        when (eq (stored-delivery-state delivery) :pending)
          collect (list :delivery-acknowledged :delivery (stored-delivery-id delivery))))

(defun reply-answer (caller request reads)
  (let* ((original (reply-reads-original reads))
         (counted-p (and original (original-replied-p original))))
    (cond ((or (null original)
               (string/= (original-recipient original) (caller-launch caller)))
           (refusal :not-yours *not-yours-message*))
          ((string= (original-kind original) "stranded-notice")
           (refusal :not-replyable *not-replyable-message*))
          ((not (live-p (original-sender-standing original)))
           (refusal :sender-retired *sender-retired-message*))
          ((and counted-p (cap-refusal caller)))
          (t
           (let ((message (reply-reads-message reads))
                 (wake (reply-wakes-p original)))
             (acceptance
              (append (list (message-sent-body message (reply-text request) nil
                                               (original-message original)
                                               (reply-reads-delivery reads)
                                               (original-sender original)
                                               (original-id original) wake))
                      (acknowledgements (list original))
                      (see (reply-reads-open-wakes reads) (list (original-id original)))
                      (and counted-p (list (send-counted caller))))
              (json-object "message" message "wake" (wake-fact-word wake))))))))

(defun ack-answer (caller request reads)
  (let* ((ids (remove-duplicates (ack-deliveries request)
                                 :test #'string= :from-end t))
         (deliveries (ack-reads-deliveries reads))
         (found (mapcar (lambda (id)
                          (find id deliveries :key #'stored-delivery-id :test #'string=))
                        ids)))
    (if (some (lambda (delivery)
                (or (null delivery)
                    (string/= (stored-delivery-recipient delivery)
                              (caller-launch caller))))
              found)
        (refusal :not-yours *not-yours-message*)
        (acceptance (append (acknowledgements found)
                            (see (ack-reads-open-wakes reads) (mapcar #'stored-delivery-id found)))
                    (json-object "acknowledged" (json-array ids))))))

(defun status-answer (caller reads)
  (let ((sender (status-reads-sender reads)))
    (if (or (null sender)
            (string/= sender (caller-launch caller)))
        (refusal :not-yours *not-yours-message*)
        (let ((entries
                (mapcar (lambda (delivery)
                          (json-object "recipient" (stored-delivery-recipient delivery)
                                       "state" (state-name (stored-delivery-state delivery))
                                       "wake" (wake-word (stored-delivery-wake delivery))))
                        (status-reads-deliveries reads))))
          (acceptance '() (json-object "deliveries" (json-array entries)))))))

(defun self-identify-answer (caller request reads)
  (let ((run (self-identify-reads-run reads))
        (current (caller-conversation caller))
        (claimed (self-identify-conversation request)))
    (cond ((string/= run (caller-run caller))
           (refusal :old-run *old-run-message*))
          ((not (and current
                     (or (eq claimed :current) (string= claimed current))))
           (acceptance '()
                       (json-object "applied" nil
                                    "agent" (agent-object (self-identify-reads-agent reads)))))
          (t
           (let ((agent (claimed-agent request (self-identify-reads-agent reads)))
                 (role (self-identify-role request))
                 (refs (self-identify-refs request))
                 (summary (self-identify-summary request)))
             (acceptance
              (list (append (list :claim-set)
                            (unless (eq role :unchanged) (list :role role))
                            (unless (eq refs :unchanged) (list :refs refs))
                            (unless (eq summary :unchanged) (list :summary summary))
                            (list :conversation current)))
              (json-object "applied" t "agent" (agent-object agent))))))))

(defun entry-object (entry)
  "The JSON object of a letter or notice ENTRY."
  (etypecase entry
    (letter
     (json-object "delivery" (letter-delivery entry)
                  "message" (letter-message entry)
                  "kind" "message"
                  "from" (letter-sender entry)
                  "from_name" (launch-name (letter-sender entry))
                  "from_confinement" (letter-sender-confinement entry)
                  "sent_at" (letter-sent-at entry)
                  "follows" (json-null (letter-follows entry))
                  "text" (letter-text entry)))
    (notice
     (json-object "delivery" (notice-delivery entry)
                  "message" (notice-message entry)
                  "kind" "stranded-notice"
                  "about" (notice-about entry)
                  "recipient" (notice-recipient entry)
                  "sent_at" (notice-sent-at entry)))))

(defun inbox-value (objects more)
  (json-object "deliveries" (json-array objects) "more" more))

(defun encoded-size (object)
  "The bytes that the JSON value OBJECT takes inside an answer line."
  (length (sb-ext:string-to-octets (jzon:stringify object) :external-format :utf-8)))

(defun objects-that-fit (entries empty-size)
  "The objects of the first ENTRIES, as many as an inbox may show. EMPTY-SIZE is the bytes of the
answer line without any. Each entry is encoded once, and none after the first that does not fit."
  (loop for entry in entries
        for comma = 0 then 1
        for count from 1 to +inbox-limit+
        for object = (entry-object entry)
        sum (+ comma (encoded-size object)) into size
        while (<= (+ empty-size size) +inbox-line-limit+)
        collect object))

(defun inbox-answer (request reads)
  (let* ((pending (inbox-reads-pending reads))
         (empty-line (message-line (make-result (request-id request) (inbox-value '() nil))))
         (shown (objects-that-fit pending (length empty-line))))
    (acceptance (see (inbox-reads-open-wakes reads)
                     (mapcar (lambda (object) (gethash "delivery" object)) shown))
                (inbox-value shown (< (length shown) (length pending))))))

(defun list-agents-answer (request reads)
  (let* ((agents (list-agents-reads-agents reads))
         (shown (if (list-agents-all request)
                    agents
                    (remove-if-not #'agent-connected-p agents))))
    (acceptance '() (json-object "agents" (json-array (mapcar #'agent-object shown))))))

;;; Answering a request

(defun record-matches-p (request record)
  (and (string= (request-record-type record) (request-type-name request))
       (json-equal (request-record-content record)
                   (recorded-request-content request))))

(defun request-outcome (caller request reads)
  (etypecase request
    (send (send-answer caller request reads))
    (reply (reply-answer caller request reads))
    (ack (ack-answer caller request reads))
    (status (status-answer caller reads))
    (self-identify (self-identify-answer caller request reads))
    (inbox (inbox-answer request reads))
    (list-agents (list-agents-answer request reads))))

(defun answer-mail (caller request reads)
  "The outcome of REQUEST: (:REFUSED CODE MESSAGE), or (:ACCEPTED BODIES VALUE).
A record of a recorded request is answered before every rule: its result when the
type and content match, or request-conflict."
  (let ((record (and (typep request 'recorded-request)
                     (recorded-reads-record reads))))
    (cond ((and record (not (record-matches-p request record)))
           (refusal :request-conflict *conflict-message*))
          (record
           (acceptance '() (request-record-result record)))
          (t
           (let* ((outcome (request-outcome caller request reads))
                  (bodies (second outcome))
                  (value (third outcome)))
             (if (and (eq (first outcome) :accepted)
                      (typep request 'recorded-request))
                 (acceptance
                  (append bodies
                          (list (list :request-recorded
                                      :request (request-id request)
                                      :type (request-type-name request)
                                      :content (jzon:stringify
                                                (recorded-request-content request))
                                      :result (jzon:stringify value))))
                  value)
                 outcome))))))

;;; Stranding

(defun notice-due-p (launch item)
  "True when stranding ITEM sends a notice to its sender."
  (and (string= (undelivered-kind item) "message")
       (live-p (undelivered-sender-standing item))
       (not (equal (undelivered-sender item) launch))))

(defun strand (launch undelivered)
  "The bodies that strand each item of UNDELIVERED, for the launch with text LAUNCH."
  (loop for item in undelivered
        collect (list :delivery-stranded :delivery (undelivered-delivery item))
        when (notice-due-p launch item)
          collect (list :notice-sent
                        :message (undelivered-notice item)
                        :notice-of (undelivered-message item)
                        :delivery (undelivered-notice-delivery item)
                        :recipient (undelivered-sender item)
                        :wake (not (undelivered-reply-p item)))))

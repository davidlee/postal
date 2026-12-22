;;;; The mailbox rules: a request and the data it reads, to a refusal or to facts and a value.

(defpackage #:postal-broker/core/mail
  (:use #:cl)
  (:local-nicknames (#:jzon #:com.inuoe.jzon))
  (:import-from #:postal-broker/core/json #:json-equal #:json-object)
  (:import-from #:postal-broker/core/rally
                #:refusal #:acceptance #:rally-view #:rally-reads #:make-rally-reads #:open-reads
                #:ask-bodies #:open-answer #:close-answer #:stop-answer #:rally-other-launch
                #:rally-mail-share #:close-share #:mail-share-rally #:mail-share-bodies
                #:mail-share-effects #:mail-share-value #:mail-share-free-p)
  (:import-from #:postal-broker/core/fields #:uuid)
  (:import-from #:postal-broker/core/wakes #:wake-status #:see)
  (:import-from #:postal-broker/core/launch-id
                #:launch-id-from #:launch-id-name #:launch-id-text)
  (:import-from #:postal-broker/core/protocol
                #:request-id
                #:recorded-request #:recorded-request-content
                #:send #:make-send #:send-to #:send-text #:send-quiet #:send-follows
                #:reply #:make-reply #:reply-delivery #:reply-text
                #:ack #:make-ack #:ack-deliveries
                #:status #:make-status #:status-message
                #:rally-open #:rally-close #:rally-close-text #:rally-stop #:make-rally-stop #:rally-stop-rally
                #:self-identify #:self-identify-conversation #:self-identify-role
                #:self-identify-summary #:self-identify-refs
                #:inbox #:list-agents #:list-agents-all #:list-agents-retired
                #:make-result #:message-line)
  (:export #:make-caller #:make-request-record #:make-send-reads #:make-stored-delivery
           #:make-status-delivery
           #:make-reply-reads #:make-original #:make-ack-reads #:make-status-reads
           #:make-inbox-reads #:make-letter #:make-notice #:make-rally-notice #:make-list-agents-reads
           #:make-agent #:agent-launch #:make-self-identify-reads #:make-undelivered #:make-candidate
           #:make-open-request-reads #:make-close-request-reads #:make-stop-request-reads
           #:answer-mail #:strand #:+human-caller+ #:caller-address #:wakes-p #:*old-run-message*
           #:+inbox-limit+ #:+inbox-line-limit+ #:+default-send-cap+ #:name-refusal
           #:name-holder #:no-such-launch-message #:resolve-candidate
           #:entry-object #:json-object #:json-array #:json-null #:wake-word #:wake-fact-word #:state-name
           #:encoded-size #:objects-that-fit))

(in-package #:postal-broker/core/mail)

;;; The caller and the read sets

(defstruct (caller
            (:constructor make-caller
                (address run conversation turn sends send-cap counted-p))
            (:predicate nil)
            (:copier nil))
  "ADDRESS is the ID text of the launch whose input is decided, or \"human\"."
  (address (error "ADDRESS is required.") :type string :read-only t)
  (run (error "RUN is required.") :type (or null uuid) :read-only t)
  (conversation (error "CONVERSATION is required.")
                :type (or null string) :read-only t)
  (turn (error "TURN is required.") :type (or null string) :read-only t)
  (sends (error "SENDS is required.") :type (integer 0) :read-only t)
  (send-cap (error "SEND-CAP is required.")
            :type (or null (integer 1 1000)) :read-only t)
  (counted-p (error "COUNTED-P is required.") :type boolean :read-only t))

(sb-ext:defglobal +human-caller+ nil
  "The one caller of the human: no run, conversation, turn, sends or cap, and not counted.
DEFGLOBAL evaluates its value at compile time too, before MAKE-CALLER exists, so it is set below.")
(setf +human-caller+ (make-caller "human" nil nil nil 0 nil nil))

(defstruct (candidate
            (:predicate nil)
            (:copier nil))
  "One match of a prefix the human typed, for the ambiguous-id message: ID is the full UUID,
AT its time, and PARTY the other address, which the mail came FROM or went TO (DIRECTION). A
candidate rally has neither."
  (id (error "ID is required.") :type string :read-only t)
  (at (error "AT is required.") :type string :read-only t)
  (direction nil :type (or null (member :from :to)) :read-only t)
  (party nil :type (or null string) :read-only t))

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

(defstruct (rallied-reads (:include recorded-reads) (:constructor nil) (:predicate nil) (:copier nil))
  "The reads of a message that may be rally mail. RALLY is the rally of the caller and the recipient,
a rally-view, NIL when they have none, and RALLY-READS what a pass of its turn reads."
  (rally nil :type (or null rally-view) :read-only t)
  (rally-reads (make-rally-reads) :type rally-reads :read-only t))

(defstruct (send-reads (:include rallied-reads) (:predicate nil) (:copier nil))
  "RECIPIENT is the standing of TO, NIL when no such ID is stored. NAME-HOLDER is
the text of a live launch that holds TO's name. HOLDERS are the live launches holding
a name TO. FOLLOWS-CANDIDATES are the matches of FOLLOWS. MESSAGE and DELIVERY are new IDs."
  (recipient (error "RECIPIENT is required.")
             :type (or null (member :live :retired)) :read-only t)
  (name-holder (error "NAME-HOLDER is required.") :type (or null string) :read-only t)
  (follows-known-p (error "FOLLOWS-KNOWN-P is required.") :type boolean :read-only t)
  (holders nil :type list :read-only t)
  (follows-candidates nil :type list :read-only t)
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

(defstruct (status-delivery
            (:include stored-delivery)
            (:constructor make-status-delivery)
            (:predicate nil)
            (:copier nil))
  "A delivery of a message, with the recipient's project and whether it has retired."
  (recipient-project (error "RECIPIENT-PROJECT is required.")
                     :type (or null string) :read-only t)
  (recipient-retired-p (error "RECIPIENT-RETIRED-P is required.")
                       :type boolean :read-only t))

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

(defstruct (reply-reads (:include rallied-reads) (:predicate nil) (:copier nil))
  "ORIGINAL is the delivery replied to, NIL when not stored. CANDIDATES are the deliveries
that begin with the prefix. MESSAGE and DELIVERY are new IDs. OPEN-WAKES are the
caller's open wakes."
  (original (error "ORIGINAL is required.") :type (or null original) :read-only t)
  (open-wakes (error "OPEN-WAKES is required.") :type list :read-only t)
  (candidates nil :type list :read-only t)
  (message (error "MESSAGE is required.") :type uuid :read-only t)
  (delivery (error "DELIVERY is required.") :type uuid :read-only t))

(defstruct (ack-reads (:include recorded-reads) (:predicate nil) (:copier nil))
  "DELIVERIES are the stored deliveries for those IDs of the request that are stored.
CANDIDATES are one list of matches for each requested prefix. OPEN-WAKES are the
caller's open wakes. RALLY is the caller's live rally, NIL when it has none."
  (deliveries (error "DELIVERIES is required.") :type list :read-only t)
  (open-wakes (error "OPEN-WAKES is required.") :type list :read-only t)
  (candidates nil :type list :read-only t)
  (rally nil :type (or null rally-view) :read-only t))

(defstruct (status-reads (:predicate nil) (:copier nil))
  "SENDER is the message's sender text, NIL for a notice or unknown message.
CANDIDATES are the caller's sent messages that begin with the prefix."
  (sender (error "SENDER is required.") :type (or null string) :read-only t)
  (deliveries (error "DELIVERIES is required.") :type list :read-only t)
  (candidates nil :type list :read-only t))

(defstruct (inbox-reads
            (:constructor make-inbox-reads (pending open-wakes))
            (:predicate nil)
            (:copier nil))
  "PENDING is the ordered letters and notices, oldest first, up to 51. OPEN-WAKES are the
caller's open wakes."
  (pending (error "PENDING is required.") :type list :read-only t)
  (open-wakes (error "OPEN-WAKES is required.") :type list :read-only t))

(defstruct (letter
            (:predicate nil)
            (:copier nil))
  "A message in an inbox."
  (delivery (error "DELIVERY is required.") :type uuid :read-only t)
  (message (error "MESSAGE is required.") :type uuid :read-only t)
  (sent-at (error "SENT-AT is required.") :type string :read-only t)
  (sender (error "SENDER is required.") :type string :read-only t)
  (sender-confinement (error "SENDER-CONFINEMENT is required.") :type string :read-only t)
  (sender-project (error "SENDER-PROJECT is required.")
                  :type (or null string) :read-only t)
  (sender-retired-p (error "SENDER-RETIRED-P is required.")
                    :type boolean :read-only t)
  (follows (error "FOLLOWS is required.") :type (or null uuid) :read-only t)
  (text (error "TEXT is required.") :type string :read-only t))

(defstruct (notice
            (:predicate nil)
            (:copier nil))
  "A stranded notice in an inbox."
  (delivery (error "DELIVERY is required.") :type uuid :read-only t)
  (message (error "MESSAGE is required.") :type uuid :read-only t)
  (sent-at (error "SENT-AT is required.") :type string :read-only t)
  (about (error "ABOUT is required.") :type uuid :read-only t)
  (recipient (error "RECIPIENT is required.") :type string :read-only t)
  (recipient-project (error "RECIPIENT-PROJECT is required.") :type string :read-only t))

(defstruct (rally-notice
            (:predicate nil)
            (:copier nil))
  "A turn notice or a rally notice in an inbox. TEXT is what the broker stored, and it has no
sender: it is from postal. KIND is \"turn-notice\" or \"rally-notice\"."
  (delivery (error "DELIVERY is required.") :type uuid :read-only t)
  (message (error "MESSAGE is required.") :type uuid :read-only t)
  (kind (error "KIND is required.") :type string :read-only t)
  (sent-at (error "SENT-AT is required.") :type string :read-only t)
  (rally (error "RALLY is required.") :type uuid :read-only t)
  (text (error "TEXT is required.") :type string :read-only t))

(defstruct (list-agents-reads
            (:constructor make-list-agents-reads (agents))
            (:predicate nil)
            (:copier nil))
  (agents (error "AGENTS is required.") :type list :read-only t))

(defstruct (agent
            (:predicate nil)
            (:copier nil))
  "A launch as LIST-AGENTS shows it. CLAIM-AGE is in seconds."
  (launch (error "LAUNCH is required.") :type string :read-only t)
  (harness (error "HARNESS is required.") :type string :read-only t)
  (worktree (error "WORKTREE is required.") :type string :read-only t)
  (confinement (error "CONFINEMENT is required.") :type string :read-only t)
  (connected-p (error "CONNECTED-P is required.") :type boolean :read-only t)
  (role (error "ROLE is required.") :type (or null string) :read-only t)
  (refs (error "REFS is required.") :type list :read-only t)
  (summary (error "SUMMARY is required.") :type (or null string) :read-only t)
  (claim-age (error "CLAIM-AGE is required.") :type (or null (integer 0)) :read-only t)
  (project (error "PROJECT is required.") :type string :read-only t)
  (retired-p (error "RETIRED-P is required.") :type boolean :read-only t))

(defstruct (self-identify-reads (:include recorded-reads) (:predicate nil) (:copier nil))
  "RUN is the one that the connection's hello named. AGENT is the caller before this claim."
  (run (error "RUN is required.") :type uuid :read-only t)
  (agent (error "AGENT is required.") :type agent :read-only t))

(defstruct (open-request-reads (:include recorded-reads) (:predicate nil) (:copier nil))
  "OPEN is what a rally-open reads, an open-reads."
  (open (error "OPEN is required.") :type open-reads :read-only t))

(defstruct (close-request-reads (:include recorded-reads) (:predicate nil) (:copier nil))
  "RALLY is the rally of the request, a rally-view, NIL when none is stored. RALLY-READS are the reads
of its end. SEND-READS are those of the text's send to the other party, NIL when it has no text."
  (rally nil :type (or null rally-view) :read-only t)
  (rally-reads (make-rally-reads) :type rally-reads :read-only t)
  (send-reads nil :type (or null send-reads) :read-only t))

(defstruct (stop-request-reads (:include recorded-reads) (:predicate nil) (:copier nil))
  "CANDIDATES are the rallies whose IDs begin with the prefix of the stop. RALLY is the one that it
names, a rally-view, NIL when none or several are."
  (candidates '() :type list :read-only t)
  (rally nil :type (or null rally-view) :read-only t)
  (rally-reads (make-rally-reads) :type rally-reads :read-only t))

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
(defparameter *follows-message* "follows is not a message that this launch sent or received")
(defparameter *not-yours-message*
  "a delivery or message that this request names is not of this launch")
(defparameter *not-replyable-message* "a stranded notice cannot be replied to; use ack")
(defparameter *postal-notice-message* "a notice from postal cannot be replied to; use ack")
(defparameter *sender-retired-message*
  "the sender of this message has retired, so there is no one to reply to; use ack")
(defparameter *old-run-message* "a later run has started in this launch")

(defconstant +inbox-limit+ 50
  "The most deliveries that an inbox shows.")
(defconstant +inbox-line-limit+ (* 960 1024)
  "The bytes of the longest answer line that an inbox may make, without its line ending.")
(defconstant +default-send-cap+ 3
  "The send cap of a turn when the launch has no send_cap of its own.")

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

(defun human-address-p (address)
  "True when ADDRESS is the human's."
  (string= address "human"))

(defun wakes-p (address)
  "False for the human, true for a launch."
  (and (stringp address) (not (human-address-p address))))

(defun send-recipient-text (to)
  "The address text of TO, a launch ID or :HUMAN."
  (if (eq to :human) "human" (launch-id-text to)))

(defun launch-name-p (recipient)
  "True when RECIPIENT is a launch name, not a launch ID or :HUMAN."
  (and (stringp recipient) (not (launch-id-from recipient))))

(defun counted-p (caller share)
  "True when a message of CALLER counts as a send: it is a counted caller's, and its rally SHARE, if
any, does not make it free: the message that passes the turn of a rally without a referee is not
counted and not refused (DEC-057)."
  (and (caller-counted-p caller)
       (not (and share (mail-share-free-p share)))))

(defun cap-refusal (caller &optional share)
  "The refusal of a request that counts when the turn of CALLER has reached its cap, or NIL.
A caller that is not counted has no cap, nor has a message that passes the turn (its rally SHARE is
free). Without a known turn there is no cap, because nothing would ever start a new count."
  (let ((cap (or (caller-send-cap caller) +default-send-cap+)))
    (and (counted-p caller share)
         (caller-turn caller)
         (>= (caller-sends caller) cap)
         (refusal :cap-reached
                  (format nil "this turn has sent its ~D message~:P. The first reply to each ~
                               delivery and every ack are still free. The count starts again ~
                               with the next turn"
                          cap)))))

(defun send-counted-bodies (caller &optional share)
  "The bodies that count one more send of CALLER, none when it is not counted, or free in SHARE."
  (and (counted-p caller share)
       (list (list :send-counted :sends (1+ (caller-sends caller))))))

(defun request-type-name (request)
  (string-downcase (symbol-name (type-of request))))

(defun state-name (state)
  (string-downcase (symbol-name state)))

(defun name-reused-message (launch-id)
  (format nil "a live launch now holds the name ~A, and the message is not sent to it"
          (launch-name (launch-id-text launch-id))))

(defun message-sent-body (message text quiet follows delivery recipient reply-to wake
                          &optional share)
  "The fact of a message. In a rally, SHARE, it carries the rally's ID."
  (append (list :message-sent :message message :kind "message" :text text :quiet quiet
                :follows follows :delivery delivery :recipient recipient :reply-to reply-to
                :wake wake)
          (and share (list :rally (mail-share-rally share)))))

(defun with-rally-value (value share)
  "The object VALUE of a message, with the \"rally\" of its SHARE when there is one."
  (when (and share (mail-share-value share))
    (setf (gethash "rally" value) (mail-share-value share)))
  value)

(defun wake-word (status)
  "The \"wake\" of a value: the name of STATUS, a wake-status, or quiet for NIL."
  (if status (state-name status) "quiet"))

(defun wake-fact-word (wake)
  "The \"wake\" of a value for the :WAKE of a fact: a delivery that wakes waits."
  (wake-word (and wake :waiting)))

(defun reply-wakes-p (original)
  "True when a reply to ORIGINAL wakes: only the first reply to a delivery that is no reply."
  (not (or (original-reply-p original) (original-replied-p original))))

(defun agent-object (agent &key human)
  "The JSON object of AGENT. HUMAN adds its project and retirement."
  (let ((object (json-object "launch" (agent-launch agent)
                             "name" (launch-name (agent-launch agent))
                             "harness" (agent-harness agent)
                             "worktree" (agent-worktree agent)
                             "confinement" (agent-confinement agent)
                             "connected" (agent-connected-p agent)
                             "role" (json-null (agent-role agent))
                             "refs" (json-array (agent-refs agent))
                             "summary" (json-null (agent-summary agent))
                             "claim_age_s" (json-null (agent-claim-age agent)))))
    (when human
      (setf (gethash "project" object) (agent-project agent)
            (gethash "retired" object) (agent-retired-p agent)))
    object))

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
              :claim-age 0
              :project (agent-project agent)
              :retired-p (agent-retired-p agent)))

;;; The rules of each request

(defun no-such-launch-message (launch)
  "The message of a refusal of LAUNCH, a launch ID text never registered."
  (format nil "no launch was ever registered with the ID ~A" launch))

(defun send-answer (caller request reads &optional closing)
  "The outcome of a send. CLOSING is the rally whose close sends it: its text is rally mail with no
pass, ask or turn notice."
  (let* ((to (send-to request))
         (recipient-text (send-recipient-text to))
         (recipient (send-reads-recipient reads))
         (name-holder (send-reads-name-holder reads))
         (share (if closing
                    (close-share closing (caller-address caller) recipient-text)
                    (rally-mail-share (send-reads-rally reads) (caller-address caller)
                                      recipient-text (send-reads-rally-reads reads)))))
    (cond ((not (live-p recipient))
           (cond (name-holder
                  (refusal :name-reused (name-reused-message to)))
                 (recipient
                  (refusal :recipient-retired
                           (format nil "the launch ~A has retired" (launch-id-text to))))
                 (t
                  (refusal :no-such-launch
                           (no-such-launch-message (launch-id-text to))))))
          ((and (send-follows request)
                (not (send-reads-follows-known-p reads)))
           (refusal :follows-unknown *follows-message*))
          ((cap-refusal caller share))
          (t
           (let ((message (send-reads-message reads))
                 (delivery (send-reads-delivery reads))
                 (wake (and (not share)
                            (not (send-quiet request))
                            (wakes-p recipient-text))))
             (acceptance (append
                          (list (message-sent-body message (send-text request)
                                                   (send-quiet request) (send-follows request)
                                                   delivery recipient-text nil wake share))
                          (and share (mail-share-bodies share))
                          (send-counted-bodies caller share))
                         (with-rally-value
                             (json-object "message" message "delivery" delivery
                                          "wake" (wake-fact-word wake))
                           share)
                         (and share (mail-share-effects share))))))))

(defun acknowledgements (deliveries)
  "The bodies that acknowledge those of DELIVERIES that are still pending."
  (loop for delivery in deliveries
        when (eq (stored-delivery-state delivery) :pending)
          collect (list :delivery-acknowledged :delivery (stored-delivery-id delivery))))

(defun reply-answer (caller request reads)
  (let* ((original (reply-reads-original reads))
         (replied-p (and original (original-replied-p original)))
         (share (and original (original-sender original)
                     (rally-mail-share (reply-reads-rally reads) (caller-address caller)
                                       (original-sender original)
                                       (reply-reads-rally-reads reads)))))
    (cond ((or (null original)
               (string/= (original-recipient original) (caller-address caller)))
           (refusal :not-yours *not-yours-message*))
          ((string= (original-kind original) "stranded-notice")
           (refusal :not-replyable *not-replyable-message*))
          ((member (original-kind original) '("turn-notice" "rally-notice") :test #'string=)
           (refusal :not-replyable *postal-notice-message*))
          ((not (live-p (original-sender-standing original)))
           (refusal :sender-retired *sender-retired-message*))
          ((and replied-p (cap-refusal caller share)))
          (t
           (let ((message (reply-reads-message reads))
                 (wake (and (not share)
                            (reply-wakes-p original)
                            (wakes-p (original-sender original)))))
             (acceptance
              (append (list (message-sent-body message (reply-text request) nil
                                               (original-message original)
                                               (reply-reads-delivery reads)
                                               (original-sender original)
                                               (original-id original) wake share))
                      (acknowledgements (list original))
                      (see (reply-reads-open-wakes reads) (list (original-id original)))
                      (and share (mail-share-bodies share))
                      (and replied-p (send-counted-bodies caller share)))
              (with-rally-value (json-object "message" message "wake" (wake-fact-word wake))
                share)
              (and share (mail-share-effects share))))))))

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
                              (caller-address caller))))
              found)
        (refusal :not-yours *not-yours-message*)
        (multiple-value-bind (ask effects) (ask-bodies (ack-reads-rally reads))
          (acceptance (append (acknowledgements found)
                              (see (ack-reads-open-wakes reads)
                                   (mapcar #'stored-delivery-id found))
                              ask)
                      (json-object "acknowledged" (json-array ids))
                      effects)))))

(defun status-answer (caller request reads)
  (let ((sender (status-reads-sender reads)))
    (if (or (null sender)
            (string/= sender (caller-address caller)))
        (refusal :not-yours *not-yours-message*)
        (let ((entries
                (mapcar (lambda (delivery)
                          (json-object
                           "recipient" (stored-delivery-recipient delivery)
                           "to_project" (json-null (status-delivery-recipient-project delivery))
                           "to_retired" (status-delivery-recipient-retired-p delivery)
                           "state" (state-name (stored-delivery-state delivery))
                           "wake" (wake-word (stored-delivery-wake delivery))))
                        (status-reads-deliveries reads))))
          (acceptance '() (json-object "message" (status-message request)
                                       "deliveries" (json-array entries)))))))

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

(defun sender-name (sender)
  "The name shown for SENDER, which is \"human\" for the human."
  (if (human-address-p sender) "human" (launch-name sender)))

(defun entry-object (entry)
  "The JSON object of a letter, stranded notice or rally notice ENTRY."
  (etypecase entry
    (letter
     (json-object "delivery" (letter-delivery entry)
                  "message" (letter-message entry)
                  "kind" "message"
                  "from" (letter-sender entry)
                  "from_name" (sender-name (letter-sender entry))
                  "from_confinement" (letter-sender-confinement entry)
                  "from_project" (json-null (letter-sender-project entry))
                  "from_retired" (letter-sender-retired-p entry)
                  "sent_at" (letter-sent-at entry)
                  "follows" (json-null (letter-follows entry))
                  "text" (letter-text entry)))
    (notice
     (json-object "delivery" (notice-delivery entry)
                  "message" (notice-message entry)
                  "kind" "stranded-notice"
                  "about" (notice-about entry)
                  "recipient" (notice-recipient entry)
                  "recipient_project" (notice-recipient-project entry)
                  "sent_at" (notice-sent-at entry)))
    (rally-notice
     (json-object "delivery" (rally-notice-delivery entry)
                  "message" (rally-notice-message entry)
                  "kind" (rally-notice-kind entry)
                  "rally" (rally-notice-rally entry)
                  "text" (rally-notice-text entry)
                  "sent_at" (rally-notice-sent-at entry)))))

(defun inbox-value (objects more)
  (json-object "deliveries" (json-array objects) "more" more))

(defun encoded-size (object)
  "The bytes that the JSON value OBJECT takes inside an answer line."
  (length (sb-ext:string-to-octets (jzon:stringify object) :external-format :utf-8)))

(defun objects-that-fit (entries empty-size limit object-function)
  "The objects of the first ENTRIES, up to LIMIT entries and one answer line. A NIL LIMIT
means no count limit. EMPTY-SIZE is the bytes of the answer line without any. Each entry is
encoded once by OBJECT-FUNCTION, and none after the first that does not fit."
  (loop for entry in entries
        for comma = 0 then 1
        for count from 1
        while (or (null limit) (<= count limit))
        for object = (funcall object-function entry)
        sum (+ comma (encoded-size object)) into size
        while (<= (+ empty-size size) +inbox-line-limit+)
        collect object))

(defun inbox-answer (request reads)
  (let* ((pending (inbox-reads-pending reads))
         (empty-line (message-line (make-result (request-id request) (inbox-value '() nil))))
         (shown (objects-that-fit pending (length empty-line) +inbox-limit+ #'entry-object)))
    (acceptance (see (inbox-reads-open-wakes reads)
                     (mapcar (lambda (object) (gethash "delivery" object)) shown))
                (inbox-value shown (< (length shown) (length pending))))))

(defun human-agents-value (objects more)
  (json-object "agents" (json-array objects) "more" more))

(defun human-list-agents-answer (request reads)
  (let* ((agents (list-agents-reads-agents reads))
         (live (remove-if #'agent-retired-p agents))
         (retired (and (list-agents-retired request)
                       (remove-if-not #'agent-retired-p agents)))
         (eligible (append (if (list-agents-all request)
                               live
                               (remove-if-not #'agent-connected-p live))
                           retired))
         (empty-line (message-line
                      (make-result (request-id request) (human-agents-value '() nil))))
         (shown (objects-that-fit eligible (length empty-line) nil
                                  (lambda (agent) (agent-object agent :human t)))))
    (acceptance '() (human-agents-value shown (< (length shown) (length eligible))))))

(defun list-agents-answer (caller request reads)
  (if (human-address-p (caller-address caller))
      (human-list-agents-answer request reads)
      (let* ((agents (list-agents-reads-agents reads))
             (shown (if (list-agents-all request)
                        agents
                        (remove-if-not #'agent-connected-p agents))))
        (acceptance '() (json-object "agents" (json-array (mapcar #'agent-object shown)))))))

;;; Resolution for the human

(defun direction-word (direction)
  (ecase direction
    (:from "from")
    (:to "to")))

(defun ambiguous-id-message (noun prefix candidates)
  "The message of an ambiguous-id refusal for PREFIX and CANDIDATES."
  (let* ((shown (subseq candidates 0 (min 5 (length candidates))))
         (lines (mapcar (lambda (candidate)
                          (format nil "~A at ~A~@[ ~A~]~@[ ~A~]"
                                  (candidate-id candidate)
                                  (candidate-at candidate)
                                  (and (candidate-direction candidate)
                                       (direction-word (candidate-direction candidate)))
                                  (candidate-party candidate)))
                        shown)))
    (format nil "~A that begin with ~A: ~{~A~^; ~}~A"
            noun prefix lines (if (> (length candidates) 5) "; and more" ""))))

(defun resolve-candidate (prefix candidates noun none-code none-message)
  "The full ID of the one candidate among CANDIDATES for PREFIX, or a refusal."
  (cond ((null candidates)
         (refusal none-code none-message))
        ((null (rest candidates))
         (candidate-id (first candidates)))
        (t
         (refusal :ambiguous-id
                  (ambiguous-id-message noun prefix candidates)))))

(defun name-refusal (code name holders)
  "The message of the refusal CODE, :NO-SUCH-NAME or :AMBIGUOUS-NAME, for NAME with HOLDERS."
  (ecase code
    (:no-such-name
     (format nil "no live launch has the name ~A" name))
    (:ambiguous-name
     (format nil "more than one live launch has the name ~A: ~{~A~^, ~}" name holders))))

(defun name-holder (name holders)
  "The one live holder of NAME among HOLDERS, or an error code and its message."
  (cond ((null holders)
         (values nil :no-such-name (name-refusal :no-such-name name holders)))
        ((rest holders)
         (values nil :ambiguous-name
                 (name-refusal :ambiguous-name name holders)))
        (t
         (values (first holders) nil nil))))

(defun resolve-send (request reads)
  "REQUEST with a name or follows resolved, or a refusal."
  (when (launch-name-p (send-to request))
    (let ((holders (send-reads-holders reads)))
      (cond ((null holders)
             (return-from resolve-send
               (refusal :no-such-name
                        (name-refusal :no-such-name (send-to request) holders))))
            ((rest holders)
             (return-from resolve-send
               (refusal :ambiguous-name
                        (name-refusal :ambiguous-name (send-to request) holders))))
            (t
             (setf request
                   (make-send (request-id request)
                              (recorded-request-content request)
                              (launch-id-from (first holders))
                              (send-text request)
                              (send-quiet request)
                              (send-follows request)))))))
  (let ((follows (send-follows request)))
    (if (null follows)
        request
        (let ((id (resolve-candidate follows
                                     (send-reads-follows-candidates reads)
                                     "messages" :follows-unknown *follows-message*)))
          (if (listp id)
              id
              (make-send (request-id request)
                         (recorded-request-content request)
                         (send-to request)
                         (send-text request)
                         (send-quiet request)
                         id))))))

(defun resolve-reply-request (request reads)
  "REQUEST with its delivery resolved, or a refusal."
  (let ((id (resolve-candidate (reply-delivery request)
                               (reply-reads-candidates reads)
                               "deliveries" :not-yours *not-yours-message*)))
    (if (listp id)
        id
        (make-reply (request-id request)
                    (recorded-request-content request)
                    id
                    (reply-text request)))))

(defun resolve-ack-request (request reads)
  "REQUEST with its deliveries resolved, or a refusal."
  (loop for prefix in (ack-deliveries request)
        for candidates in (ack-reads-candidates reads)
        for id = (resolve-candidate prefix candidates
                                    "deliveries" :not-yours *not-yours-message*)
        when (listp id)
          do (return id)
        collect id into ids
        finally (return (make-ack (request-id request)
                                  (recorded-request-content request)
                                  ids))))

(defun resolve-status-request (request reads)
  "REQUEST with its message resolved, or a refusal."
  (let ((id (resolve-candidate (status-message request)
                               (status-reads-candidates reads)
                               "messages" :not-yours *not-yours-message*)))
    (if (listp id)
        id
        (make-status (request-id request) id))))

(defun resolve-stop-request (request reads)
  "REQUEST with its rally resolved, or a refusal."
  (let ((id (resolve-candidate (rally-stop-rally request)
                               (stop-request-reads-candidates reads)
                               "rallies" :no-such-rally "no such rally")))
    (if (listp id)
        id
        (make-rally-stop (request-id request) (recorded-request-content request) id))))

(defun resolve-request (caller request reads)
  "The human caller's REQUEST with full IDs, or a refusal. Another caller's request passes
through untouched."
  (if (not (human-address-p (caller-address caller)))
      request
      (typecase request
        (send (resolve-send request reads))
        (reply (resolve-reply-request request reads))
        (ack (resolve-ack-request request reads))
        (status (resolve-status-request request reads))
        (rally-stop (resolve-stop-request request reads))
        (t request))))

;;; Answering a request

(defun record-matches-p (request record)
  (and (string= (request-record-type record) (request-type-name request))
       (json-equal (request-record-content record)
                   (recorded-request-content request))))

(defun close-send-outcome (caller request reads)
  "The outcome of the send rules for the text of the close REQUEST, which goes quietly to the other
party of the rally, or NIL when the close has no text or no live rally of the caller."
  (let* ((view (close-request-reads-rally reads))
         (other (and (rally-close-text request)
                     (rally-other-launch view (caller-address caller)))))
    (and other
         (send-answer caller
                      (make-send (request-id request) (recorded-request-content request)
                                 (launch-id-from other) (rally-close-text request) t nil)
                      (close-request-reads-send-reads reads)
                      view))))

(defun rally-close-answer (caller request reads)
  "The outcome of a rally-close: the end of the rally, after the final message that its text sends."
  (close-answer (close-request-reads-rally reads) (caller-address caller)
                (close-request-reads-rally-reads reads)
                (close-send-outcome caller request reads)))

(defun request-outcome (caller request reads)
  (etypecase request
    (rally-open (open-answer request (open-request-reads-open reads)))
    (rally-close (rally-close-answer caller request reads))
    (rally-stop (stop-answer (stop-request-reads-rally reads)
                             (stop-request-reads-rally-reads reads)))
    (send (send-answer caller request reads))
    (reply (reply-answer caller request reads))
    (ack (ack-answer caller request reads))
    (status (status-answer caller request reads))
    (self-identify (self-identify-answer caller request reads))
    (inbox (inbox-answer request reads))
    (list-agents (list-agents-answer caller request reads))))

(defun answer-mail (caller request reads)
  "The outcome of REQUEST: (:REFUSED CODE MESSAGE), or (:ACCEPTED BODIES VALUE [EFFECTS]): the
effects that a rally asks for, as `acceptance` gives them.
A record of a recorded request is answered before every rule: its result when the
type and content match, or request-conflict."
  (let ((record (and (typep request 'recorded-request)
                     (recorded-reads-record reads))))
    (cond ((and record (not (record-matches-p request record)))
           (refusal :request-conflict *conflict-message*))
          (record
           (acceptance '() (request-record-result record)))
          (t
           (let ((resolved (resolve-request caller request reads)))
             (if (listp resolved)
                 resolved
                 (let* ((outcome (request-outcome caller resolved reads))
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
                        value
                        (fourth outcome))
                       outcome))))))))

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
                        :wake (and (not (undelivered-reply-p item))
                                   (wakes-p (undelivered-sender item))))))

;;;; The socket protocol: read one message from a client, print one message to it.

(defpackage #:postal-broker/core/protocol
  (:use #:cl)
  (:local-nicknames (#:jzon #:com.inuoe.jzon))
  (:import-from #:postal-broker/core/json #:read-object)
  (:import-from #:postal-broker/core/fields
                #:field-problem #:unknown-field-problem
                #:uuid-p #:uuid-prefix-p #:uuid #:clean-string-p #:control-character-p)
  (:import-from #:postal-broker/core/launch-id
                #:launch-id #:launch-id-from #:name-p)
  (:export #:request #:request-id
           #:hello #:hello-run #:hello-role #:hello-instance
           #:hello-started #:hello-wake
           #:report-conversation #:report-conversation-conversation
           #:report-turn #:make-report-turn #:report-turn-turn
           #:report-notice #:make-report-notice #:report-notice-deliveries
           #:wake-result #:make-wake-result #:wake-result-outcome #:wake-result-reason
           #:wake-request #:make-wake-request #:wake-request-id #:wake-request-conversation
           #:list-agents #:make-list-agents #:list-agents-all #:list-agents-retired
           #:self-identify #:make-self-identify #:self-identify-conversation
           #:self-identify-role #:self-identify-summary #:self-identify-refs
           #:send #:make-send #:send-to #:send-text #:send-quiet #:send-follows
           #:inbox #:make-inbox
           #:reply #:make-reply #:reply-delivery #:reply-text
           #:ack #:make-ack #:ack-deliveries
           #:status #:make-status #:status-message
           #:queues #:make-queues #:queues-name #:queues-project #:queues-stranded
           #:thread #:make-thread #:thread-address #:thread-limit #:thread-full
           #:tail #:make-tail #:tail-history #:tail-full
           #:cap #:make-cap #:cap-launch #:cap-set
           #:recorded-request #:recorded-request-content
           #:protocol-error #:make-protocol-error #:protocol-error-id
           #:protocol-error-code #:protocol-error-message
           #:hello-result #:owner-hello-result #:report-result #:turn-result #:make-result
           #:event #:make-event #:event-name #:event-at #:event-fields
           #:event-object
           #:+deliveries-limit+
           #:error-code #:read-request #:closes-connection-p #:message-line))

(in-package #:postal-broker/core/protocol)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *error-codes*
    '((:hello-required . t)
      (:unsupported-version . t)
      (:too-long . t)
      (:bad-json . t)
      (:unknown-type . nil)
      (:bad-message . nil)
      (:wrong-socket . nil)
      (:no-such-name . nil)
      (:ambiguous-name . nil)
      (:ambiguous-id . nil)
      (:old-run . nil)
      (:retired . t)
      (:too-many-connections . t)
      (:internal . nil)
      (:no-such-launch . nil)
      (:name-reused . nil)
      (:recipient-retired . nil)
      (:follows-unknown . nil)
      (:not-yours . nil)
      (:not-replyable . nil)
      (:sender-retired . nil)
      (:request-conflict . nil)
      (:field-too-long . nil)
      (:cap-reached . nil))
    "Every code that an error can have, and whether it closes the connection."))

(deftype error-code ()
  `(member ,@(mapcar #'car *error-codes*)))

;;; Requests: what a client sends. A wake-result is one too: a client answers a wake.

(defstruct (request (:constructor nil) (:predicate nil) (:copier nil))
  (id nil :type uuid :read-only t))

(defstruct (hello
            (:include request)
            (:constructor make-hello (id run role instance started wake))
            (:predicate nil)
            (:copier nil))
  "INSTANCE and STARTED are NIL for a hook. WAKE is NIL for a client that cannot be woken."
  (run nil :type (or null uuid) :read-only t)
  (role nil :type (member :adapter :hook :human :admin) :read-only t)
  (instance nil :type (or null uuid) :read-only t)
  (started nil :type (or null (integer 0)) :read-only t)
  (wake nil :type (member :any :conversation nil) :read-only t))

(defstruct (report-conversation
            (:include request)
            (:constructor make-report-conversation (id conversation))
            (:predicate nil)
            (:copier nil))
  (conversation nil :type string :read-only t))

(defstruct (report-turn
            (:include report-conversation)
            (:constructor make-report-turn (id conversation turn))
            (:predicate nil)
            (:copier nil))
  (turn nil :type string :read-only t))

(defstruct (report-notice
            (:include request)
            (:constructor make-report-notice (id deliveries))
            (:predicate nil)
            (:copier nil))
  (deliveries nil :type list :read-only t))

(defstruct (wake-result
            (:include request)
            (:constructor make-wake-result (id outcome reason))
            (:predicate nil)
            (:copier nil))
  "What came of a wake. REASON is NIL for :REQUESTED, else a string."
  (outcome nil :type (member :requested :no-effect :uncertain) :read-only t)
  (reason nil :type (or null string) :read-only t))

(defstruct (recorded-request
            (:include request)
            (:constructor nil)
            (:predicate nil)
            (:copier nil))
  "The request's fields as received, without type and id."
  (content nil :type hash-table :read-only t))

(defstruct (list-agents
            (:include request)
            (:constructor make-list-agents (id all retired))
            (:predicate nil)
            (:copier nil))
  (all nil :type boolean :read-only t)
  (retired nil :type boolean :read-only t))

(defstruct (self-identify
            (:include recorded-request)
            (:constructor make-self-identify
                (id content conversation role summary refs))
            (:predicate nil)
            (:copier nil))
  (conversation nil :type (or string (member :current)) :read-only t)
  (role nil :type (or null string (member :unchanged)) :read-only t)
  (summary nil :type (or null string (member :unchanged)) :read-only t)
  (refs nil :type (or list (member :unchanged)) :read-only t))

(defstruct (send
            (:include recorded-request)
            (:constructor make-send (id content to text quiet follows))
            (:predicate nil)
            (:copier nil))
  (to nil :type (or (member :human) launch-id string) :read-only t)
  (text nil :type string :read-only t)
  (quiet nil :type boolean :read-only t)
  (follows nil :type (or null string) :read-only t))

(defstruct (inbox
            (:include request)
            (:constructor make-inbox (id))
            (:predicate nil)
            (:copier nil)))

(defstruct (reply
            (:include recorded-request)
            (:constructor make-reply (id content delivery text))
            (:predicate nil)
            (:copier nil))
  (delivery nil :type string :read-only t)
  (text nil :type string :read-only t))

(defstruct (ack
            (:include recorded-request)
            (:constructor make-ack (id content deliveries))
            (:predicate nil)
            (:copier nil))
  (deliveries nil :type list :read-only t))

(defstruct (status
            (:include request)
            (:constructor make-status (id message))
            (:predicate nil)
            (:copier nil))
  (message nil :type string :read-only t))

(defstruct (queues
            (:include request)
            (:constructor make-queues (id name project stranded))
            (:predicate nil)
            (:copier nil))
  (name nil :type (or null string) :read-only t)
  (project nil :type (or null string) :read-only t)
  (stranded nil :type boolean :read-only t))

(defstruct (thread
            (:include request)
            (:constructor make-thread (id address limit full))
            (:predicate nil)
            (:copier nil))
  (address nil :type (or null string) :read-only t)
  (limit 50 :type (integer 1 500) :read-only t)
  (full nil :type boolean :read-only t))

(defstruct (tail
            (:include request)
            (:constructor make-tail (id history full))
            (:predicate nil)
            (:copier nil))
  (history 0 :type (integer 0 500) :read-only t)
  (full nil :type boolean :read-only t))

(defstruct (cap
            (:include request)
            (:constructor make-cap (id launch set))
            (:predicate nil)
            (:copier nil))
  (launch nil :type string :read-only t)
  (set :absent :type (or null (integer 1 1000) (member :absent)) :read-only t))

;;; Answers, and the wake: what the broker sends

(defstruct (protocol-error
            (:constructor make-protocol-error (code message &optional id))
            (:predicate nil)
            (:copier nil))
  "ID is NIL when the message had no valid one."
  (code nil :type error-code :read-only t)
  (message nil :type string :read-only t)
  (id nil :type (or null uuid) :read-only t))

(defun closes-connection-p (protocol-error)
  (cdr (assoc (protocol-error-code protocol-error) *error-codes*)))

(defstruct (result
            (:constructor make-result (id value))
            (:predicate nil)
            (:copier nil))
  "VALUE is a JSON object, as a hash table."
  (id nil :type uuid :read-only t)
  (value nil :type hash-table :read-only t))

(defun hello-result (id launch)
  "Tells the client the text of the ID of the launch that it belongs to."
  (let ((value (make-hash-table :test #'equal)))
    (setf (gethash "launch" value) launch)
    (make-result id value)))

(defun owner-hello-result (id owner)
  "Tells a human or admin client which socket it said hello on."
  (let ((value (make-hash-table :test #'equal)))
    (setf (gethash "owner" value)
          (ecase owner
            (:human "human")
            (:admin "admin")))
    (make-result id value)))

(defun report-result (id)
  "The answer of an accepted report that has nothing to tell: an empty object."
  (make-result id (make-hash-table :test #'equal)))

(defun turn-result (id pending deliveries)
  "The answer of an accepted report-turn: the number of pending deliveries and the
IDs of the oldest ones, oldest first."
  (let ((value (make-hash-table :test #'equal)))
    (setf (gethash "pending" value) pending
          (gethash "deliveries" value)
          (make-array (length deliveries) :initial-contents deliveries))
    (make-result id value)))

(defstruct (wake-request
            (:constructor make-wake-request (id conversation))
            (:predicate nil)
            (:copier nil))
  "ID is that of the hint. CONVERSATION is NIL when none is known."
  (id nil :type uuid :read-only t)
  (conversation nil :type (or null string) :read-only t))

(defstruct (event
            (:constructor make-event (name at fields))
            (:predicate nil)
            (:copier nil))
  "NAME is the event's name, AT an ISO time string, and FIELDS an alist of
(key-string . json-value) in order."
  (name nil :type string :read-only t)
  (at nil :type string :read-only t)
  (fields nil :type list :read-only t))

(defun event-object (event)
  "EVENT as a JSON object with its type, name, time and fields in order."
  (let ((object (make-hash-table :test #'equal)))
    (setf (gethash "type" object) "event"
          (gethash "event" object) (event-name event)
          (gethash "at" object) (event-at event))
    (loop for (key . value) in (event-fields event)
          do (setf (gethash key object) value))
    object))

(defun message-line (message)
  "MESSAGE, an answer, a wake or an event, as one line of JSON in UTF-8, without a
line ending."
  (sb-ext:string-to-octets
   (with-output-to-string (stream)
     (jzon:with-writer (writer :stream stream)
       (etypecase message
         (wake-request
          (apply #'jzon:write-object writer
                 "type" "wake"
                 "id" (wake-request-id message)
                 (when (wake-request-conversation message)
                   (list "conversation" (wake-request-conversation message)))))
         (event
          (jzon:write-value writer (event-object message)))
         (result
          (jzon:write-object writer
                             "type" "result"
                             "id" (result-id message)
                             "value" (result-value message)))
         (protocol-error
          (jzon:write-object writer
                             "type" "error"
                             "id" (or (protocol-error-id message) 'null)
                             "code" (string-downcase (protocol-error-code message))
                             "message" (protocol-error-message message))))))
   :external-format :utf-8))

;;; Field rules

(defconstant +version+ 1)
(defconstant +conversation-limit+ 200)
(defconstant +role-limit+ 64)
(defconstant +summary-limit+ 200)
(defconstant +refs-limit+ 16)
(defconstant +ref-limit+ 200)
(defconstant +text-limit-bytes+ 65536)
(defconstant +deliveries-limit+ 100)
(defconstant +reason-limit+ 200)

(defun type-p (value)
  "True for any type, known or not. PostgreSQL cannot store U+0000, so no string
may hold it. The rules of the other strings already refuse it."
  (and (stringp value)
       (not (find (code-char 0) value))))

(defun version-p (value)
  (eql value +version+))

(defun start-time-p (value)
  (typep value '(integer 0)))

(defun role-named (value)
  (cdr (assoc value '(("adapter" . :adapter) ("hook" . :hook)
                      ("human" . :human) ("admin" . :admin))
              :test #'equal)))

(defun wake-named (value)
  (cdr (assoc value '(("any" . :any) ("conversation" . :conversation)) :test #'equal)))

(defun boolean-p (value)
  "True for JSON true and false only, not for JSON null."
  (typep value 'boolean))

(defun nullable-clean-string-p (value)
  "True for a clean string and for JSON null, which clears the field."
  (or (eq value 'null) (clean-string-p value)))

(defun claimed-conversation-p (value)
  "True for {\"id\": S} with a reported conversation S, or {\"current\": true}."
  (and (hash-table-p value)
       (= (hash-table-count value) 1)
       (or (multiple-value-bind (id present-p) (gethash "id" value)
             (and present-p (conversation-p id)))
           (eq (gethash "current" value) t))))

(defun recipient-p (value)
  "True for \"human\" or a launch ID."
  (and (stringp value)
       (or (string= value "human")
           (not (null (launch-id-from value))))))

(defun launch-name-or-id-p (value)
  "True for a launch ID or a launch name, but not the reserved word \"human\"."
  (and (stringp value)
       (not (string= value "human"))
       (or (not (null (launch-id-from value)))
           (name-p value))))

(defun thread-address-p (value)
  "True for a launch ID, a launch name or \"human\"."
  (and (stringp value)
       (or (string= value "human")
           (not (null (launch-id-from value)))
           (name-p value))))

(defun human-deliveries-p (value)
  "True for an array of lower case UUIDs or UUID prefixes."
  (and (simple-vector-p value)
       (every #'uuid-prefix-p value)))

(defun thread-limit-p (value)
  (and (integerp value) (<= 1 value)))

(defun thread-limit-fits-p (value)
  (<= value 500))

(defun tail-history-p (value)
  (and (integerp value) (<= 0 value)))

(defun tail-history-fits-p (value)
  (<= value 500))

(defun cap-set-p (value)
  (or (eq value 'null)
      (and (integerp value) (<= 1 value))))

(defun cap-set-fits-p (value)
  (or (eq value 'null)
      (<= value 1000)))

(defun message-text-p (value)
  "A non-empty string without U+0000: control characters are kept."
  (and (type-p value) (plusp (length value))))

(defun refs-p (value)
  "True for JSON null or an array of clean strings."
  (or (eq value 'null)
      (and (simple-vector-p value)
           (every #'clean-string-p value))))

(defun deliveries-p (value)
  "True for an array of lower case UUIDs."
  (and (simple-vector-p value)
       (every #'uuid-p value)))

(defun conversation-p (value)
  (and (clean-string-p value)
       (<= 1 (length value) +conversation-limit+)))

(defun notice-deliveries-p (value)
  "True for at most +DELIVERIES-LIMIT+ lower case UUIDs. Unlike a request of an agent, a
report that is too long is just bad."
  (and (deliveries-p value)
       (deliveries-fit-p value)))

(defun reason-p (value)
  (and (clean-string-p value)
       (<= (length value) +reason-limit+)))

(defun outcome-named (value)
  (cdr (assoc value '(("requested" . :requested)
                      ("no-effect" . :no-effect)
                      ("uncertain" . :uncertain))
              :test #'equal)))

(defun wake-outcome-p (value)
  "True for {\"outcome\": O} with O :REQUESTED, or for {\"outcome\": O, \"reason\": R}
with another O and a reason R."
  (and (hash-table-p value)
       (let ((outcome (outcome-named (gethash "outcome" value))))
         (if (eq outcome :requested)
             (= (hash-table-count value) 1)
             (and outcome
                  (= (hash-table-count value) 2)
                  (reason-p (gethash "reason" value)))))))

(defun role-fits-p (value)
  (or (eq value 'null) (<= (length value) +role-limit+)))

(defun summary-fits-p (value)
  (or (eq value 'null) (<= (length value) +summary-limit+)))

(defun refs-fit-p (value)
  (or (eq value 'null)
      (and (<= (length value) +refs-limit+)
           (every (lambda (item) (<= (length item) +ref-limit+)) value))))

(defun text-fits-p (value)
  (<= (length (sb-ext:string-to-octets value :external-format :utf-8))
      +text-limit-bytes+))

(defun deliveries-fit-p (value)
  (<= (length value) +deliveries-limit+))

(defparameter *common-rules*
  '(("type" type-p)
    ("id" uuid-p))
  "The fields of every request.")

(defparameter *owner-hello-rules*
  (append *common-rules*
          '(("version" version-p)
            ("role" role-named)))
  "The fields of a human's or admin's hello: no run, instance, started or wake.")

(defparameter *hook-hello-rules*
  (append *common-rules*
          '(("version" version-p)
            ("run" uuid-p)
            ("role" role-named))))

(defparameter *adapter-hello-rules*
  (append *hook-hello-rules*
          '(("instance" uuid-p)
            ("started" start-time-p)
            ("wake" wake-named :optional))))

(defparameter *report-rules*
  (append *common-rules*
          '(("conversation" conversation-p))))

(defparameter *turn-rules*
  (append *common-rules*
          '(("conversation" conversation-p)
            ("turn" conversation-p))))

(defparameter *notice-rules*
  (append *common-rules*
          '(("deliveries" notice-deliveries-p))))

(defparameter *result-rules*
  (append *common-rules*
          '(("value" wake-outcome-p))))

(defparameter *error-rules*
  (append *common-rules*
          '(("code" stringp)
            ("message" stringp)))
  "Those of an error in answer to a wake.")

(defparameter *list-agents-rules*
  (append *common-rules*
          '(("all" boolean-p :optional))))

(defparameter *human-list-agents-rules*
  (append *list-agents-rules*
          '(("retired" boolean-p :optional))))

(defparameter *self-identify-rules*
  (append *common-rules*
          '(("conversation" claimed-conversation-p)
            ("role" nullable-clean-string-p :optional role-fits-p)
            ("summary" nullable-clean-string-p :optional summary-fits-p)
            ("refs" refs-p :optional refs-fit-p))))

(defparameter *send-text-rules*
  '(("text" message-text-p nil text-fits-p)
    ("quiet" boolean-p :optional)))

(defparameter *send-rules*
  (append *common-rules*
          '(("to" recipient-p nil nil
             "a launch ID from list-agents, like postal.12@2647005-1797801115"))
          *send-text-rules*
          '(("follows" uuid-p :optional))))

(defparameter *human-send-rules*
  (append *common-rules*
          '(("to" launch-name-or-id-p nil nil
             "a launch ID or name from list-agents (the human does not write to itself)"))
          *send-text-rules*
          '(("follows" uuid-prefix-p :optional))))

(defparameter *reply-text-rules*
  '(("text" message-text-p nil text-fits-p)))

(defparameter *reply-rules*
  (append *common-rules*
          '(("delivery" uuid-p))
          *reply-text-rules*))

(defparameter *human-reply-rules*
  (append *common-rules*
          '(("delivery" uuid-prefix-p))
          *reply-text-rules*))

(defparameter *ack-rules*
  (append *common-rules*
          '(("deliveries" deliveries-p nil deliveries-fit-p))))

(defparameter *human-ack-rules*
  (append *common-rules*
          '(("deliveries" human-deliveries-p nil deliveries-fit-p))))

(defparameter *status-rules*
  (append *common-rules*
          '(("message" uuid-p))))

(defparameter *human-status-rules*
  (append *common-rules*
          '(("message" uuid-prefix-p))))

(defparameter *queues-rules*
  (append *common-rules*
          '(("name" clean-string-p :optional)
            ("project" clean-string-p :optional)
            ("stranded" boolean-p :optional))))

(defparameter *thread-rules*
  (append *common-rules*
          '(("address" thread-address-p :optional)
            ("limit" thread-limit-p :optional thread-limit-fits-p)
            ("full" boolean-p :optional))))

(defparameter *tail-rules*
  (append *common-rules*
          '(("history" tail-history-p :optional tail-history-fits-p)
            ("full" boolean-p :optional))))

(defparameter *cap-rules*
  (append *common-rules*
          '(("launch" launch-name-or-id-p nil nil
             "a launch ID or name from list-agents (the human has no cap)")
            ("set" cap-set-p :optional cap-set-fits-p))))

;;; Reading

(defun valid-id (object)
  (let ((id (gethash "id" object)))
    (and (uuid-p id) id)))

(defun hello-rules (object)
  "A human or admin says fewer fields, a hook fewer than an adapter. A bad role
breaks the adapter's rules."
  (let ((role (role-named (gethash "role" object))))
    (cond ((member role '(:human :admin)) *owner-hello-rules*)
          ((eq role :hook) *hook-hello-rules*)
          (t *adapter-hello-rules*))))

(defun role-taken-on-owner-p (owner role)
  (cond ((typep owner 'launch-id) (member role '(:adapter :hook)))
        ((eq owner :human) (eq role :human))
        ((eq owner :admin) (eq role :admin))))

(defun read-fields (object rules make)
  "What MAKE returns for OBJECT, or a protocol-error when OBJECT breaks RULES."
  (let ((unknown (unknown-field-problem object rules)))
    (if unknown
        (make-protocol-error :bad-message unknown (valid-id object))
        (multiple-value-bind (problem code) (field-problem object rules)
          (if problem
              (make-protocol-error code problem (valid-id object))
              (funcall make object))))))

(defun hello-from (object)
  (make-hello (gethash "id" object)
              (gethash "run" object)
              (role-named (gethash "role" object))
              (gethash "instance" object)
              (gethash "started" object)
              (wake-named (gethash "wake" object))))

(defun report-from (object)
  (make-report-conversation (gethash "id" object)
                            (gethash "conversation" object)))

(defun turn-from (object)
  (make-report-turn (gethash "id" object)
                    (gethash "conversation" object)
                    (gethash "turn" object)))

(defun notice-from (object)
  (make-report-notice (gethash "id" object)
                      (coerce (gethash "deliveries" object) 'list)))

(defun result-from (object)
  "A result is read as the outcome of a wake: the broker sends no request but a wake."
  (let ((value (gethash "value" object)))
    (make-wake-result (gethash "id" object)
                      (outcome-named (gethash "outcome" value))
                      (gethash "reason" value))))

(defun error-reason (object)
  "The code and the message of the error OBJECT as one line of at most +REASON-LIMIT+
characters."
  (let ((text (map 'string
                   (lambda (character) (if (control-character-p character) #\Space character))
                   (format nil "~A: ~A" (gethash "code" object) (gethash "message" object)))))
    (subseq text 0 (min (length text) +reason-limit+))))

(defun error-from (object)
  "An error in answer to a wake is an outcome: the client has then done nothing."
  (make-wake-result (gethash "id" object) :no-effect (error-reason object)))

(defun recorded-content (object)
  "The fields of OBJECT as received, without type and id."
  (let ((content (make-hash-table :test #'equal)))
    (loop for key being the hash-keys of object using (hash-value value)
          unless (member key '("type" "id") :test #'string=)
            do (setf (gethash key content) value))
    content))

(defun claimed-value (object name)
  "What OBJECT says about the claim NAME: :UNCHANGED when it is omitted, NIL when null clears it,
or else a string, or a list for an array."
  (let ((value (gethash name object :unchanged)))
    (cond ((eq value 'null) nil)
          ((simple-vector-p value) (coerce value 'list))
          (t value))))

(defun claimed-conversation (object)
  "The CONVERSATION slot for the validated claim OBJECT."
  (if (eq (gethash "current" object) t)
      :current
      (gethash "id" object)))

(defun list-agents-from (object)
  (make-list-agents (gethash "id" object)
                    (gethash "all" object)
                    (gethash "retired" object)))

(defun self-identify-from (object)
  (make-self-identify (gethash "id" object)
                      (recorded-content object)
                      (claimed-conversation (gethash "conversation" object))
                      (claimed-value object "role")
                      (claimed-value object "summary")
                      (claimed-value object "refs")))

(defun recipient-from (value)
  "The TO slot for the validated recipient VALUE."
  (if (string= value "human")
      :human
      (launch-id-from value)))

(defun send-from (object)
  (make-send (gethash "id" object)
             (recorded-content object)
             (recipient-from (gethash "to" object))
             (gethash "text" object)
             (gethash "quiet" object)
             (gethash "follows" object)))

(defun human-recipient-from (value)
  "The TO slot for the validated human recipient VALUE: a launch ID or the name string."
  (let ((id (launch-id-from value)))
    (if id id value)))

(defun human-send-from (object)
  (make-send (gethash "id" object)
             (recorded-content object)
             (human-recipient-from (gethash "to" object))
             (gethash "text" object)
             (gethash "quiet" object)
             (gethash "follows" object)))

(defun inbox-from (object)
  (make-inbox (gethash "id" object)))

(defun reply-from (object)
  (make-reply (gethash "id" object)
              (recorded-content object)
              (gethash "delivery" object)
              (gethash "text" object)))

(defun ack-from (object)
  (make-ack (gethash "id" object)
            (recorded-content object)
            (coerce (gethash "deliveries" object) 'list)))

(defun status-from (object)
  (make-status (gethash "id" object) (gethash "message" object)))

(defun queues-from (object)
  (make-queues (gethash "id" object)
               (gethash "name" object)
               (gethash "project" object)
               (gethash "stranded" object)))

(defun thread-from (object)
  (make-thread (gethash "id" object)
               (gethash "address" object)
               (gethash "limit" object 50)
               (gethash "full" object)))

(defun tail-from (object)
  (make-tail (gethash "id" object)
             (gethash "history" object 0)
             (gethash "full" object)))

(defun cap-from (object)
  (let ((set (gethash "set" object :absent)))
    (make-cap (gethash "id" object)
              (gethash "launch" object)
              (cond ((eq set :absent) :absent)
                    ((eq set 'null) nil)
                    (t set)))))

(defparameter *request-table*
  (list (list "report-conversation" '(:adapter :hook) *report-rules* #'report-from)
        (list "list-agents" '(:adapter :hook :human) *list-agents-rules* #'list-agents-from
              :human-rules *human-list-agents-rules*)
        (list "self-identify" '(:adapter :hook) *self-identify-rules* #'self-identify-from)
        (list "send" '(:adapter :hook :human) *send-rules* #'send-from
              :human-rules *human-send-rules* :human-maker #'human-send-from)
        (list "inbox" '(:adapter :hook :human) *common-rules* #'inbox-from)
        (list "reply" '(:adapter :hook :human) *reply-rules* #'reply-from
              :human-rules *human-reply-rules*)
        (list "ack" '(:adapter :hook :human) *ack-rules* #'ack-from
              :human-rules *human-ack-rules*)
        (list "status" '(:adapter :hook :human) *status-rules* #'status-from
              :human-rules *human-status-rules*)
        (list "report-turn" '(:adapter :hook) *turn-rules* #'turn-from)
        (list "report-notice" '(:adapter :hook) *notice-rules* #'notice-from)
        (list "result" '(:adapter :hook) *result-rules* #'result-from)
        (list "error" '(:adapter :hook) *error-rules* #'error-from)
        (list "queues" '(:human) *queues-rules* #'queues-from)
        (list "thread" '(:human) *thread-rules* #'thread-from)
        (list "tail" '(:human) *tail-rules* #'tail-from)
        (list "cap" '(:admin) *cap-rules* #'cap-from))
  "The types after hello: each name, the roles that may send it, its field rules and
its maker, with optional :HUMAN-RULES and :HUMAN-MAKER overrides after them.")

(defun entry-rules (entry role)
  (if (eq role :human)
      (or (getf (nthcdr 4 entry) :human-rules)
          (third entry))
      (third entry)))

(defun entry-maker (entry role)
  (if (eq role :human)
      (or (getf (nthcdr 4 entry) :human-maker)
          (fourth entry))
      (fourth entry)))

(defun another-version-p (version)
  "True for a version that a client of another age could send."
  (and (integerp version) (/= version +version+)))

(defun read-message (object owner role)
  (let* ((type (gethash "type" object))
         (hello-p (equal type "hello"))
         (entry (and (type-p type)
                     (assoc type *request-table* :test #'equal))))
    (flet ((refuse (code message)
             (make-protocol-error code message (valid-id object))))
      (cond ((not (or role hello-p))
             (refuse :hello-required "the first message must be hello"))
            ((and role hello-p)
             (refuse :bad-message "this connection has already said hello"))
            ;; Before the fields, because another version may have others.
            ((and hello-p (another-version-p (gethash "version" object)))
             (refuse :unsupported-version
                     (format nil "this broker speaks version ~D" +version+)))
            (hello-p
             (let ((request (read-fields object (hello-rules object) #'hello-from)))
               (if (and (not (typep request 'protocol-error))
                        (not (role-taken-on-owner-p owner (hello-role request))))
                   (refuse :bad-message
                           (format nil "the ~A role is not taken on this socket"
                                   (string-downcase
                                    (symbol-name (hello-role request)))))
                   request)))
            (entry
             (if (not (member role (second entry)))
                 (refuse :wrong-socket
                         (format nil "~A is not taken on this socket" type))
                 (read-fields object (entry-rules entry role)
                              (entry-maker entry role))))
            ((not (type-p type))
             (refuse :bad-message (field-problem object *common-rules*)))
            (t
             (refuse :unknown-type (format nil "unknown type: ~A" type)))))))

(defun read-request (octets owner role)
  "The request in the line OCTETS, or the protocol-error that answers it. The answer to a wake
is read as a request too. OWNER is the socket's launch ID, :HUMAN or :ADMIN; ROLE is the
connection's role, NIL before a hello accepted."
  (let ((object (read-object octets)))
    (if object
        (read-message object owner role)
        (make-protocol-error :bad-json "not a JSON object in valid UTF-8"))))

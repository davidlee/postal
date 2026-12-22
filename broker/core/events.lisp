;;;; The event stream: facts, history rows and tail answers as events.

(defpackage #:postal-broker/core/events
  (:use #:cl)
  (:import-from #:postal-broker/core/protocol
                #:make-event #:event-object
                #:request-id #:make-result #:tail-full #:message-line
                #:+deliveries-limit+)
  (:import-from #:postal-broker/core/mail
                #:json-object #:json-array #:wake-fact-word #:state-name
                #:objects-that-fit)
  (:import-from #:postal-broker/core/views
                #:preview-text #:text-bytes)
  (:export #:event-launch #:make-event-launch
           #:event-launch-id #:event-launch-project
           #:event-launch-harness #:event-launch-confinement
           #:event-delivery #:make-event-delivery
           #:event-delivery-id #:event-delivery-message
           #:event-delivery-sender #:event-delivery-recipient
           #:event-delivery-retired
           #:event-rally #:make-event-rally
           #:event-rally-id #:event-rally-project #:event-rally-referee
           #:event-rally-reference #:event-rally-round-limit #:event-rally-parties
           #:event-context #:make-event-context
           #:event-context-at #:event-context-launches
           #:event-context-deliveries #:event-context-rallies
           #:field-key #:fact-events #:event-from-row #:tail-answer))

(in-package #:postal-broker/core/events)

(defstruct (event-launch
            (:predicate nil)
            (:copier nil))
  "A launch as an event sees it: its ID and the project, harness and confinement."
  (id (error "ID is required.") :type string :read-only t)
  (project nil :type (or null string) :read-only t)
  (harness nil :type (or null string) :read-only t)
  (confinement nil :type (or null string) :read-only t))

(defstruct (event-delivery
            (:predicate nil)
            (:copier nil))
  "A delivery as an event sees it: its parties and, for a notice, the retired launch."
  (id (error "ID is required.") :type string :read-only t)
  (message (error "MESSAGE is required.") :type string :read-only t)
  (sender nil :type (or null string) :read-only t)
  (recipient (error "RECIPIENT is required.") :type string :read-only t)
  (retired nil :type (or null string) :read-only t))

(defstruct (event-rally
            (:predicate nil)
            (:copier nil))
  "A rally as an event sees it, from its stored row: its project, referee, reference and round limit,
and its two parties as launch ID texts, the opener first."
  (id (error "ID is required.") :type string :read-only t)
  (project nil :type (or null string) :read-only t)
  (referee nil :type (or null string) :read-only t)
  (reference nil :type (or null string) :read-only t)
  (round-limit 1 :type (integer 1) :read-only t)
  (parties nil :type list :read-only t))

(defstruct (event-context
            (:predicate nil)
            (:copier nil))
  "What facts need besides themselves: the time, launches, deliveries and rallies named."
  (at (error "AT is required.") :type string :read-only t)
  (launches nil :type list :read-only t)
  (deliveries nil :type list :read-only t)
  (rallies nil :type list :read-only t))

;;; The fields of each event, in the order that the wire shows them.

(defparameter *rally-event-fields*
  '("rally" "project" "referee" "reference" "parties")
  "The fields of every rally event: the rally, its stored project, referee and reference, and its
two parties, each a launch ID and name.")

(defparameter *event-fields*
  `(("message" . ("message" "delivery" "from" "from_project" "to" "to_project"
                  "follows" "reply_to" "quiet" "wake" "bytes" "text"))
    ("turn-notice" . ("message" "delivery" "rally" "to" "to_project" "wake" "bytes" "text"))
    ("rally-notice" . ("message" "delivery" "rally" "to" "to_project" "wake" "bytes" "text"))
    ("stranded-notice" . ("message" "delivery" "about" "to" "to_project"
                          "retired" "retired_project"))
    ("ack" . ("delivery" "message" "from" "from_project" "to" "to_project"
              "retired" "retired_project"))
    ("stranded" . ("delivery" "message" "from" "from_project" "to" "to_project"))
    ("wake" . ("launch" "project" "status" "hint" "count" "deliveries" "truncated"))
    ("wake-result" . ("launch" "project" "hint" "outcome" "reason"))
    ("launch" . ("launch" "project" "change" "harness" "confinement"))
    ("cap" . ("launch" "project" "cap"))
    ("rally-opened" . ,*rally-event-fields*)
    ("rally-refused" . ,*rally-event-fields*)
    ("turn-passed" . (,@*rally-event-fields* "from" "to" "round" "limit"))
    ("rally-nudged" . ,*rally-event-fields*)
    ("rally-paused" . ,*rally-event-fields*)
    ("rally-stalled" . ,*rally-event-fields*)
    ("rally-resumed" . ,*rally-event-fields*)
    ("referee-faulted" . (,@*rally-event-fields* "code"))
    ("rally-ended" . (,@*rally-event-fields* "reason")))
  "The wire fields of each event name, in order; row keys replace _ with -.")

(defun event-field-names (event-name)
  "The wire fields of EVENT-NAME, in order."
  (cdr (assoc event-name *event-fields* :test #'string=)))

(defun field-key (field)
  "The row plist key of the wire field FIELD."
  (intern (substitute #\- #\_ (string-upcase field)) :keyword))

(defun plist-value (plist key)
  "The value of KEY in PLIST, and whether KEY is present."
  (multiple-value-bind (indicator value tail)
      (get-properties plist (list key))
    (declare (ignore indicator))
    (if tail
        (values value t)
        (values nil nil))))

(defun launch-by-id (context id)
  "The launch of CONTEXT with ID text ID, or NIL."
  (find id (event-context-launches context)
        :key #'event-launch-id :test #'equal))

(defun delivery-by-id (context id)
  "The delivery of CONTEXT with ID text ID, or NIL."
  (find id (event-context-deliveries context)
        :key #'event-delivery-id :test #'equal))

(defun party-project (context party)
  "The project of PARTY, a launch ID text, \"human\" or NIL, in CONTEXT."
  (when (and party (not (equal party "human")))
    (let ((launch (launch-by-id context party)))
      (and launch (event-launch-project launch)))))

;;; Row to event

(defun delivery-field-json (row field)
  "The JSON value of FIELD built from ROW's :DELIVERIES."
  (multiple-value-bind (deliveries present-p) (plist-value row :deliveries)
    (let ((list-p (and present-p (listp deliveries))))
      (if (not list-p)
          'null
          (cond ((string= field "count") (length deliveries))
                ((string= field "deliveries")
                 (coerce (subseq deliveries 0 (min +deliveries-limit+ (length deliveries)))
                         'simple-vector))
                (t (> (length deliveries) +deliveries-limit+)))))))

(defun row-field-json (row field full)
  "The JSON value of FIELD for ROW, with FULL keeping the whole text."
  (cond
    ((string= field "bytes")
     (let ((text (plist-value row :text)))
       (if (stringp text) (text-bytes text) 'null)))
    ((string= field "text")
     (let ((text (plist-value row :text)))
       (if (stringp text)
           (if full text (preview-text text))
           'null)))
    ((member field '("count" "deliveries" "truncated") :test #'string=)
     (delivery-field-json row field))
    ((string= field "quiet")
     (multiple-value-bind (value present-p)
         (plist-value row (field-key field))
       (if present-p
           (and value (not (eq value 'null)))
           'null)))
    (t
     (multiple-value-bind (value present-p)
         (plist-value row (field-key field))
       (if (or (not present-p) (null value))
           'null
           value)))))

(defun event-from-row (row &key full)
  "ROW, a history or fact row, as an event; FULL keeps the whole text."
  (let* ((name (string-downcase (string (getf row :event))))
         (at (getf row :at))
         (fields (loop for field in (event-field-names name)
                       collect (cons field (row-field-json row field full)))))
    (make-event name at fields)))

;;; Facts to rows

(defun make-row (event-name at values)
  "The row of EVENT-NAME at AT from VALUES, an alist of wire field to value."
  (list* :event event-name :at at
         (loop for field in (event-field-names event-name)
               for pair = (assoc field values :test #'string=)
               when pair
                 append (list (field-key field) (cdr pair)))))

(defun message-event (fields context)
  "The event name and values of a :MESSAGE-SENT fact: a message, or a notice of a rally, which has
its kind for its name and no sender."
  (let ((from (getf fields :launch))
        (to (getf fields :recipient)))
    (values (or (getf fields :kind) "message")
            (list (cons "message" (getf fields :message))
                  (cons "delivery" (getf fields :delivery))
                  (cons "rally" (getf fields :rally))
                  (cons "from" from)
                  (cons "from_project" (party-project context from))
                  (cons "to" to)
                  (cons "to_project" (party-project context to))
                  (cons "follows" (getf fields :follows))
                  (cons "reply_to" (getf fields :reply-to))
                  (cons "quiet" (getf fields :quiet))
                  (cons "wake" (wake-fact-word (getf fields :wake)))
                  (cons "text" (getf fields :text))))))

(defun notice-event (fields context)
  "The event name and values of a :NOTICE-SENT fact."
  (let ((to (getf fields :recipient))
        (retired (getf fields :launch)))
    (values "stranded-notice"
            (list (cons "message" (getf fields :message))
                  (cons "delivery" (getf fields :delivery))
                  (cons "about" (getf fields :notice-of))
                  (cons "to" to)
                  (cons "to_project" (party-project context to))
                  (cons "retired" retired)
                  (cons "retired_project" (party-project context retired))))))

(defun ack-event (fields context)
  "The event name and values of a :DELIVERY-ACKNOWLEDGED fact."
  (let* ((delivery (delivery-by-id context (getf fields :delivery)))
         (from (and delivery (event-delivery-sender delivery)))
         (retired (and delivery (event-delivery-retired delivery)))
         (to (getf fields :launch)))
    (values "ack"
            (list (cons "delivery" (getf fields :delivery))
                  (cons "message" (and delivery (event-delivery-message delivery)))
                  (cons "from" from)
                  (cons "from_project" (party-project context from))
                  (cons "to" to)
                  (cons "to_project" (party-project context to))
                  (cons "retired" retired)
                  (cons "retired_project" (party-project context retired))))))

(defun stranded-event (fields context)
  "The event name and values of a :DELIVERY-STRANDED fact."
  (let* ((delivery (delivery-by-id context (getf fields :delivery)))
         (from (and delivery (event-delivery-sender delivery)))
         (to (getf fields :launch)))
    (values "stranded"
            (list (cons "delivery" (getf fields :delivery))
                  (cons "message" (and delivery (event-delivery-message delivery)))
                  (cons "from" from)
                  (cons "from_project" (party-project context from))
                  (cons "to" to)
                  (cons "to_project" (party-project context to))))))

(defun wake-event (kind fields context)
  "The event name and values of a :HINT-STARTED or :WAKES-CHANGED fact."
  (let ((launch (getf fields :launch)))
    (values "wake"
            (list (cons "launch" launch)
                  (cons "project" (party-project context launch))
                  (cons "status" (if (eq kind :hint-started)
                                     "attempting"
                                     (state-name (getf fields :status))))
                  (cons "hint" (and (eq kind :hint-started) (getf fields :hint)))
                  (cons "deliveries" (getf fields :deliveries))))))

(defun wake-result-event (fields context)
  "The event name and values of a :HINT-ENDED fact."
  (let ((launch (getf fields :launch)))
    (values "wake-result"
            (list (cons "launch" launch)
                  (cons "project" (party-project context launch))
                  (cons "hint" (getf fields :hint))
                  (cons "outcome" (state-name (getf fields :outcome)))
                  (cons "reason" (getf fields :reason))))))

(defparameter *launch-changes*
  '((:launch-registered . "registered")
    (:run-started . "new-run")
    (:launch-retired . "retired"))
  "The change word of each launch fact.")

(defun launch-event (kind fields context)
  "The event name and values of a launch fact."
  (let* ((launch-id (getf fields :launch))
         (launch (launch-by-id context launch-id))
         (harness (multiple-value-bind (value present-p)
                      (plist-value fields :harness)
                    (if present-p value
                        (and launch (event-launch-harness launch)))))
         (confinement (multiple-value-bind (value present-p)
                          (plist-value fields :confinement)
                        (if present-p value
                            (and launch (event-launch-confinement launch))))))
    (values "launch"
            (list (cons "launch" launch-id)
                  (cons "project" (party-project context launch-id))
                  (cons "change" (cdr (assoc kind *launch-changes*)))
                  (cons "harness" harness)
                  (cons "confinement" confinement)))))

(defun cap-event (fields context)
  "The event name and values of a :CAP-SET fact."
  (let ((launch (getf fields :launch)))
    (values "cap"
            (list (cons "launch" launch)
                  (cons "project" (party-project context launch))
                  (cons "cap" (getf fields :cap))))))

;;; The facts of a rally. Each event reads its rally from the context, never from a launch.

(defun rally-by-id (context id)
  "The rally of CONTEXT with ID text ID, or NIL."
  (find id (event-context-rallies context) :key #'event-rally-id :test #'equal))

(defun launch-name (launch)
  "The name of the launch with the ID text LAUNCH."
  (subseq launch 0 (position #\@ launch)))

(defun party-object (launch)
  "The JSON object of the party LAUNCH: its full launch ID and its name."
  (json-object "launch" launch "name" (launch-name launch)))

(defun rally-values (fields context)
  "The values every rally event has, of the rally that the fact FIELDS name."
  (let ((rally (rally-by-id context (getf fields :rally))))
    (list (cons "rally" (getf fields :rally))
          (cons "project" (and rally (event-rally-project rally)))
          (cons "referee" (and rally (event-rally-referee rally)))
          (cons "reference" (and rally (event-rally-reference rally)))
          (cons "parties" (and rally
                               (map 'simple-vector #'party-object (event-rally-parties rally)))))))

(defun rally-event (name fields context &rest extra)
  "The event name and values of a fact of a rally: the rally's values, then EXTRA."
  (values name (append (rally-values fields context) (loop for (key value) on extra by #'cddr
                                                           collect (cons key value)))))

(defun turn-passed-event (fields context)
  "The event name and values of a :TURN-PASSED fact: the old and the new holder, and the round that
the pass reaches."
  (let ((rally (rally-by-id context (getf fields :rally))))
    (rally-event "turn-passed" fields context
                 "from" (getf fields :from)
                 "to" (getf fields :holder)
                 "round" (1+ (floor (getf fields :passes) 2))
                 "limit" (and rally (event-rally-round-limit rally)))))

(defun rally-ended-event (fields context)
  "The event name and values of a :RALLY-ENDED fact: a refusal, or an end with its reason."
  (let ((reason (string-downcase (string (getf fields :reason)))))
    (if (string= reason "refused")
        (rally-event "rally-refused" fields context)
        (rally-event "rally-ended" fields context "reason" reason))))

(defun rally-state-event (fields context)
  "The event name and values of a :RALLY-STATE-CHANGED fact, when it is a stall or a resumption."
  (let ((name (case (getf fields :state)
                (:stalled "rally-stalled")
                (:open "rally-resumed"))))
    (and name (rally-event name fields context))))

(defun fact-event (fact context)
  "The event name and row values of FACT, or NIL when FACT has no event."
  (let ((kind (first fact))
        (fields (rest fact)))
    (case kind
      (:message-sent (message-event fields context))
      (:notice-sent (notice-event fields context))
      (:delivery-acknowledged (ack-event fields context))
      (:delivery-stranded (stranded-event fields context))
      ((:hint-started :wakes-changed) (wake-event kind fields context))
      (:hint-ended (wake-result-event fields context))
      ((:launch-registered :run-started :launch-retired)
       (launch-event kind fields context))
      (:cap-set (cap-event fields context))
      (:rally-opened (rally-event "rally-opened" fields context))
      (:turn-passed (turn-passed-event fields context))
      (:rally-nudged (rally-event "rally-nudged" fields context))
      (:rally-paused (rally-event "rally-paused" fields context))
      (:rally-state-changed (rally-state-event fields context))
      (:referee-faulted (rally-event "referee-faulted" fields context "code" (getf fields :code)))
      (:rally-ended (rally-ended-event fields context))
      (t nil))))

(defun fact-events (facts context &key full)
  "The events of FACTS, in order, shaped with CONTEXT; a fact with no event gives none."
  (loop for fact in facts
        for row = (multiple-value-bind (event-name values) (fact-event fact context)
                    (when event-name
                      (make-row event-name (event-context-at context) values)))
        when row collect (event-from-row row :full full)))

;;; Tail answers

(defun tail-value (events more)
  "The value of a tail answer with EVENTS and MORE."
  (json-object "events" (json-array events)
               "more" more))

(defun tail-answer (request rows)
  "The result of the tail REQUEST over ROWS, fitted to one line of 960 KiB."
  (let* ((full (tail-full request))
         (empty-line (message-line
                      (make-result (request-id request) (tail-value '() nil))))
         (newest (objects-that-fit (reverse rows)
                                   (length empty-line) nil
                                   (lambda (row)
                                     (event-object (event-from-row row :full full)))))
         (shown (reverse newest))
         (more (< (length shown) (length rows))))
    (make-result (request-id request) (tail-value shown more))))

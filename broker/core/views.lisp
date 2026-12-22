;;;; The human's views: one address's thread and the queues, shaped from read rows.

(defpackage #:postal-broker/core/views
  (:use #:cl)
  (:import-from #:postal-broker/core/launch-id
                #:launch-id-from #:launch-id-name #:name-p)
  (:import-from #:postal-broker/core/protocol
                #:request-id #:make-result #:message-line
                #:protocol-error #:make-protocol-error
                #:thread #:thread-address #:thread-limit #:thread-full
                #:queues #:queues-name #:queues-project #:queues-stranded
                #:rally-show #:rally-show-rally)
  (:import-from #:postal-broker/core/mail
                #:json-object #:json-array #:json-null #:wake-word
                #:encoded-size #:objects-that-fit #:+inbox-line-limit+
                #:state-name #:name-holder #:no-such-launch-message #:resolve-candidate)
  (:import-from #:postal-broker/core/rally
                #:rally-view-id #:rally-view-state #:rally-view-opened-at #:rally-view-referee
                #:rally-view-reference #:rally-view-passes #:rally-view-round-limit
                #:rally-view-holder #:rally-view-parties #:rally-view-refusals
                #:rally-view-nudges #:rally-view-fault #:rally-view-end-reason
                #:rally-party-launch #:rally-party-name #:rally-party-label
                #:rally-party-opener-p #:rally-party-turn-age
                #:round-number #:state-word #:party-of)
  (:export #:view-row #:make-view-row
           #:view-row-delivery #:view-row-message #:view-row-kind
           #:view-row-sent-at #:view-row-sender #:view-row-sender-project
           #:view-row-sender-retired-p #:view-row-recipient
           #:view-row-recipient-project #:view-row-recipient-retired-p
           #:view-row-state #:view-row-follows #:view-row-about
           #:view-row-retired #:view-row-retired-project
           #:view-row-text #:view-row-wake
           #:queue-line #:make-queue-line
           #:queue-line-address #:queue-line-project #:queue-line-count
           #:queue-line-oldest-at #:queue-line-wake
           #:queues-reads #:make-queues-reads
           #:queues-reads-lines #:queues-reads-deliveries
           #:queues-reads-strandings #:queues-reads-stranded
           #:view-address-kind #:view-address
           #:thread-answer #:queues-answer #:+queues-shown-limit+
           #:rally-show-reads #:make-rally-show-reads #:rally-show-answer
           #:preview-text #:text-bytes))

(in-package #:postal-broker/core/views)

(defconstant +queues-shown-limit+ 500
  "The most deliveries, and the most strandings, that a queues answer shows.")

(defstruct (view-row
            (:predicate nil)
            (:copier nil))
  "A row of what the human's two views read: a message delivery, or a notice."
  (delivery (error "DELIVERY is required.") :type string :read-only t)
  (message (error "MESSAGE is required.") :type string :read-only t)
  (kind (error "KIND is required.") :type string :read-only t)
  (sent-at (error "SENT-AT is required.") :type string :read-only t)
  (sender (error "SENDER is required.") :type (or null string) :read-only t)
  (sender-project (error "SENDER-PROJECT is required.")
                  :type (or null string) :read-only t)
  (sender-retired-p (error "SENDER-RETIRED-P is required.")
                    :type boolean :read-only t)
  (recipient (error "RECIPIENT is required.") :type string :read-only t)
  (recipient-project (error "RECIPIENT-PROJECT is required.")
                     :type (or null string) :read-only t)
  (recipient-retired-p (error "RECIPIENT-RETIRED-P is required.")
                       :type boolean :read-only t)
  (state (error "STATE is required.")
         :type (member :pending :acknowledged :stranded) :read-only t)
  (follows (error "FOLLOWS is required.") :type (or null string) :read-only t)
  (about (error "ABOUT is required.") :type (or null string) :read-only t)
  (retired (error "RETIRED is required.") :type (or null string) :read-only t)
  (retired-project (error "RETIRED-PROJECT is required.")
                   :type (or null string) :read-only t)
  (text (error "TEXT is required.") :type (or null string) :read-only t)
  (wake (error "WAKE is required.") :type (or null keyword) :read-only t))

(defstruct (queue-line
            (:predicate nil)
            (:copier nil))
  "One line of the human's queues: an address with pending mail."
  (address (error "ADDRESS is required.") :type string :read-only t)
  (project (error "PROJECT is required.") :type (or null string) :read-only t)
  (count (error "COUNT is required.") :type (integer 0) :read-only t)
  (oldest-at (error "OLDEST-AT is required.") :type string :read-only t)
  (wake (error "WAKE is required.") :type (or null keyword) :read-only t))

(defstruct (queues-reads
            (:predicate nil)
            (:copier nil))
  "What QUEUES-ANSWER shapes: lines, pending deliveries and strandings, oldest first."
  (lines (error "LINES is required.") :type list :read-only t)
  (deliveries (error "DELIVERIES is required.") :type list :read-only t)
  (strandings (error "STRANDINGS is required.") :type list :read-only t)
  (stranded (error "STRANDED is required.") :type (integer 0) :read-only t))

(defun view-address-kind (text)
  "Whether TEXT is the human, a launch ID or a name."
  (cond ((or (null text) (string= text "human")) :human)
        ((launch-id-from text) :launch-id)
        (t :name)))

(defun view-address (request text standing holders)
  "Resolve TEXT for REQUEST: an address, or a protocol error."
  (let ((id (and text (launch-id-from text))))
    (cond ((or (null text) (string= text "human"))
           (values "human" nil))
          (id
           (if standing
               (values text nil)
               (values nil (make-protocol-error
                            :no-such-launch
                            (no-such-launch-message text)
                            (request-id request)))))
          (t
           (multiple-value-bind (holder code message)
               (name-holder text holders)
             (if holder
                 (values holder nil)
                 (values nil (make-protocol-error code message
                                                  (request-id request)))))))))

(defun preview-text (text)
  "The first 200 code points of TEXT."
  (if (> (length text) 200) (subseq text 0 200) text))

(defun text-bytes (text)
  "The UTF-8 size in bytes of TEXT."
  (length (sb-ext:string-to-octets text :external-format :utf-8)))

(defun thread-object (row &key full wake)
  "The JSON object of ROW, with the whole text when FULL and a trailing WAKE when given."
  (let* ((text (view-row-text row))
         (object (json-object
                  "kind" (view-row-kind row)
                  "message" (view-row-message row)
                  "delivery" (view-row-delivery row)
                  "sent_at" (view-row-sent-at row)
                  "from" (json-null (view-row-sender row))
                  "from_project" (json-null (view-row-sender-project row))
                  "from_retired" (view-row-sender-retired-p row)
                  "to" (view-row-recipient row)
                  "to_project" (json-null (view-row-recipient-project row))
                  "to_retired" (view-row-recipient-retired-p row)
                  "state" (state-name (view-row-state row))
                  "follows" (json-null (view-row-follows row))
                  "about" (json-null (view-row-about row))
                  "retired" (json-null (view-row-retired row))
                  "retired_project" (json-null (view-row-retired-project row))
                  "bytes" (if text (text-bytes text) 'null)
                  "text" (if text (if full text (preview-text text)) 'null))))
    (when wake
      (setf (gethash "wake" object) wake))
    object))

(defun thread-value (address objects more)
  "The value of a thread answer for ADDRESS with OBJECTS and MORE."
  (json-object "address" address
               "entries" (json-array objects)
               "more" more))

(defun thread-answer (request rows)
  "The result of REQUEST, shaping ROWS into a thread and fitting its line."
  (let* ((address (or (thread-address request) "human"))
         (limit (thread-limit request))
         (older-p (> (length rows) limit))
         (selected (if older-p (last rows limit) rows))
         (empty-line (message-line
                      (make-result (request-id request)
                                   (thread-value address '() nil))))
         (newest (objects-that-fit (reverse selected)
                                   (length empty-line) nil
                                   (lambda (row)
                                     (thread-object
                                      row :full (thread-full request)))))
         (shown (reverse newest))
         (more (or older-p (< (length shown) (length selected)))))
    (make-result (request-id request) (thread-value address shown more))))

(defun queue-line-name (address)
  "The name shown for ADDRESS: \"human\" or the launch ID's name."
  (if (string= address "human")
      "human"
      (let ((id (launch-id-from address)))
        (if id (launch-id-name id) address))))

(defun queue-line-precedes-p (a b)
  "True when line A sorts before line B by project, name and address."
  (let ((project-a (or (queue-line-project a) ""))
        (project-b (or (queue-line-project b) ""))
        (name-a (queue-line-name (queue-line-address a)))
        (name-b (queue-line-name (queue-line-address b))))
    (cond ((string/= project-a project-b) (string< project-a project-b))
          ((string/= name-a name-b) (string< name-a name-b))
          (t (string< (queue-line-address a) (queue-line-address b))))))

(defun queue-line-object (line)
  "The JSON object of LINE, one queues line."
  (json-object "address" (queue-line-address line)
               "project" (json-null (queue-line-project line))
               "count" (queue-line-count line)
               "oldest_at" (queue-line-oldest-at line)
               "wake" (wake-word (queue-line-wake line))))

(defun queues-value (queues deliveries stranded strandings more)
  "The value of a queues answer from its parts."
  (json-object "queues" (json-array queues)
               "deliveries" (json-array deliveries)
               "stranded" stranded
               "strandings" (json-array strandings)
               "more" more))

(defun queues-answer (request reads)
  "The result of REQUEST, shaping and fitting READS into the queues."
  (let* ((id (request-id request))
         (name (queues-name request))
         (stranded (queues-reads-stranded reads))
         (lines (if name
                    '()
                    (sort (copy-list (queues-reads-lines reads))
                          #'queue-line-precedes-p)))
         (raw-deliveries (if name (queues-reads-deliveries reads) '()))
         (raw-strandings (if (queues-stranded request)
                             (queues-reads-strandings reads)
                             '()))
         (capped-deliveries (subseq raw-deliveries 0
                                    (min +queues-shown-limit+ (length raw-deliveries))))
         (capped-strandings (subseq raw-strandings 0
                                    (min +queues-shown-limit+ (length raw-strandings))))
         (capped-p (or (< +queues-shown-limit+ (length raw-deliveries))
                       (< +queues-shown-limit+ (length raw-strandings))))
         (empty-line (length (message-line
                              (make-result id
                                           (queues-value '() '() stranded '() nil)))))
         (shown-queues (objects-that-fit lines empty-line nil #'queue-line-object))
         (after-queues (length (message-line
                                (make-result
                                 id (queues-value shown-queues '() stranded '() nil)))))
         (shown-deliveries
           (objects-that-fit
            capped-deliveries after-queues nil
            (lambda (row)
              (thread-object row :wake (wake-word (view-row-wake row))))))
         (after-deliveries (length (message-line
                                    (make-result
                                     id (queues-value shown-queues shown-deliveries
                                                      stranded '() nil)))))
         (shown-strandings
           (objects-that-fit capped-strandings after-deliveries nil
                             (lambda (row) (thread-object row))))
         (more (or capped-p
                   (< (length shown-queues) (length lines))
                   (< (length shown-deliveries) (length capped-deliveries))
                   (< (length shown-strandings) (length capped-strandings)))))
    (make-result id (queues-value shown-queues shown-deliveries stranded
                                  shown-strandings more))))

;;; rally-show, a view for the launch and the human

(defstruct (rally-show-reads
            (:predicate nil)
            (:copier nil))
  "What RALLY-SHOW-ANSWER shapes: the rally views that the request may name, the oldest first, and
the candidates for the prefix that it gives."
  (candidates '() :type list :read-only t)
  (views '() :type list :read-only t))

(defun rally-party-object (party)
  "The JSON object of PARTY, one of a rally's two: since_turn is whole seconds, or null."
  (let ((age (rally-party-turn-age party)))
    (json-object "launch" (rally-party-launch party)
                 "name" (rally-party-name party)
                 "label" (json-null (rally-party-label party))
                 "opener" (rally-party-opener-p party)
                 "since_turn" (if age (floor age) 'null))))

(defun rally-object (view)
  "The JSON object of the rally VIEW. The round is the one that its passes reached, never past its
limit."
  (json-object "id" (rally-view-id view)
               "state" (state-word (rally-view-state view))
               "opened_at" (json-null (rally-view-opened-at view))
               "referee" (json-null (rally-view-referee view))
               "reference" (json-null (rally-view-reference view))
               "round" (min (rally-view-round-limit view) (round-number (rally-view-passes view)))
               "limit" (rally-view-round-limit view)
               "holder" (json-null (rally-view-holder view))
               "parties" (json-array (mapcar #'rally-party-object (rally-view-parties view)))
               "refusals" (rally-view-refusals view)
               "nudges" (rally-view-nudges view)
               "fault" (json-null (rally-view-fault view))
               "end_reason" (json-null (rally-view-end-reason view))))

(defun rally-show-value (objects &optional (more nil more-p))
  "The value of a rally-show answer with OBJECTS, and MORE when the answer has it: the human's."
  (let ((value (json-object "rallies" (json-array objects))))
    (when more-p
      (setf (gethash "more" value) more))
    value))

(defun rally-show-answer (request caller reads)
  "The result of the rally-show REQUEST of CALLER, an address, over READS, or the error that refuses
it. A launch sees only rallies that it is a party to. The human's list is fitted to one answer line,
with `more` when some were left out."
  (let* ((id (request-id request))
         (prefix (rally-show-rally request))
         (human-p (string= caller "human"))
         (resolved (if prefix
                       (resolve-candidate prefix (rally-show-reads-candidates reads)
                                          "rallies" :no-such-rally "no such rally")
                       prefix))
         (views (if human-p
                    (rally-show-reads-views reads)
                    (remove-if-not (lambda (view) (party-of view caller))
                                   (rally-show-reads-views reads)))))
    (cond ((consp resolved)
           (destructuring-bind (code message) (rest resolved)
             (make-protocol-error code message id)))
          ((and prefix (null views))
           (make-protocol-error :no-such-rally "no such rally" id))
          (human-p
           (let* ((empty-line (message-line (make-result id (rally-show-value '() nil))))
                  (shown (objects-that-fit views (length empty-line) nil #'rally-object)))
             (make-result id (rally-show-value shown (< (length shown) (length views))))))
          (t
           (make-result id (rally-show-value (mapcar #'rally-object views)))))))

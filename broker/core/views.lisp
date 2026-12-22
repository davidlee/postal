;;;; The human's views: one address's thread and the queues, shaped from read rows.

(defpackage #:postal-broker/core/views
  (:use #:cl)
  (:import-from #:postal-broker/core/launch-id
                #:launch-id-from #:launch-id-name #:name-p)
  (:import-from #:postal-broker/core/protocol
                #:request-id #:make-result #:message-line
                #:protocol-error #:make-protocol-error
                #:thread #:thread-address #:thread-limit #:thread-full
                #:queues #:queues-name #:queues-project #:queues-stranded)
  (:import-from #:postal-broker/core/mail
                #:json-object #:json-array #:json-null #:wake-word
                #:encoded-size #:objects-that-fit #:+inbox-line-limit+
                #:state-name #:name-holder #:no-such-launch-message)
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

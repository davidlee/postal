;;;; The human's views (thread and queues): their objects, their order and the line limit.

(in-package #:postal-broker/core/tests)
(in-suite :core)

(defparameter *view-id* "3c9e7a10-52d4-4b8f-a1e6-7d2f0c4b8a95")
(defparameter *view-launch* "postal.2@1707857-1797296380")
(defparameter *view-peer* "postal.14@1707990-1797296500")
(defparameter *view-retired* "old@1707000-1797296000")
(defparameter *views-line-limit* 983040 "960 KiB, the longest answer line of a view.")

(defparameter *thread-entry-keys*
  '("kind" "message" "delivery" "sent_at" "from" "from_project" "from_retired"
    "to" "to_project" "to_retired" "state" "follows" "about" "retired"
    "retired_project" "bytes" "text")
  "The keys of one thread object, in the order of the spec.")

(defparameter *queue-line-keys*
  '("address" "project" "count" "oldest_at" "wake")
  "The keys of one queues line, in the order of the spec.")

;;; Parsing an answer line with its key order kept

(defstruct (view-json-object
            (:constructor make-view-json-object (pairs))
            (:predicate nil)
            (:copier nil))
  "A parsed JSON object: its keys and values as conses, in order."
  (pairs nil :type list :read-only t))

(defun view-parse-ordered-value (parser event value)
  (ecase event
    (:value value)
    (:begin-object
     (loop with pairs = '()
           do (multiple-value-bind (next next-value)
                    (com.inuoe.jzon:parse-next parser)
                (ecase next
                  (:end-object (return (make-view-json-object (nreverse pairs))))
                  (:object-key
                   (multiple-value-bind (item-event item-value)
                       (com.inuoe.jzon:parse-next parser)
                     (push (cons next-value
                                 (view-parse-ordered-value parser item-event item-value))
                           pairs)))))))
    (:begin-array
     (loop with items = '()
           do (multiple-value-bind (next next-value)
                    (com.inuoe.jzon:parse-next parser)
                (ecase next
                  (:end-array
                   (return (make-array (length items)
                                       :initial-contents (nreverse items))))
                  ((:value :begin-object :begin-array)
                   (push (view-parse-ordered-value parser next next-value) items))))))))

(defun view-parse-answer (answer)
  "ANSWER, a result, parsed from its MESSAGE-LINE JSON with objects keeping their key order."
  (let ((text (sb-ext:octets-to-string (message-line answer) :external-format :utf-8)))
    (com.inuoe.jzon:with-parser (parser text)
      (multiple-value-bind (event value) (com.inuoe.jzon:parse-next parser)
        (view-parse-ordered-value parser event value)))))

(defun view-json-keys (object)
  "The keys of OBJECT, a parsed JSON object, in order."
  (mapcar #'car (view-json-object-pairs object)))

(defun view-json-get (object key)
  "The value of KEY in OBJECT, a parsed JSON object."
  (let ((pair (assoc key (view-json-object-pairs object) :test #'string=)))
    (unless pair
      (error "No key ~S in ~S" key (view-json-keys object)))
    (cdr pair)))

(defun view-json-items (object key)
  "The items of the array under KEY in OBJECT, a parsed JSON object, as a list."
  (let ((value (view-json-get object key)))
    (unless (and (vectorp value) (not (stringp value)))
      (error "The value of ~S is no array: ~S" key value))
    (coerce value 'list)))

(defun view-pairs (&rest keys-and-values)
  "A JSON object's pairs from alternating keys and values, for comparison."
  (loop for (key value) on keys-and-values by #'cddr
        collect (cons key value)))

(defun view-result-value (answer request-id)
  "The value of ANSWER, a result for REQUEST-ID, with its outer keys checked."
  (let ((parsed (view-parse-answer answer)))
    (is (equal '("type" "id" "value") (view-json-keys parsed))
        "the result keys and their order: ~S" (view-json-keys parsed))
    (is (equal "result" (view-json-get parsed "type")))
    (is (equal request-id (view-json-get parsed "id")))
    (view-json-get parsed "value")))

(defun view-thread-value (request rows)
  "The result value of the thread request REQUEST over ROWS, parsed with key order."
  (let ((value (view-result-value (thread-answer request rows) (request-id request))))
    (is (equal '("address" "entries" "more") (view-json-keys value))
        "the thread value keys and their order: ~S" (view-json-keys value))
    value))

(defun view-queues-value (request reads)
  "The result value of the queues request REQUEST over READS, parsed with key order."
  (let ((value (view-result-value (queues-answer request reads) (request-id request))))
    (is (equal '("queues" "deliveries" "stranded" "strandings" "more")
               (view-json-keys value))
        "the queues value keys and their order: ~S" (view-json-keys value))
    value))

;;; Rows, requests and reads

(defun view-uuid (kind number)
  "A different lower case UUID text for KIND and NUMBER."
  (format nil "~(~8,'0x-0000-4000-8000-~12,'0x~)" kind number))

(defun view-letter-row (&key (number 1) (delivery (view-uuid #x1000 number))
                             (message (view-uuid #x2000 number))
                             (sent-at "2026-12-22T10:15:02.123Z")
                             (sender *view-launch*) (sender-project "postal")
                             (sender-retired-p nil) (recipient *view-peer*)
                             (recipient-project "worker") (recipient-retired-p nil)
                             (state :pending) follows about retired retired-project
                             (text "Sections 1-3 reviewed at rev 28.") wake)
  "A view row of a message, with NUMBER's IDs unless given."
  (make-view-row :delivery delivery :message message :kind "message"
                 :sent-at sent-at :sender sender :sender-project sender-project
                 :sender-retired-p sender-retired-p :recipient recipient
                 :recipient-project recipient-project
                 :recipient-retired-p recipient-retired-p :state state
                 :follows follows :about about :retired retired
                 :retired-project retired-project :text text :wake wake))

(defun view-notice-row (&key (number 1) (delivery (view-uuid #x3000 number))
                             (message (view-uuid #x4000 number))
                             (sent-at "2026-12-22T10:20:00.123Z")
                             (recipient *view-launch*) (recipient-project "postal")
                             (recipient-retired-p nil) (state :stranded)
                             (about (view-uuid #x2000 number))
                             (retired *view-retired*) (retired-project "old")
                             wake)
  "A view row of a stranded notice, with NUMBER's IDs unless given."
  (make-view-row :delivery delivery :message message :kind "stranded-notice"
                 :sent-at sent-at :sender nil :sender-project nil
                 :sender-retired-p nil :recipient recipient
                 :recipient-project recipient-project
                 :recipient-retired-p recipient-retired-p :state state
                 :follows nil :about about :retired retired
                 :retired-project retired-project :text nil :wake wake))

(defun view-stranded-row (&rest options)
  "A view row of a stranded message to the retired launch."
  (apply #'view-letter-row
         (append options
                 (list :sender *view-launch* :sender-project "postal"
                       :recipient *view-retired* :recipient-project "old"
                       :recipient-retired-p t :state :stranded))))

(defun view-queue-line (&key address project count oldest-at wake)
  (make-queue-line :address address :project project :count count
                   :oldest-at oldest-at :wake wake))

(defun view-queues-reads (&key lines deliveries strandings (stranded 0))
  (make-queues-reads :lines lines :deliveries deliveries
                     :strandings strandings :stranded stranded))

(defun view-entries (request rows)
  (view-json-items (view-thread-value request rows) "entries"))

;;; thread

(test thread-letter-entry-has-the-specs-17-keys-in-order-and-its-values
  ;; A wrong implementation that copies the inbox entry's key order, swaps delivery and
  ;; message, leaves out the retired flags, or computes bytes from LENGTH fails.
  (let* ((body (concatenate 'string "rev " (chars #xE9 #x20AC #x1F600) " ok"))
         (delivery (view-uuid #x1000 1))
         (message (view-uuid #x2000 1))
         (follows (view-uuid #x5000 1))
         (row (view-letter-row :number 1 :delivery delivery :message message
                               :sent-at "2026-12-22T10:15:02.123Z"
                               :sender *view-launch* :sender-project "postal"
                               :sender-retired-p t :recipient *view-peer*
                               :recipient-project "worker" :recipient-retired-p t
                               :state :acknowledged :follows follows :text body))
         (request (make-thread *view-id* *view-launch* 50 nil))
         (value (view-thread-value request (list row)))
         (entries (view-json-items value "entries"))
         (entry (first entries)))
    (is (= 1 (length entries)))
    (is (equal *view-launch* (view-json-get value "address")))
    (is (null (view-json-get value "more")))
    (is (equal *thread-entry-keys* (view-json-keys entry)))
    (is (equal (view-pairs
                "kind" "message"
                "message" message
                "delivery" delivery
                "sent_at" "2026-12-22T10:15:02.123Z"
                "from" *view-launch*
                "from_project" "postal"
                "from_retired" t
                "to" *view-peer*
                "to_project" "worker"
                "to_retired" t
                "state" "acknowledged"
                "follows" follows
                "about" 'null
                "retired" 'null
                "retired_project" 'null
                "bytes" (length (sb-ext:string-to-octets body :external-format :utf-8))
                "text" body)
               (view-json-object-pairs entry))
        "the letter entry's fields and their order")))

(test thread-notice-entry-has-the-specs-notice-fields-and-nulls
  ;; A wrong implementation that shapes a notice like a letter (sender, projects, bytes,
  ;; text) or omits about, retired or retired_project fails.
  (let* ((delivery (view-uuid #x3000 2))
         (message (view-uuid #x4000 2))
         (about (view-uuid #x2000 2))
         (row (view-notice-row :number 2 :delivery delivery :message message
                               :sent-at "2026-12-22T10:20:00.123Z"
                               :recipient *view-launch* :recipient-project "postal"
                               :about about :retired *view-retired*
                               :retired-project "old"))
         (request (make-thread *view-id* *view-launch* 50 nil))
         (entry (first (view-entries request (list row)))))
    (is (equal *thread-entry-keys* (view-json-keys entry)))
    (is (equal (view-pairs
                "kind" "stranded-notice"
                "message" message
                "delivery" delivery
                "sent_at" "2026-12-22T10:20:00.123Z"
                "from" 'null
                "from_project" 'null
                "from_retired" nil
                "to" *view-launch*
                "to_project" "postal"
                "to_retired" nil
                "state" "stranded"
                "follows" 'null
                "about" about
                "retired" *view-retired*
                "retired_project" "old"
                "bytes" 'null
                "text" 'null)
               (view-json-object-pairs entry))
        "the notice entry's fields and their order")))

(test thread-human-party-is-named-human-with-a-null-project-and-not-retired
  ;; A wrong implementation that treats human as a launch with a project or retired flag,
  ;; or omits the party's name, fails.
  (let* ((from-human (view-letter-row :number 1 :sender "human" :sender-project nil
                                      :sender-retired-p nil))
         (to-human (view-letter-row :number 2 :sender *view-launch*
                                    :sender-project "postal" :sender-retired-p nil
                                    :recipient "human" :recipient-project nil
                                    :recipient-retired-p nil))
         (request (make-thread *view-id* nil 50 nil))
         (entries (view-entries request (list from-human to-human)))
         (as-sender (first entries))
         (as-recipient (second entries)))
    (is (equal "human" (view-json-get as-sender "from")))
    (is (eq 'null (view-json-get as-sender "from_project")))
    (is (null (view-json-get as-sender "from_retired")))
    (is (equal "human" (view-json-get as-recipient "to")))
    (is (eq 'null (view-json-get as-recipient "to_project")))
    (is (null (view-json-get as-recipient "to_retired")))))

(test thread-text-is-cut-to-200-code-points-unless-full-is-true
  ;; A wrong implementation that cuts by UTF-8 bytes or UTF-16 code units, or that
  ;; cuts a body of exactly 200 code points, or ignores FULL, fails: the body is astral.
  (let* ((astral (code-char #x1F600))
         (body (make-string 250 :initial-element astral))
         (row (view-letter-row :number 1 :text body))
         (cut-request (make-thread *view-id* *view-launch* 50 nil))
         (full-request (make-thread *view-id* *view-launch* 50 t))
         (cut-entry (first (view-entries cut-request (list row))))
         (full-entry (first (view-entries full-request (list row)))))
    (is (eql 1000 (view-json-get cut-entry "bytes")) "the whole body's UTF-8 size")
    (is (equal (make-string 200 :initial-element astral)
               (view-json-get cut-entry "text"))
        "the preview is 200 code points, not bytes or UTF-16 units")
    (is (eql 1000 (view-json-get full-entry "bytes")))
    (is (equal body (view-json-get full-entry "text")) "full keeps the whole body"))
  (let* ((astral (code-char #x1F600))
         (exact (make-string 200 :initial-element astral))
         (row (view-letter-row :number 2 :text exact))
         (request (make-thread *view-id* *view-launch* 50 nil))
         (entry (first (view-entries request (list row)))))
    (is (equal exact (view-json-get entry "text"))
        "a body of exactly 200 code points is not cut")
    (is (eql 800 (view-json-get entry "bytes")))))

(test thread-limit-takes-the-newest-rows-oldest-first-and-sets-more
  ;; A wrong implementation that takes the first LIMIT (oldest) rows, reverses the
  ;; order, or reports more without counting the extra row fails.
  (let* ((rows (loop for number from 1 to 4
                     collect (view-letter-row
                              :number number
                              :sent-at (format nil "2026-12-22T10:~2,'0D:00.000Z"
                                               number))))
         (request (make-thread *view-id* *view-launch* 3 nil))
         (value (view-thread-value request rows))
         (entries (view-json-items value "entries")))
    (is (= 3 (length entries)))
    (is (equal (list (view-uuid #x2000 2) (view-uuid #x2000 3) (view-uuid #x2000 4))
               (mapcar (lambda (entry) (view-json-get entry "message")) entries))
        "the newest 3, oldest first")
    (is (eq t (view-json-get value "more"))))
  (let* ((rows (loop for number from 1 to 3
                     collect (view-letter-row :number number)))
         (request (make-thread *view-id* *view-launch* 3 nil))
         (value (view-thread-value request rows))
         (entries (view-json-items value "entries")))
    (is (= 3 (length entries)))
    (is (equal (list (view-uuid #x2000 1) (view-uuid #x2000 2) (view-uuid #x2000 3))
               (mapcar (lambda (entry) (view-json-get entry "message")) entries)))
    (is (null (view-json-get value "more")) "no older row was left out")))

(test thread-answer-fits-960-kib-keeping-the-newest-and-echoes-the-address
  ;; A wrong implementation that ignores +INBOX-LINE-LIMIT+ (a line over 983040 bytes),
  ;; drops the newest rows instead of the oldest, or loses the request address fails.
  (let* ((body (make-string 65536 :initial-element #\x))
         (rows (loop for number from 1 to 17
                     collect (view-letter-row :number number :text body)))
         (request (make-thread *view-id* *view-launch* 50 t))
         (answer (thread-answer request rows))
         (value (view-result-value answer (request-id request)))
         (entries (view-json-items value "entries"))
         (messages (mapcar (lambda (entry) (view-json-get entry "message")) entries))
         (kept (length entries)))
    (is (<= (length (message-line answer)) *views-line-limit*)
        "the answer line is at most 960 KiB")
    (is (eq t (view-json-get value "more")))
    (is (plusp kept))
    (is (equal (loop for number from (- 18 kept) to 17
                     collect (view-uuid #x2000 number))
               messages)
        "the newest rows are kept, oldest first; the oldest are dropped")
    (is (equal *view-launch* (view-json-get value "address"))
        "the address echoes the request's address as typed"))
  (let* ((row (view-letter-row :number 1))
         (request (make-thread *view-id* nil 50 nil))
         (value (view-thread-value request (list row))))
    (is (equal "human" (view-json-get value "address"))
        "an absent address is the human")))

;;; queues

(test queues-lines-sort-by-project-then-name-then-address-and-word-the-wake
  ;; A wrong implementation that sorts by raw address text (putting "a.b@1-2" before
  ;; "a@1-2"), omits project or name ordering, leaves a keyword in `wake`, or treats a
  ;; NIL wake as null instead of "quiet" fails.
  (let* ((lines (list
                 (view-queue-line :address "human" :project "postal" :count 3
                                  :oldest-at "2026-12-22T10:12:00.456Z" :wake nil)
                 (view-queue-line :address "a.b@1-2" :project "postal" :count 1
                                  :oldest-at "2026-12-22T10:13:00.000Z" :wake :waiting)
                 (view-queue-line :address "z@1-2" :project "alternate" :count 4
                                  :oldest-at "2026-12-22T10:14:00.000Z" :wake nil)
                 (view-queue-line :address "a@2-3" :project "postal" :count 5
                                  :oldest-at "2026-12-22T10:15:00.000Z"
                                  :wake :requested)
                 (view-queue-line :address "a@1-2" :project "postal" :count 2
                                  :oldest-at "2026-12-22T10:10:00.123Z"
                                  :wake :waiting)))
         (reads (view-queues-reads :lines lines))
         (request (make-queues *view-id* nil nil nil))
         (value (view-queues-value request reads))
         (queues (view-json-items value "queues")))
    (is (= 5 (length queues)))
    (dolist (line queues)
      (is (equal *queue-line-keys* (view-json-keys line))))
    (is (equal
         (list (view-pairs "address" "z@1-2" "project" "alternate" "count" 4
                           "oldest_at" "2026-12-22T10:14:00.000Z" "wake" "quiet")
               (view-pairs "address" "a@1-2" "project" "postal" "count" 2
                           "oldest_at" "2026-12-22T10:10:00.123Z" "wake" "waiting")
               (view-pairs "address" "a@2-3" "project" "postal" "count" 5
                           "oldest_at" "2026-12-22T10:15:00.000Z" "wake" "requested")
               (view-pairs "address" "a.b@1-2" "project" "postal" "count" 1
                           "oldest_at" "2026-12-22T10:13:00.000Z" "wake" "waiting")
               (view-pairs "address" "human" "project" "postal" "count" 3
                           "oldest_at" "2026-12-22T10:12:00.456Z" "wake" "quiet"))
         (mapcar #'view-json-object-pairs queues))
        "the lines by project, name, then address, with the wake word")))

(test queues-deliveries-are-thread-objects-with-a-last-wake-and-200-code-point-text
  ;; A wrong implementation that uses the thread keys without wake, puts wake before
  ;; text, or prints the whole body in queues (queues has no FULL) fails.
  (let* ((astral (code-char #x1F600))
         (body (make-string 250 :initial-element astral))
         (letter (view-letter-row :number 1 :text body :wake :waiting))
         (notice (view-notice-row :number 2 :wake nil))
         (reads (view-queues-reads :deliveries (list letter notice)))
         (request (make-queues *view-id* *view-launch* nil nil))
         (value (view-queues-value request reads))
         (deliveries (view-json-items value "deliveries"))
         (letter-entry (first deliveries))
         (notice-entry (second deliveries)))
    (is (= 2 (length deliveries)))
    (dolist (entry deliveries)
      (is (equal (append *thread-entry-keys* (list "wake"))
                 (view-json-keys entry))
          "a delivery is a thread object with wake last"))
    (is (equal (make-string 200 :initial-element astral)
               (view-json-get letter-entry "text"))
        "the text is always cut to 200 code points")
    (is (eql 1000 (view-json-get letter-entry "bytes")))
    (is (equal "waiting" (view-json-get letter-entry "wake")))
    (is (equal "quiet" (view-json-get notice-entry "wake")))
    (is (equal "stranded-notice" (view-json-get notice-entry "kind")))
    (is (eq 'null (view-json-get notice-entry "text")))))

(test queues-gives-the-stranded-count-strandings-as-given-and-empty-parts-as-arrays
  ;; A wrong implementation that omits an empty part, derives `stranded` from the list
  ;; length instead of echoing it, or reorders strandings fails.
  (let* ((empty-reads (view-queues-reads))
         (empty-request (make-queues *view-id* nil nil nil))
         (empty-value (view-queues-value empty-request empty-reads)))
    (is (null (view-json-items empty-value "queues")))
    (is (null (view-json-items empty-value "deliveries")))
    (is (null (view-json-items empty-value "strandings")))
    (is (eql 0 (view-json-get empty-value "stranded")))
    (is (null (view-json-get empty-value "more"))))
  (let* ((first-row (view-stranded-row :number 1 :text "first"))
         (second-row (view-stranded-row :number 2 :text "second"))
         (reads (view-queues-reads :strandings (list second-row first-row)
                                   :stranded 2))
         (request (make-queues *view-id* nil "postal" t))
         (value (view-queues-value request reads))
         (strandings (view-json-items value "strandings")))
    (is (eql 2 (view-json-get value "stranded"))
        "stranded echoes the read count, not the shown list length")
    (is (= 2 (length strandings)))
    (dolist (entry strandings)
      (is (equal *thread-entry-keys* (view-json-keys entry))
          "a stranding is a thread object"))
    (is (equal (list (view-uuid #x2000 2) (view-uuid #x2000 1))
               (mapcar (lambda (entry) (view-json-get entry "message")) strandings))
        "strandings keep the order given")
    (is (equal "stranded" (view-json-get (first strandings) "state")))
    (is (equal *view-retired* (view-json-get (first strandings) "to")))
    (is (equal "old" (view-json-get (first strandings) "to_project")))
    (is (eq t (view-json-get (first strandings) "to_retired")))))

(test queues-caps-deliveries-at-500-and-says-more
  ;; A wrong implementation that shows all 501 rows or caps without setting more fails.
  (let* ((rows (loop for number from 1 to 501
                     collect (view-letter-row :number number)))
         (reads (view-queues-reads :deliveries rows))
         (request (make-queues *view-id* *view-launch* nil nil))
         (value (view-queues-value request reads))
         (deliveries (view-json-items value "deliveries")))
    (is (= 500 (length deliveries)))
    (is (eq t (view-json-get value "more")))
    (is (equal (loop for number from 1 to 500
                     collect (view-uuid #x2000 number))
               (mapcar (lambda (entry) (view-json-get entry "message")) deliveries))
        "the oldest 500 are shown, oldest first")))

(test queues-fits-the-whole-value-in-960-kib-and-says-more
  ;; A wrong implementation that ignores the 960 KiB line budget or never sets more
  ;; fails. The fixture's whole unfitted value is over 960 KiB.
  (let* ((astral (code-char #x1F600))
         (body (make-string 250 :initial-element astral))
         (deliveries (loop for number from 1 to 500
                           collect (view-letter-row :number number :text body)))
         (strandings (loop for number from 501 to 1000
                           collect (view-stranded-row :number number :text body)))
         (reads (view-queues-reads :deliveries deliveries :strandings strandings
                                   :stranded 500))
         (request (make-queues *view-id* *view-launch* nil t))
         (answer (queues-answer request reads))
         (value (view-result-value answer (request-id request)))
         (shown-deliveries (view-json-items value "deliveries"))
         (shown-strandings (view-json-items value "strandings")))
    (is (<= (length (message-line answer)) *views-line-limit*)
        "the answer line is at most 960 KiB")
    (is (eq t (view-json-get value "more")))
    (is (or (plusp (length shown-deliveries))
            (plusp (length shown-strandings)))
        "some objects that fit are kept")))

;;; view-address and view-address-kind

(test view-address-kind-tells-human-launch-id-and-name
  ;; A wrong implementation that checks the name before the launch ID, or treats human
  ;; as a name, fails for one of the three.
  (is (eq :human (view-address-kind "human")))
  (is (eq :launch-id (view-address-kind *view-launch*)))
  (is (eq :name (view-address-kind "postal.14")))
  (is (eq :name (view-address-kind "postal.14.x")))
  (is (eq :launch-id (view-address-kind "human@1-2"))))

(test view-address-resolves-human-launch-ids-and-names-or-refuses
  ;; A wrong implementation that refuses a retired launch, returns the name instead of
  ;; its holder, chooses one of two holders, or forgets the request ID in a refusal fails.
  (let* ((request (make-thread *view-id* nil 50 nil)))
    (flet ((expect-address (text standing holders expected)
             (multiple-value-bind (address error)
                 (view-address request text standing holders)
               (is (null error) "~S: no refusal expected, got ~S" text error)
               (is (equal expected address) "~S" text))))
      (expect-address nil nil nil "human")
      (expect-address "human" nil nil "human")
      (expect-address *view-launch* :live nil *view-launch*)
      (expect-address *view-launch* :retired nil *view-launch*)
      (expect-address "postal.14" nil (list *view-peer*) *view-peer*))
    (flet ((expect-refusal (text standing holders code message)
             (multiple-value-bind (address error)
                 (view-address request text standing holders)
               (is (null address) "~S: expected a refusal" text)
               (is (typep error 'protocol-error) "~S: ~S" text error)
               (when (typep error 'protocol-error)
                 (is (eq code (protocol-error-code error)) "~S: ~S" text error)
                 (is (equal message (protocol-error-message error)) "~S: ~S" text error)
                 (is (equal *view-id* (protocol-error-id error))
                     "~S: the refusal carries the request ID" text)))))
      (expect-refusal *view-launch* nil nil :no-such-launch
                      (format nil "no launch was ever registered with the ID ~A"
                              *view-launch*))
      (expect-refusal "ghost" nil nil :no-such-name
                      "no live launch has the name ghost")
      (expect-refusal "postal.14" nil nil :no-such-name
                      "no live launch has the name postal.14")
      (expect-refusal "postal.14" nil (list *view-launch* *view-peer*)
                      :ambiguous-name
                      (format nil "more than one live launch has the name ~A: ~A, ~A"
                              "postal.14" *view-launch* *view-peer*)))))

(in-package #:postal-broker/tests)
(in-suite :human)

;;;; The human's views over the wire: the broker's read-queues and read-thread paths.
;;;; `--project` is the request field `project`; the database view `pending_deliveries`
;;;; is what the count and the project filter tests compare against.

(defparameter *view-database-tables*
  '("messages" "deliveries" "acknowledgements" "strandings" "wakes" "hints"
    "requests" "launches")
  "Every table whose rows a view must leave as it found them.")

(defun table-snapshot (table)
  (pomo:query (format nil "select row_to_json(t)::text from ~A t order by 1" table)
              :column))

(defun database-snapshot ()
  "Every row and column of the tables the views must not change, as text."
  (loop for table in *view-database-tables*
        collect (cons table (table-snapshot table))))

(defun check-database-unchanged (label work)
  (let ((before (database-snapshot)))
    (prog1 (funcall work)
      (is (equal before (database-snapshot))
          "~A changed the database" label))))

(defun view-exchange (client line label)
  "Exchange LINE on CLIENT, checking the database before and after."
  (check-database-unchanged label (lambda () (exchange client line))))

(defun view-value (client type fields &optional label)
  "The value of TYPE with FIELDS on CLIENT, checked to be a result, database unchanged."
  (let* ((line (request-line type fields))
         (answer (view-exchange client line (or label type)))
         (value (value-of answer)))
    (is (hash-table-p value) "~A was not answered with a result: ~S"
        (or label type) (plain answer))
    value))

(defun raw-view-line (client type fields &optional label)
  "The raw answer line of TYPE with FIELDS on CLIENT, and an unchanged database."
  (let ((line (request-line type fields)))
    (check-database-unchanged (or label type)
                              (lambda () (exchange-raw client line)))))

(defun check-view-refusal (client line code)
  "Check LINE is refused with CODE on CLIENT, whose connection survives, unchanged database."
  (check-database-unchanged (format nil "refusal ~A" code)
                            (lambda () (check-refusal client line code))))

(defun human-post (client to text &rest more)
  "Send TEXT from the human CLIENT to TO, returning the result's value."
  (let* ((line (request-line "send" (list* "to" (id-text to) "text" text more)))
         (answer (exchange client line))
         (value (value-of answer)))
    (is (hash-table-p value) "the human's send to ~A: ~S" (id-text to) (plain answer))
    value))

(defun queue-lines-summary (value)
  "The fields of each queues line, in order, after checking its keys."
  (mapcar (lambda (line)
            (is (equal '("address" "count" "oldest_at" "project" "wake")
                       (keys-of line))
                "the line's fields: ~S" (plain line))
            (list (get-field line "address")
                  (get-field line "project")
                  (get-field line "count")
                  (get-field line "oldest_at")
                  (get-field line "wake")))
          (items-of (get-field value "queues"))))

(defun view-entries (value)
  (items-of (get-field value "entries")))

(defun pending-count (recipient)
  "The count of pending deliveries for RECIPIENT, from the database's own view."
  (pomo:query "select count(*) from pending_deliveries where recipient = $1"
              recipient :single))

(defun human-project-pending-count (project)
  "The count of pending mail to human from launches of PROJECT, from the database view."
  (pomo:query "select count(*)
               from pending_deliveries d
               join messages m on m.id = d.message
               join launches l on l.id = m.sender
               where d.recipient = 'human' and l.project = $1"
              project :single))

(defun pending-oldest-at (recipient &optional project)
  "The ISO sent_at of the oldest pending delivery for RECIPIENT, of PROJECT if given."
  (if project
      (pomo:query "select to_char(m.sent_at at time zone 'UTC',
                                  'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"')
                    from pending_deliveries d
                    join messages m on m.id = d.message
                    join launches l on l.id = m.sender
                    where d.recipient = $1 and l.project = $2
                    order by m.sent_at, d.id limit 1"
                   recipient project :single)
      (pomo:query "select to_char(m.sent_at at time zone 'UTC',
                                  'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"')
                    from pending_deliveries d
                    join messages m on m.id = d.message
                    where d.recipient = $1
                    order by m.sent_at, d.id limit 1"
                   recipient :single)))

(defun message-sent-at (message)
  (pomo:query "select to_char(sent_at at time zone 'UTC',
                              'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"')
               from messages where id = $1"
              message :single))

;;;; EX-1: the views are read-only.

(test queues-and-thread-change-nothing-in-the-database
  ;; A wrong implementation that records a requests row, sees the waiting wake, or
  ;; acknowledges mail changes the snapshot around the exchanges below.
  (with-broker (broker directory log)
    (with-ending-launches (broker directory end (worker "worker" :project "postal"))
      (with-owner-client (human :human directory)
        (let* ((sent (human-post human worker "waiting letter"))
               (delivery (get-field sent "delivery"))
               (requests-before (pomo:query "select count(*) from requests" :single)))
          (is (equal "waiting" (get-field sent "wake")))
          (is (equal (list "waiting" nil) (wake-state delivery)))
          (dolist (line (list (request-line "queues" '())
                              (request-line "queues" (list "name" "worker"))
                              (request-line "queues" (list "name" (launch-id-text worker)))
                              (request-line "queues" (list "project" "postal"))
                              (request-line "queues" (list "stranded" t))
                              (request-line "thread" '())
                              (request-line "thread" (list "address" "human"))
                              (request-line "thread" (list "address" "worker"))
                              (request-line "thread" (list "address" (launch-id-text worker)))
                              (request-line "thread" (list "address" (launch-id-text worker)
                                                           "full" t))))
            (let ((answer (view-exchange human line "a view")))
              (is (hash-table-p (value-of answer))
                  "the view is answered with a result: ~S" (plain answer))))
          (is (equal (list "waiting" nil) (wake-state delivery))
              "the waiting wake was seen")
          (is (null (pomo:query "select 1 from acknowledgements where delivery = $1"
                                delivery :single))
              "the delivery was acknowledged")
          (is (= requests-before (pomo:query "select count(*) from requests" :single))
              "a view wrote a requests row"))))))

;;;; VT-2: order, the human split by sender project, counts, oldest and wake.

(test queues-lines-order-by-project-then-name-and-split-the-human-by-sender-project
  ;; A wrong implementation that orders by address text only, gives the human one line,
  ;; counts across sender projects, or words a missing wake as null fails.
  (with-mail (broker directory
              (zed z "zed" :project "a")
              (aaa-client aaa "aaa" :project "b")
              (bbb-client bbb "bbb" :project "b"))
    (with-owner-client (human :human directory)
      (human-post human z "for zed")
      (human-post human aaa "for aaa one")
      (human-post human aaa "for aaa two")
      (human-post human bbb "for bbb")
      (posted zed "human" "from zed one")
      (posted zed "human" "from zed two")
      (posted aaa-client "human" "from aaa")
      (let ((value (view-value human "queues" '() "queues order")))
        (is (= 1 (pending-count (launch-id-text z))))
        (is (= 2 (pending-count (launch-id-text aaa))))
        (is (= 1 (pending-count (launch-id-text bbb))))
        (is (= 2 (human-project-pending-count "a")))
        (is (= 1 (human-project-pending-count "b")))
        (is (equal
             (list (list "human" "a" (human-project-pending-count "a")
                         (pending-oldest-at "human" "a") "quiet")
                   (list (launch-id-text z) "a" (pending-count (launch-id-text z))
                         (pending-oldest-at (launch-id-text z)) "waiting")
                   (list (launch-id-text aaa) "b" (pending-count (launch-id-text aaa))
                         (pending-oldest-at (launch-id-text aaa)) "waiting")
                   (list (launch-id-text bbb) "b" (pending-count (launch-id-text bbb))
                         (pending-oldest-at (launch-id-text bbb)) "waiting")
                   (list "human" "b" (human-project-pending-count "b")
                         (pending-oldest-at "human" "b") "quiet"))
             (queue-lines-summary value))
            "the lines by project, then name, with counts, oldest and wake")
        (is (null (items-of (get-field value "deliveries"))))
        (is (eql 0 (get-field value "stranded")))
        (is (null (items-of (get-field value "strandings"))))
        (is (null (get-field value "more")))))))

;;;; VT-2: --project (the request field `project`), RV-037 F-4.

(test queues-project-filters-and-counts-by-recipient-and-sender-project
  ;; A wrong implementation that filters only by the recipient's project, counts all
  ;; three deliveries under any project, or shows both human lines under every project fails.
  (with-mail (broker directory
              (launch-a a "alpha" :project "A")
              (launch-b b "bravo" :project "B")
              (launch-c c "charlie" :project "C"))
    (with-owner-client (human :human directory)
      (let* ((ab (posted launch-a b "A to B"))
             (cb (posted launch-c b "C to B"))
             (bb (posted launch-b b "B to B"))
             (ab-at (message-sent-at (get-field ab "message")))
             (cb-at (message-sent-at (get-field cb "message")))
             (bb-at (message-sent-at (get-field bb "message")))
             (b-oldest (first (sort (list ab-at cb-at bb-at) #'string<))))
        (flet ((lines (project)
                 (queue-lines-summary
                  (view-value human "queues" (list "project" project)
                              (format nil "queues project ~A" project)))))
          (is (equal (list (list (launch-id-text b) "B" 1 ab-at "waiting"))
                     (lines "A"))
              "project A keeps only A->B on B's line")
          (is (equal (list (list (launch-id-text b) "B" 3 b-oldest "waiting"))
                     (lines "B"))
              "project B counts all three deliveries to B")
          (is (equal (list (list (launch-id-text b) "B" 1 cb-at "waiting"))
                     (lines "C"))
              "project C keeps only C->B on B's line")
          (let* ((ah (posted launch-a "human" "A to human"))
                 (bh (posted launch-b "human" "B to human"))
                 (ah-at (message-sent-at (get-field ah "message")))
                 (bh-at (message-sent-at (get-field bh "message"))))
            (is (equal (list (list "human" "A" 1 ah-at "quiet")
                             (list (launch-id-text b) "B" 1 ab-at "waiting"))
                       (lines "A"))
                "project A shows only A's mail on the human line, counted once")
            (is (equal (list (list (launch-id-text b) "B" 3 b-oldest "waiting")
                             (list "human" "B" 1 bh-at "quiet"))
                       (lines "B"))
                "project B shows only B's mail on the human line, counted once")))))))

(test queues-counts-a-stranded-notice-to-human-under-the-retired-launch-project
  ;; A wrong implementation that drops the notice from the human line, calls its
  ;; wake null, or omits the stranding object fails.
  (with-broker (broker directory log)
    (with-ending-launches (broker directory end (x "worker" :project "P"))
    (with-owner-client (human :human directory)
      (let* ((text "please handle")
             (sent (human-post human x text))
             (original-message (get-field sent "message"))
             (original-delivery (get-field sent "delivery"))
             (bytes (length (sb-ext:string-to-octets text :external-format :utf-8))))
        (retire broker end x)
        (let ((value (view-value human "queues" '() "queues with notice")))
          (is (= 1 (pending-count "human")))
          (is (equal (list (list "human" "P" 1 (pending-oldest-at "human") "quiet"))
                     (queue-lines-summary value))
              "the notice counts on the human line under the retired launch's project")
          (is (eql 1 (get-field value "stranded")))
          (is (null (items-of (get-field value "strandings")))
              "without stranded, the stranding objects are absent"))
        (let* ((value (view-value human "queues" (list "stranded" t) "queues stranded"))
               (strandings (items-of (get-field value "strandings")))
               (entry (first strandings)))
          (is (eql 1 (get-field value "stranded")))
          (is (= 1 (length strandings)))
          (is (hash-table-p entry))
          (when entry
            (is (equal "message" (get-field entry "kind")))
            (is (equal original-message (get-field entry "message")))
            (is (equal original-delivery (get-field entry "delivery")))
            (is (equal "human" (get-field entry "from")))
            (is (equal (launch-id-text x) (get-field entry "to")))
            (is (equal "P" (get-field entry "to_project")))
            (is (eq t (get-field entry "to_retired")))
            (is (equal "stranded" (get-field entry "state")))
            (is (equal text (get-field entry "text")))
            (is (eql bytes (get-field entry "bytes"))))))))))

(test queues-with-a-name-shows-pending-deliveries-with-wake-and-human
  ;; A wrong implementation that ignores the name, returns the wrong order, omits each
  ;; object's wake, or returns deliveries for an unnamed queues request fails.
  (with-mail (broker directory (worker w "worker" :project "postal"))
    (with-owner-client (human :human directory)
      (let* ((first (human-post human w "first"))
             (second (human-post human w "second" "quiet" t))
             (to-human (posted worker "human" "reply from worker"))
             (named (view-value human "queues" (list "name" "worker")
                                "queues worker"))
             (unnamed (view-value human "queues" '() "queues no name"))
             (human-view (view-value human "queues" (list "name" "human")
                                     "queues human")))
        (is (null (items-of (get-field named "queues"))))
        (is (null (items-of (get-field unnamed "deliveries")))
            "queues without a name has no deliveries")
        (is (= 2 (length (items-of (get-field unnamed "queues")))))
        (let ((deliveries (items-of (get-field named "deliveries"))))
          (is (= 2 (length deliveries)))
          (is (equal (list (get-field first "delivery") (get-field second "delivery"))
                     (mapcar (lambda (entry) (get-field entry "delivery"))
                             deliveries))
              "oldest first")
          (is (equal (list "first" "second")
                     (mapcar (lambda (entry) (get-field entry "text"))
                             deliveries)))
          (is (equal (list "waiting" "quiet")
                     (mapcar (lambda (entry) (get-field entry "wake"))
                             deliveries))
              "each delivery has its own wake"))
        (let* ((deliveries (items-of (get-field human-view "deliveries")))
               (entry (first deliveries)))
          (is (= 1 (length deliveries)))
          (is (hash-table-p entry))
          (when entry
            (is (equal "human" (get-field entry "to")))
            (is (equal (launch-id-text w) (get-field entry "from")))
            (is (equal "postal" (get-field entry "from_project")))
            (is (equal (get-field to-human "message") (get-field entry "message")))
            (is (equal "reply from worker" (get-field entry "text")))
            (is (equal "quiet" (get-field entry "wake")))))))))

;;;; VT-3: thread text, full, limit, fitting, names and history.

(test thread-cuts-text-to-200-code-points-unless-full
  ;; A wrong implementation that cuts by UTF-8 bytes or UTF-16 code units, or computes
  ;; bytes from string length, fails: the body is 250 code points but 800 bytes.
  (with-mail (broker directory (worker w "worker"))
    (with-owner-client (human :human directory)
      (let* ((body (concatenate 'string
                                (make-string 100 :initial-element (code-char #xE9))
                                (make-string 150 :initial-element (code-char #x1F600))))
             (preview (concatenate 'string
                                   (make-string 100 :initial-element (code-char #xE9))
                                   (make-string 100 :initial-element (code-char #x1F600))))
             (sent (human-post human w body))
             (bytes (length (sb-ext:string-to-octets body :external-format :utf-8)))
             (cut (view-value human "thread" (list "address" "worker")
                              "thread preview"))
             (whole (view-value human "thread" (list "address" "worker" "full" t)
                                "thread full")))
        (is (= 250 (length body)))
        (is (= 800 bytes))
        (let ((entry (first (view-entries cut))))
          (is (equal "worker" (get-field cut "address")))
          (is (null (get-field cut "more")))
          (is (= 1 (length (view-entries cut))))
          (is (equal (get-field sent "message") (get-field entry "message")))
          (is (equal (get-field sent "delivery") (get-field entry "delivery")))
          (is (equal "human" (get-field entry "from")))
          (is (equal (launch-id-text w) (get-field entry "to")))
          (is (equal preview (get-field entry "text")))
          (is (eql bytes (get-field entry "bytes"))))
        (let ((entry (first (view-entries whole))))
          (is (equal body (get-field entry "text")))
          (is (eql bytes (get-field entry "bytes"))))))))

(test thread-fits-large-full-bodies-keeping-the-newest-with-more
  ;; A wrong implementation that ignores the 960 KiB line limit, drops the newest entries
  ;; instead of the oldest, or ignores full fails.
  (with-mail (broker directory (worker w "worker"))
    (with-owner-client (human :human directory)
      (let* ((bodies (loop for number from 1 to 16
                           for prefix = (format nil "body ~D:" number)
                           collect (concatenate 'string prefix
                                                (make-string (- 65536 (length prefix))
                                                             :initial-element #\x))))
             (sent (loop for body in bodies
                         collect (human-post human w body)))
             (raw (raw-view-line human "thread"
                                 (list "address" "worker" "full" t)
                                 "large thread"))
             (answer (com.inuoe.jzon:parse raw))
             (value (value-of answer))
             (entries (items-of (get-field value "entries")))
             (kept (length entries)))
        (is (hash-table-p value) "the large thread is answered: ~S" (plain answer))
        (when (hash-table-p value)
          (is (<= (length (sb-ext:string-to-octets raw :external-format :utf-8))
                  983040)
              "the answer line is at most 960 KiB")
          (is (eq t (get-field value "more")))
          (is (plusp kept))
          (is (< kept 16) "the oldest bodies are dropped")
          (is (equal (last (mapcar (lambda (result) (get-field result "message"))
                                   sent)
                           kept)
                     (mapcar (lambda (entry) (get-field entry "message")) entries))
              "the newest entries are kept, oldest first")
          (is (equal (last bodies kept)
                     (mapcar (lambda (entry) (get-field entry "text")) entries)))
          (dolist (entry entries)
            (is (eql 65536 (get-field entry "bytes")))))))))

(test thread-limit-keeps-the-last-entries-oldest-first-with-more
  ;; A wrong implementation that takes the oldest entries, returns them newest-first, or
  ;; sets more when nothing older exists fails.
  (with-mail (broker directory (worker w "worker"))
    (with-owner-client (human :human directory)
      (let* ((sent (loop for text in '("one" "two" "three")
                         collect (human-post human w text)))
             (value (view-value human "thread"
                                (list "address" "worker" "limit" 2)
                                "thread limit 2"))
             (entries (view-entries value)))
        (is (equal '("two" "three")
                   (mapcar (lambda (entry) (get-field entry "text")) entries)))
        (is (equal (mapcar (lambda (result) (get-field result "delivery"))
                           (rest sent))
                   (mapcar (lambda (entry) (get-field entry "delivery")) entries))
            "the last two exchanges, oldest first")
        (is (eq t (get-field value "more")))
        (let* ((all (view-value human "thread"
                                (list "address" "worker" "limit" 3)
                                "thread limit 3"))
               (all-entries (view-entries all)))
          (is (= 3 (length all-entries)))
          (is (null (get-field all "more")) "no older entry was left out"))))))

(test thread-of-a-reused-name-shows-only-the-new-launch-and-old-id-keeps-history
  ;; A wrong implementation that resolves a name to a retired launch, mixes the old
  ;; mail into the new name's thread, or loses the notice's about/retired fields fails.
  (with-broker (broker directory log)
    (with-ending-launches (broker directory end (old "rev" :project "old-project"))
    (with-client (old-client (socket-path old directory))
      (is (greeted-p old-client))
      (with-owner-client (human :human directory)
        (let* ((to-old (human-post human old "to the old rev"))
               (from-old (posted old-client "human" "from the old rev")))
          (retire broker end old)
          (let* ((new (make-live broker directory "rev" :project "new-project"))
                 (to-new (human-post human "rev" "to the new rev"))
                 (new-value (view-value human "thread" (list "address" "rev")
                                        "thread reused name"))
                 (new-entries (view-entries new-value))
                 (old-value (view-value human "thread"
                                        (list "address" (launch-id-text old))
                                        "thread old ID"))
                 (old-entries (view-entries old-value))
                 (human-value (view-value human "thread" (list "address" "human")
                                          "thread human notice"))
                 (notice (find "stranded-notice" (view-entries human-value)
                               :key (lambda (entry) (get-field entry "kind"))
                               :test #'equal)))
            (is (= 1 (length new-entries))
                "thread by the reused name shows only the new launch's mail")
            (is (equal (list (get-field to-new "message"))
                       (mapcar (lambda (entry) (get-field entry "message"))
                               new-entries)))
            (is (equal (launch-id-text new)
                       (get-field (first new-entries) "to")))
            (is (equal "new-project" (get-field (first new-entries) "to_project")))
            (is (equal "to the new rev" (get-field (first new-entries) "text")))
            (is (equal (list "to the old rev" "from the old rev")
                       (mapcar (lambda (entry) (get-field entry "text"))
                               old-entries))
                "the old full ID shows the old exchange")
            (is (equal (list (get-field to-old "message")
                             (get-field from-old "message"))
                       (mapcar (lambda (entry) (get-field entry "message"))
                               old-entries))
                "the old exchange oldest first")
            (is (equal (list "stranded" "pending")
                       (mapcar (lambda (entry) (get-field entry "state"))
                               old-entries)))
            (is (hash-table-p notice) "the human's thread has the stranded notice")
            (when notice
              (is (equal (get-field to-old "message")
                         (get-field notice "about")))
              (is (equal (launch-id-text old) (get-field notice "retired")))
              (is (equal "old-project" (get-field notice "retired_project")))
              (is (equal "human" (get-field notice "to")))
              (is (eq 'null (get-field notice "from")))
              (is (eq 'null (get-field notice "text")))
              (is (eq 'null (get-field notice "bytes")))
              (is (equal "pending" (get-field notice "state")))))))))))

(test thread-human-equals-no-address-and-live-launch-named-human-is-by-id
  ;; A wrong implementation that resolves "human" to a live launch, forgets that an
  ;; absent address means human, or treats the launch named human as reserved fails.
  (with-broker (broker directory log)
    (let ((named (make-live broker directory "human" :project "launch-project"))
          (worker (make-live broker directory "worker" :project "postal")))
      (with-greeted (directory (named-client named) (worker-client worker))
        (with-owner-client (human :human directory)
          (let* ((h-to-w (human-post human worker "human to worker"))
                 (w-to-h (posted worker-client "human" "worker to human"))
                 (l-to-w (posted named-client worker "launch named human to worker"))
                 (w-to-l (posted worker-client named "worker to launch named human"))
                 (no-address (view-value human "thread" '() "thread no address"))
                 (human-address (view-value human "thread" (list "address" "human")
                                            "thread human"))
                 (named-address (view-value human "thread"
                                            (list "address" (launch-id-text named))
                                            "thread launch named human")))
            (is (equal (plain no-address) (plain human-address))
                "thread with no address equals thread human")
            (is (equal (list (get-field h-to-w "message") (get-field w-to-h "message"))
                       (mapcar (lambda (entry) (get-field entry "message"))
                               (view-entries human-address))))
            (is (equal '("human to worker" "worker to human")
                       (mapcar (lambda (entry) (get-field entry "text"))
                               (view-entries human-address)))
                "thread human shows the human's mail, not the launch named human's")
            (is (equal (list (get-field l-to-w "message") (get-field w-to-l "message"))
                       (mapcar (lambda (entry) (get-field entry "message"))
                               (view-entries named-address))))
            (is (equal '("launch named human to worker" "worker to launch named human")
                       (mapcar (lambda (entry) (get-field entry "text"))
                               (view-entries named-address)))
                "the launch named human is reached by its full ID")))))))

(test queues-human-shows-the-stranded-notice-after-name-reuse
  ;; A wrong implementation that shows the new holder's project or ID on the notice, or
  ;; drops the notice from queues human after reuse, fails.
  (with-broker (broker directory log)
    (with-ending-launches (broker directory end (old "rev" :project "old-project"))
    (with-owner-client (human :human directory)
      (let ((sent (human-post human old "old letter")))
        (retire broker end old)
        (let ((new (make-live broker directory "rev" :project "new-project")))
          (is (not (equal (launch-id-text old) (launch-id-text new))))
          (let* ((value (view-value human "queues" (list "name" "human")
                                    "queues human notice"))
                 (deliveries (items-of (get-field value "deliveries")))
                 (notice (first deliveries)))
            (is (= 1 (length deliveries)))
            (is (hash-table-p notice))
            (when notice
              (is (equal "stranded-notice" (get-field notice "kind")))
              (is (equal (get-field sent "message") (get-field notice "about")))
              (is (equal (launch-id-text old) (get-field notice "retired")))
              (is (equal "old-project" (get-field notice "retired_project")))
              (is (equal "human" (get-field notice "to")))
              (is (equal "quiet" (get-field notice "wake")))
              (is (eq nil (get-field notice "from_retired")))
              (is (eq nil (get-field notice "to_retired")))))))))))

(test view-refusals-name-the-cause-and-keep-the-human-connection
  ;; A wrong implementation that closes the connection, picks one of two holders, or
  ;; uses no-such-name for a never-registered launch ID fails.
  (with-broker (broker directory log)
    (with-ending-launches (broker directory end
                         (twin-postal "twin" :project "postal")
                         (twin-other "twin" :project "other"))
    (let ((ghost (parse-launch-id "ghost@1-2" directory)))
      (with-owner-client (human :human directory)
        (dolist (line (list (request-line "thread" (list "address" "nobody"))
                            (request-line "queues" (list "name" "nobody"))))
          (let ((message (check-view-refusal human line "no-such-name")))
            (is (equal "no live launch has the name nobody" message))))
        (dolist (line (list (request-line "thread" (list "address" "twin"))
                            (request-line "queues" (list "name" "twin"))))
          (let ((message (check-view-refusal human line "ambiguous-name")))
            (is (search (launch-id-text twin-postal) message))
            (is (search (launch-id-text twin-other) message))))
        (dolist (line (list (request-line "thread"
                                          (list "address" (launch-id-text ghost)))
                            (request-line "queues"
                                          (list "name" (launch-id-text ghost)))))
          (let ((message (check-view-refusal human line "no-such-launch")))
            (is (equal (format nil "no launch was ever registered with the ID ~A"
                               (launch-id-text ghost))
                       message)))))))))

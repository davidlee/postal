(in-package #:postal-broker/tests)
(in-suite :wakes)

;;;; Which mail wakes, what seeing it does, and the check's hints and their results, over real
;;;; launch sockets and a database.

;;; What is stored

(defun wake-versions ()
  "Every row of wakes with the xmin of the transaction that wrote it, in delivery order: the xmin,
and then the columns that WAKE-ROWS gives. Times are text."
  (pomo:query "select xmin::text, delivery::text, status, attempts, hint::text, seen_at::text
               from wakes order by delivery"))

(defun delivery-id-of (message)
  "The ID of the only delivery of MESSAGE, as text."
  (pomo:query "select id::text from deliveries where message = $1" (or-null message) :single))

(defun wake-state (delivery)
  "The status of the wake of DELIVERY, and whether it has been seen. NIL for no wake."
  (let ((row (wake-row delivery)))
    (and row (list (getf row :status) (and (getf row :seen-at) t)))))

(defun launch-xmin (launch)
  "The xmin of the transaction that last wrote the row of LAUNCH, as text."
  (pomo:query "select xmin::text from launches where id = $1" (id-text launch) :single))

(defun launch-sends (launch)
  "The sends of the current turn in the row of LAUNCH."
  (pomo:query "select sends from launches where id = $1" (id-text launch) :single))

(defun launch-snapshot (launch)
  "Every column of the row of LAUNCH and its xmin, as text."
  (pomo:query "select xmin::text || ' ' || row_to_json(l)::text
               from launches l where l.id = $1"
              (id-text launch) :single))

;;; Helpers for the hints. Time passes only in the database.

(defun delivered (client to text)
  "Send the message TEXT to the launch TO, and return the ID of its delivery."
  (get-field (posted client to text) "delivery"))

(defun hint-of (delivery)
  "The ID of the last hint that covered DELIVERY."
  (or (getf (wake-row delivery) :hint)
      (error "No hint has covered ~A." delivery)))

(defun read-wake (client)
  "The hint's ID and the conversation, or NIL without one, of the wake that is the next line of
CLIENT."
  (let* ((line (next-received client))
         (wake (and (stringp line) (com.inuoe.jzon:parse line))))
    (unless (equal "wake" (get-field wake "type"))
      (error "This is no wake: ~S" line))
    (values (get-field wake "id") (get-field wake "conversation"))))

(defun no-wake-came (client)
  "Check that nothing has been sent to CLIENT: the answer to a request comes next, after all that
was posted or sent before. By then the broker is also done with the earlier lines of CLIENT."
  (let ((line (request-line "list-agents" '())))
    (is (equal (line-id line) (get-field (exchange client line) "id"))
        "something else came first")))

(defun wake-result-line (id outcome &optional reason)
  (request-line "result"
                (list "value" (apply #'object-of "outcome" outcome
                                     (and reason (list "reason" reason))))
                :id id))

(defun wake-error-line (id code message)
  (request-line "error" (list "code" code "message" message) :id id))

(defun age-hint (id seconds)
  "Move the times of the hint ID back by SECONDS."
  (pomo:execute "update hints set started_at = started_at - $2::int * interval '1 second',
                                  ended_at = ended_at - $2::int * interval '1 second'
                 where id = $1"
                id seconds))

(defun check-ended (hint outcome reason)
  "Wait until HINT has ended, and check its OUTCOME and REASON."
  (wait-until (lambda () (getf (hint-row hint) :outcome)))
  (is (equal (list outcome reason)
             (list (getf (hint-row hint) :outcome) (getf (hint-row hint) :reason)))))

(defun finish-hint (client hint outcome &optional reason)
  "Send the result of HINT from CLIENT, and wait until it is stored."
  (send-line client (wake-result-line hint outcome reason))
  (check-ended hint outcome reason))

(defun check-ended-uncertain (hint delivery word)
  "Check that HINT and the wake of DELIVERY are uncertain, for the broker's own reason with WORD:
`connection` when nobody carried the hint any more, `30 s` when its time was over, `retired`."
  (let ((row (hint-row hint)))
    (is (equal "uncertain" (getf row :outcome)) "the hint: ~S" row)
    (is (search word (getf row :reason)) "its reason: ~S" row))
  (is (equal '("uncertain" nil) (wake-state delivery)) "the wake of ~A" delivery))

(defun check-changes-nothing (label work)
  "Check that WORK changes no row of hints, of wakes or of the mailbox, and no launch."
  (flet ((rows ()
           (list (hint-rows) (wake-versions) (mailbox-content)
                 (pomo:query "select xmin::text, id from launches order by id"))))
    (let ((before (rows)))
      (funcall work)
      (is (equal before (rows)) "~A changed a row" label))))

(defun backend-state (broker)
  "What PostgreSQL says about the broker's connection: `idle` when no transaction is open."
  (pomo:query "select state from pg_stat_activity where pid = $1" (broker-backend broker) :single))

(defun check-nothing-is-held (broker)
  "Check that the broker has no open transaction and that nobody has the state lock."
  (is (null (sb-thread:mutex-owner (postal-broker/broker::broker-lock broker))))
  (is (equal "idle" (backend-state broker))))

(defun await-disconnected (launch)
  "Wait until no thread serves a connection of LAUNCH."
  (wait-until (lambda () (null (threads-of (id-text launch) "connection")))))

(defun fill-socket (broker launch)
  "Write to the only connection of LAUNCH until its socket takes no more, while its thread waits.
Its client does not read, so the thread cannot send the next line."
  (let ((socket (postal-broker/socket-server::connection-socket
                 (first (connections (server broker) launch))))
        (chunk (make-array 65536 :element-type '(unsigned-byte 8) :initial-element 65)))
    (wait-until (lambda ()
                  (blocked-in-p (first (threads-of (id-text launch) "connection")) :poll)))
    (loop while (sb-bsd-sockets:socket-send socket chunk nil :nosignal t :dontwait t))))

(defun call-seeing (concerned work)
  "Call WORK, and check that it sees the wakes of the deliveries CONCERNED and no other: each has a
time of seeing and, if it was waiting, the status unneeded; no other row of wakes changes."
  (let ((before (wake-versions)))
    (dolist (delivery concerned)
      (is (find delivery before :key #'second :test #'equal) "~A has no wake" delivery))
    (funcall work)
    (let ((after (wake-versions)))
      (dolist (row before)
        (destructuring-bind (xmin delivery status attempts hint seen-at) row
          (declare (ignore xmin seen-at))
          (let ((now (find delivery after :key #'second :test #'equal)))
            (if (member delivery concerned :test #'equal)
                (progn
                  (is (equal (list delivery (if (equal status "waiting") "unneeded" status)
                                   attempts hint)
                             (subseq now 1 5))
                      "the wake of ~A" delivery)
                  (is (stringp (sixth now)) "~A has no time of seeing" delivery))
                (is (equal row now) "the wake of ~A changed" delivery))))))))

(defun check-inbox-writes-nothing (client log count)
  "Check that an inbox of CLIENT that shows COUNT entries changes no row of the mailbox, wakes
included, and logs no fact. LOG is the broker's notes."
  (let ((wakes (wake-versions))
        (content (mailbox-content)))
    (setf (car log) '())
    (is (= count (length (inbox-entries client))) "the entries of the inbox")
    (is (equal wakes (wake-versions)) "the inbox wrote a wake")
    (is (equal content (mailbox-content)) "the inbox wrote a row")
    (is (null (car log)) "the inbox logged a fact: ~S" (car log))))

(defun check-refusal-sees-nothing (client line code)
  "Check that LINE gets the error CODE and leaves every row of wakes as it was."
  (let ((wakes (wake-versions))
        (answer (exchange client line)))
    (is (refusal-p answer code (line-id line)) "~A: ~S" code (plain answer))
    (is (equal wakes (wake-versions)) "~A: a wake changed" code)))

;;; Each delivery has its wake

(test each-delivery-over-a-socket-has-its-wake
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (let* ((s1 (posted alice b "one"))
           (s2 (posted alice b "two" "quiet" t))
           (d1 (get-field s1 "delivery"))
           (d2 (get-field s2 "delivery"))
           (r1 (value-of (ask bob "reply" "delivery" d1 "text" "first to one")))
           (r2 (value-of (ask bob "reply" "delivery" d2 "text" "first to two")))
           (r3 (value-of (ask bob "reply" "delivery" d1 "text" "second to one")))
           (e1 (delivery-id-of (get-field r1 "message")))
           (e2 (delivery-id-of (get-field r2 "message")))
           (e3 (delivery-id-of (get-field r3 "message")))
           (r4 (value-of (ask alice "reply" "delivery" e1 "text" "to a reply")))
           (e4 (delivery-id-of (get-field r4 "message"))))
      (is (equal '("waiting" "quiet" "waiting" "waiting" "quiet" "quiet")
                 (mapcar (lambda (result) (get-field result "wake")) (list s1 s2 r1 r2 r3 r4))))
      (flet ((status-of (client result)
               (plain (value-of (ask client "status" "message" (get-field result "message"))))))
        (is (equal (status-plain b "acknowledged" "unneeded" (get-field s1 "message"))
                   (status-of alice s1)))
        (is (equal (status-plain b "acknowledged" "quiet" (get-field s2 "message"))
                   (status-of alice s2)))
        (is (equal (status-plain a "acknowledged" "unneeded" (get-field r1 "message"))
                   (status-of bob r1)))
        (is (equal (status-plain a "pending" "waiting" (get-field r2 "message"))
                   (status-of bob r2)))
        (is (equal (status-plain a "pending" "quiet" (get-field r3 "message"))
                   (status-of bob r3)))
        (is (equal (status-plain b "pending" "quiet" (get-field r4 "message"))
                   (status-of alice r4))))
      (is (equal (sort (list (list d1 :null) (list d2 :null) (list e1 d1) (list e2 d2)
                             (list e3 d1) (list e4 e1))
                       #'string< :key #'first)
                 (pomo:query "select id::text, reply_to::text from deliveries order by id")))
      (is (equal (sort (list (list d1 "unneeded") (list e1 "unneeded") (list e2 "waiting"))
                       #'string< :key #'first)
                 (mapcar (lambda (row) (list (first row) (second row))) (wake-rows)))
          "a row for each delivery that wakes, and for no other"))))

;;; A retry

(test a-lost-answer-and-a-retry-leave-one-wake
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (is (hash-table-p (value-of (exchange alice (turn-line "conv" "turn-1"))))
        "the turn report is accepted")
    (let* ((id (next-request-id))
           (line (request-line "send" (send-fields b "the answer is lost") :id id)))
      (with-client (gone (socket-path a directory))
        (is (greeted-p gone))
        (send-line gone line)
        (wait-until (lambda () (stored-result a id))))
      (let ((first-result (stored-result a id))
            (xmin (launch-xmin a)))
        (is (equal "waiting" (get-field first-result "wake")))
        (is (= 1 (launch-sends a)) "the lost send counted once")
        (with-client (new (socket-path a directory))
          (is (greeted-p new))
          (is (equal (plain first-result) (plain (value-of (exchange new line))))
              "the retry has the first result, its wake included"))
        (is (= 1 (launch-sends a)) "the first retry did not count")
        (is (equal xmin (launch-xmin a)) "the first retry wrote the launch's row")
        (is (equal '(1 1 0 0 0 1) (mailbox-counts)) "one message and one delivery")
        (is (= 1 (length (wake-rows))) "and one wake")
        (is (= 1 (length (inbox-entries bob))))
        (is (equal (plain first-result) (plain (value-of (exchange alice line))))
            "once the recipient has read it, the retry still says waiting")
        (is (= 1 (launch-sends a)) "the second retry did not count")
        (is (equal xmin (launch-xmin a)) "the second retry wrote the launch's row")
        (is (equal (status-plain b "pending" "unneeded" (get-field first-result "message"))
                   (plain (value-of (ask alice "status" "message"
                                         (get-field first-result "message"))))))))))

;;; Seeing

(test mail-that-is-seen-first-is-unneeded
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice")) (b (make-live broker directory "bob"))
          (c (make-live broker directory "carol")) (d (make-live broker directory "dave"))
          (e (make-live broker directory "erin")) (f (make-live broker directory "frank")))
      (with-greeted (directory (alice a) (bob b) (carol c) (dave d) (erin e) (frank f))
        (flet ((sent (to text &rest more)
                 (get-field (apply #'posted alice to text more) "delivery")))
          ;; Each of an inbox, an ack and a reply sees its own deliveries and no others.
          (let* ((b1 (sent b "b1")) (b2 (sent b "b2")) (bx (sent b "bx"))
                 (c1 (sent c "c1")) (c2 (sent c "c2")) (c3 (sent c "c3"))
                 (d1 (sent d "d1")) (d2 (sent d "d2")))
            (declare (ignorable c3 d2))
            (pomo:execute "insert into acknowledgements (delivery) values ($1)" bx)
            (call-seeing (list b1 b2)
                         (lambda () (is (equal (list b1 b2) (entry-ids (inbox-entries bob))))))
            (call-seeing (list c1)
                         (lambda ()
                           (is (accepted-p carol (request-line "ack" (list "deliveries"
                                                                           (vector c1)))))))
            (call-seeing (list d1)
                         (lambda ()
                           (is (accepted-p dave (request-line "reply" (list "delivery" d1
                                                                           "text" "re"))))))
            ;; A refusal sees nothing.
            (check-refusal-sees-nothing carol (request-line "ack" (list "deliveries"
                                                                       (vector c2 b1)))
                                        "not-yours")
            (is (equal '("waiting" nil) (wake-state c2)))
          ;; An inbox with nothing unseen writes nothing.
          (check-inbox-writes-nothing bob log 2)
          (posted alice e "quiet only" "quiet" t)
          (check-inbox-writes-nothing erin log 1)
          (let ((old (posted alice f "from before migration 0003")))
            (pomo:execute "delete from wakes where delivery = $1" (get-field old "delivery"))
            (is (equal (status-plain f "pending" "quiet" (get-field old "message"))
                       (plain (value-of (ask alice "status" "message" (get-field old "message"))))))
            (check-inbox-writes-nothing frank log 1))
          ;; A reply to a retired sender is refused, and sees nothing.
          (with-ending-launches (broker directory end (g "gus"))
            (with-greeted (directory (gus g))
              (let ((from-gus (get-field (posted gus f "gus is leaving") "delivery")))
                (retire broker end g)
                (check-refusal-sees-nothing frank (reply-line from-gus) "sender-retired")
                (is (equal '("waiting" nil) (wake-state from-gus))))))
          ;; A wake that has a result keeps it when its mail is seen.
          (let ((h1 (sent b "h1")) (h2 (sent b "h2")) (h3 (sent b "h3")))
            (loop for delivery in (list h1 h2 h3)
                  for status in '("requested" "failed" "uncertain")
                  do (pomo:execute "update wakes set status = $2 where delivery = $1"
                                   delivery status))
            (call-seeing (list h1 h2 h3)
                         (lambda ()
                           (is (equal (list b1 b2 h1 h2 h3) (entry-ids (inbox-entries bob))))))
            (is (equal '(("requested" t) ("failed" t) ("uncertain" t))
                       (mapcar #'wake-state (list h1 h2 h3)))))))))
      ;; A report-notice sees only open wakes of its own launch, once, and only in its own run.
      (let ((g (make-live broker directory "gina"))
            (h (make-live broker directory "henry")))
        (with-greeted (directory (gina g) (henry h))
          (flet ((gina-sent (to text &rest more)
                   (get-field (apply #'posted gina to text more) "delivery"))
                 (henry-sent (to text &rest more)
                   (get-field (apply #'posted henry to text more) "delivery")))
            (let* ((w1 (henry-sent g "w1"))
                   (w2 (henry-sent g "w2"))
                   (w3 (henry-sent g "w3"))
                   (quiet (henry-sent g "quiet" "quiet" t))
                   (other (gina-sent h "other"))
                   (unknown (test-uuid 7777))
                   (line (notice-line (list w1 w2 other quiet unknown))))
              (call-seeing
               (list w1 w2)
               (lambda ()
                 (let ((value (value-of (exchange gina line))))
                   (is (equal '() (plain value)) "the notice's answer is an empty object")
                   (is (equal '("waiting" nil) (wake-state w3)) "the third wake waits")
                   (is (null (wake-state quiet)) "a quiet delivery has no wake")
                   (is (null (wake-state unknown)) "an unknown ID has no wake")
                   (is (equal '("waiting" nil) (wake-state other))
                       "the other launch's wake waits"))))
              (let ((wakes (wake-versions))
                    (content (mailbox-content)))
                (setf (car log) '())
                (let ((value (value-of (exchange gina line))))
                  (is (equal '() (plain value)) "the repeat is answered the same"))
                (is (equal wakes (wake-versions)) "the repeat wrote a wake")
                (is (equal content (mailbox-content)) "the repeat wrote a row")
                (is (null (car log)) "the repeat logged a fact: ~S" (car log)))
              (pomo:execute "update wakes set status = 'requested' where delivery = $1" w3)
              (call-seeing
               (list w3)
               (lambda ()
                 (let ((value (value-of (exchange gina (notice-line (list w3))))))
                   (is (equal '() (plain value)) "the notice's answer is an empty object")
                   (is (equal '("requested" t) (wake-state w3))
                       "a requested wake keeps its status when seen"))))
              (register directory "gina" :run *new-run*)
              (check-launches broker)
              (let* ((w4 (henry-sent g "after the new run"))
                     (wakes (wake-versions))
                     (content (mailbox-content))
                     (notice (notice-line (list w4))))
                (setf (car log) '())
                (is (refusal-p (exchange gina notice) "old-run" (line-id notice))
                    "a notice of an earlier run changes nothing")
                (is (equal wakes (wake-versions)) "old-run wrote a wake")
                (is (equal content (mailbox-content)) "old-run wrote a row")
                (is (null (car log)) "old-run logged a fact: ~S" (car log))
                (is (equal '("waiting" nil) (wake-state w4))
                    "old-run leaves the waiting wake unseen"))))))))

;;; What an inbox did not show

(defun insert-pending-letters (sender recipient count)
  "Insert COUNT letters from the launch SENDER to RECIPIENT, each with a wake, with SQL of the
test's own. Letter N has the delivery (TEST-UUID N), and is sent N seconds after the one before."
  (pomo:execute "with letters as
                   (select n, ('00000000-0000-4000-8000-' || lpad((n + 1000)::text, 12, '0'))::uuid
                                as message,
                             ('00000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
                                as delivery
                    from generate_series(1, $3::int) n),
                 sent as
                   (insert into messages (id, kind, sender, text, sent_at)
                    select message, 'message', $1::text, 'letter ' || n,
                           timestamptz '2026-12-20 09:00:00+00' + n * interval '1 second'
                    from letters)
                 insert into deliveries (id, message, recipient)
                 select delivery, message, $2::text from letters"
                sender recipient count)
  (pomo:execute "insert into wakes (delivery) select id from deliveries where recipient = $1"
                recipient))

(test mail-that-an-inbox-did-not-show-keeps-its-wake
  (with-mail (broker directory (alice a "alice") (bob b "bob") (carol c "carol"))
    ;; The 51st letter is left out of the answer.
    (insert-pending-letters (id-text a) (id-text b) 51)
    (let* ((value (value-of (ask bob "inbox")))
           (entries (items-of (get-field value "deliveries"))))
      (is (= 50 (length entries)))
      (is (eq t (get-field value "more")))
      (is (equal (loop for number from 1 to 50 collect (test-uuid number)) (entry-ids entries)))
      (is (equal (append (loop repeat 50 collect '("unneeded" t)) '(("waiting" nil)))
                 (mapcar (lambda (row) (wake-state (first row))) (wake-rows)))
          "exactly the 50 that it showed are seen"))
    ;; A letter that arrives while the inbox is read is not in the answer.
    (let ((reading-line (request-line "inbox" '()))
          (sending-line (request-line "send" (send-fields c "while you read")))
          (inbox nil) (sent nil))
      (with-held-call (reading 'read-inbox)
        (send-line carol reading-line)
        (await-held reading)
        (send-line alice sending-line)
        (await-at-state-lock broker)
        (release reading)
        (setf inbox (value-of (answer-of carol))
              sent (value-of (answer-of alice))))
      (is (equal '(nil nil) (list (items-of (get-field inbox "deliveries"))
                                  (get-field inbox "more"))))
      (is (equal "waiting" (get-field sent "wake")))
      (is (equal '("waiting" nil) (wake-state (get-field sent "delivery")))
          "the wake of the letter that the answer lacks is waiting and unseen")
      (is (equal (list (get-field sent "delivery")) (entry-ids (inbox-entries carol)))
          "the next inbox shows it"))))

;;; Retirement

(test a-stranded-notice-wakes-the-sender
  (with-mail (broker directory (alice a "alice"))
    (with-ending-launches (broker directory end (b "bob"))
      (with-greeted (directory (bob b))
        (let* ((ping (posted bob a "ping"))
               (reply (value-of (ask alice "reply" "delivery" (get-field ping "delivery")
                                                  "text" "pong")))
               (normal (posted alice b "a normal message"))
               (quiet (posted alice b "a quiet message" "quiet" t))
               (bobs (list (delivery-id-of (get-field reply "message"))
                           (get-field normal "delivery")))
               (before (wake-versions)))
          (is (equal "waiting" (get-field reply "wake")))
          (is (equal "quiet" (get-field quiet "wake")))
          (retire broker end b)
          (let* ((notices (pomo:query "select d.id::text, m.notice_of::text, d.recipient
                                       from deliveries d join messages m on m.id = d.message
                                       where m.kind = 'stranded-notice' order by m.notice_of"))
                 (about (lambda (message) (find message notices :key #'second :test #'equal)))
                 (notice-of-reply (funcall about (get-field reply "message")))
                 (notice-of-normal (funcall about (get-field normal "message")))
                 (notice-of-quiet (funcall about (get-field quiet "message")))
                 (woken (list (first notice-of-normal) (first notice-of-quiet)))
                 (after (wake-versions)))
            (is (= 3 (length notices)) "a notice for each stranded delivery")
            (is (every (lambda (notice) (equal (id-text a) (third notice))) notices))
            (is (null (wake-row (first notice-of-reply))) "no wake for a notice about a reply")
            (is (equal '("waiting" nil) (wake-state (first notice-of-normal))))
            (is (equal '("waiting" nil) (wake-state (first notice-of-quiet)))
                "a quiet message wakes its sender when it strands")
            (is (equal '(("unneeded" nil) ("unneeded" nil)) (mapcar #'wake-state bobs))
                "the wakes of the retired launch are unneeded, and were not seen")
            (is (equal (remove-if (lambda (row) (member (second row) bobs :test #'equal)) before)
                       (remove-if (lambda (row)
                                    (member (second row) (append bobs woken) :test #'equal))
                                  after))
                "no other wake changed")
            (let ((xmin (pomo:query "select xmin::text from launches where id = $1" (id-text b)
                                    :single)))
              (is (equal (make-list 8 :initial-element xmin)
                         (append (list xmin)
                                 (pomo:query "select xmin::text from strandings" :column)
                                 (loop for row in after
                                       when (member (second row) (append bobs woken)
                                                    :test #'equal)
                                         collect (first row))))
                  "the retirement, the strandings and the wakes are one transaction")))
          (let ((wakes (wake-versions))
                (content (mailbox-content)))
            (check-launches broker)
            (is (equal wakes (wake-versions)) "a second check changes no wake")
            (is (equal content (mailbox-content)))))))))

;;; The log

(defparameter *refused-text* "quokka wake-log-marker-5b1d ocelot"
  "A text that the test's own constraint refuses: the log must hold no part of it.")

(test the-log-of-a-refused-send-has-no-text
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice")) (b (make-live broker directory "bob"))
          (conditions (make-notes)))
      (with-greeted (directory (alice a))
        (pomo:execute "alter table messages
                       add constraint messages_without_marker check (text !~ 'wake-log-marker')")
        (let* ((line (request-line "send" (send-fields b *refused-text*)))
               (before (mailbox-content)))
          (setf (car log) '())
          (call-with-wrapper 'condition-text
                             (lambda (condition-text condition)
                               (note condition conditions)
                               (funcall condition-text condition))
                             (lambda ()
                               (is (refusal-p (exchange alice line) "internal" (line-id line)))))
          (is (equal before (mailbox-content)) "nothing is stored")
          (is (equal '(0 0 0 0 0 0) (mailbox-counts)))
          (let ((raw (find-if (lambda (condition) (typep condition 'cl-postgres:database-error))
                              (car conditions)))
                (lines (reverse (car log))))
            (is (typep raw 'cl-postgres:database-error) "the broker has printed no database error")
            (when raw
              (is (equal "23514" (cl-postgres:database-error-code raw)))
              (is (search "wake-log-marker"
                          (format nil "~A ~A" (princ-to-string raw)
                                  (or (cl-postgres:database-error-detail raw) "")))
                  "the control: the raw condition holds the text"))
            (dolist (fragment '("quokka" "wake-log-marker" "ocelot" "DETAIL" "insert into"))
              (is (notany (lambda (line) (search fragment line :test #'char-equal)) lines)
                  "a line of the log holds ~A: ~S" fragment lines))
            (is (= 1 (count-if (lambda (line) (logged-p line "23514")) lines))
                "one line has the code of the error: ~S" lines))
          (is (hash-table-p (value-of (exchange alice (request-line "send"
                                                                    (send-fields b "fine")))))
              "the next send on the same connection works")
          (is (equal '(1 1 0 0 0 1) (mailbox-counts))))))))

;;; Turn reports and notices

(test a-turn-report-alone-covers-nothing
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (let* ((sent (posted alice b "waiting"))
           (delivery (get-field sent "delivery"))
           (wakes (wake-versions))
           (value (value-of (exchange bob (turn-line "conv" "turn-3")))))
      (is (equal 1 (get-field value "pending")) "one pending delivery")
      (is (equal (list delivery) (items-of (get-field value "deliveries"))))
      (is (equal wakes (wake-versions)) "a turn report changes no wake")
      (is (equal '("waiting" nil) (wake-state delivery)))
      (call-seeing (list delivery)
                   (lambda ()
                     (is (equal (list delivery) (entry-ids (inbox-entries bob))))))
      (is (equal '("unneeded" t) (wake-state delivery)))
      ;; Nor does the turn that has begun hold the wake back.
      (with-client (woken (socket-path b directory))
        (is (greeted-p woken :wake "any"))
        (let ((unannounced (delivered alice b "its notice never comes")))
          (is (accepted-p bob (turn-line "conv" "turn-4")))
          (check-launches broker)
          (is (equal (hint-of unannounced) (read-wake woken))))))))

(defun insert-turn-letter (sender recipient delivery message delay)
  "Insert a pending letter with DELIVERY and MESSAGE, DELAY seconds after a fixed time."
  (pomo:execute "with m as
                   (insert into messages (id, kind, sender, text, sent_at)
                    values ($1, 'message', $2, $3,
                            timestamptz '2026-12-20 09:00:00+00'
                              + $4::int * interval '1 second')
                    returning id)
                 insert into deliveries (id, message, recipient)
                 select $5, id, $6 from m"
                message (id-text sender) (format nil "letter ~A" message)
                delay delivery (id-text recipient)))

(defun insert-turn-notice (recipient delivery message about delay)
  "Insert a pending stranded notice ABOUT for RECIPIENT, DELAY seconds after a fixed time."
  (pomo:execute "with m as
                   (insert into messages (id, kind, notice_of, sent_at)
                    values ($1, 'stranded-notice', $2,
                            timestamptz '2026-12-20 09:00:00+00'
                              + $3::int * interval '1 second')
                    returning id)
                 insert into deliveries (id, message, recipient)
                 select $4, id, $5 from m"
                message about delay delivery (id-text recipient)))

(test a-turn-report-lists-the-oldest-hundred-and-counts-all
  (with-mail (broker directory (alice a "alice") (bob b "bob") (carol c "carol"))
    (let* ((rows (loop for n from 102 downto 1
                       for delay = (if (= n 50) 42 (- 102 n))
                       collect (list (test-uuid n) (test-uuid (+ 1000 n)) delay)))
           (notice (test-uuid 2000))
           (entries (append (mapcar (lambda (row) (list (first row) (third row))) rows)
                            (list (list notice 52))))
           (ordered (mapcar #'first
                            (sort (copy-list entries)
                                  (lambda (left right)
                                    (if (= (second left) (second right))
                                        (string< (first left) (first right))
                                        (< (second left) (second right)))))))
           (expected (subseq ordered 0 100)))
      (dolist (row rows)
        (insert-turn-letter a b (first row) (second row) (third row)))
      (insert-turn-notice b notice (test-uuid 3000) (test-uuid 1001) 52)
      (insert-turn-letter a b (test-uuid 500) (test-uuid 1500) -10)
      (pomo:execute "insert into acknowledgements (delivery) values ($1)" (test-uuid 500))
      (insert-turn-letter a c (test-uuid 600) (test-uuid 1600) -10)
      (is (not (equal expected
                      (subseq (sort (copy-list (mapcar #'first entries)) #'string<) 0 100)))
          "the data fails an order by ID alone")
      (is (not (equal expected
                      (subseq (mapcar #'first (stable-sort (copy-list entries)
                                                           #'< :key #'second))
                              0 100)))
          "the data fails an order by time alone")
      (let ((value (value-of (exchange bob (turn-line "conv" "turn-4")))))
        (is (hash-table-p value) "the turn report is answered")
        (is (equal 103 (get-field value "pending")) "all pending deliveries are counted")
        (is (equal expected (items-of (get-field value "deliveries")))
            "the oldest 100, by time then ID")
        (is (member notice (items-of (get-field value "deliveries")) :test #'equal)
            "the stranded notice is listed like a letter"))
      (let ((value (value-of (exchange alice (turn-line "conv" "turn-4-empty")))))
        (is (hash-table-p value) "the empty turn report is answered")
        (is (equal 0 (get-field value "pending")) "no pending deliveries")
        (is (null (items-of (get-field value "deliveries"))) "an empty array")))))

(test the-count-of-a-turn-survives-a-reconnect-and-a-restart
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice"))
          (conversation "conv")
          (turn "turn-one")
          (refusal-message
            (concatenate 'string
                         "this turn has sent its 3 messages. The first reply to each delivery"
                         " and every ack are still free."
                         " The count starts again with the next turn")))
      (with-client (first (socket-path a directory))
        (is (greeted-p first))
        (is (hash-table-p (value-of (exchange first (turn-line conversation turn)))))
        (is (hash-table-p
             (value-of (exchange first (request-line "send" (send-fields a "one"))))))
        (is (hash-table-p
             (value-of (exchange first (request-line "send" (send-fields a "two")))))))
      (with-client (second (socket-path a directory))
        (is (greeted-p second))
        (is (hash-table-p (value-of (exchange second (turn-line conversation turn)))))
        (is (= 2 (launch-sends a)) "the same turn keeps the count")
        (is (hash-table-p
             (value-of (exchange second (request-line "send" (send-fields a "three"))))))
        (is (= 3 (launch-sends a))))
      (await-no-connection)
      (call-with-next-broker
       broker directory
       (lambda (next)
         (declare (ignore next))
         (with-client (third (socket-path a directory))
           (is (greeted-p third))
           (let* ((line (request-line "send" (send-fields a "fourth")))
                  (answer (exchange third line)))
             (is (refusal-p answer "cap-reached" (line-id line)))
             (is (equal refusal-message (get-field answer "message"))
                 "the cap message names 3"))
           (is (hash-table-p
                (value-of (exchange third (turn-line conversation turn))))
               "the same turn again")
           (let ((line (request-line "send" (send-fields a "still capped"))))
             (is (refusal-p (exchange third line) "cap-reached" (line-id line))))
           (is (hash-table-p
                (value-of (exchange third (turn-line conversation "turn-two"))))
               "another turn")
           (is (hash-table-p
                (value-of (exchange third (request-line "send" (send-fields a "again")))))
               "another turn starts a new count")
           (is (= 1 (launch-sends a)) "the new turn counted one")))))))

(test a-new-run-makes-the-turn-unknown-and-brings-its-own-cap
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice" :send-cap 1)))
      (with-client (old (socket-path a directory))
        (is (greeted-p old))
        (is (hash-table-p (value-of (exchange old (turn-line "conv" "turn-1")))))
        (is (hash-table-p
             (value-of (exchange old (request-line "send" (send-fields a "one"))))))
        (is (= 1 (launch-sends a)))
        (let ((line (request-line "send" (send-fields a "two"))))
          (is (refusal-p (exchange old line) "cap-reached" (line-id line)))))
      (register directory "alice" :run *new-run* :send-cap 2)
      (check-launches broker)
      (is (equal (list nil 0 2) (list (column a :turn) (column a :sends)
                                      (column a :send-cap)))
          "a new run clears the turn and count, and brings its cap")
      (with-client (new (socket-path a directory))
        (is (greeted-p new :run *new-run*))
        (dotimes (n 4)
          (is (hash-table-p
               (value-of (exchange new
                                   (request-line "send"
                                                 (send-fields a (format nil "free ~D" n))))))
              "a send with an unknown turn is not capped"))
        (is (hash-table-p (value-of (exchange new (turn-line "conv" "turn-2")))))
        (dotimes (n 2)
          (is (hash-table-p
               (value-of (exchange new
                                   (request-line "send"
                                                 (send-fields a (format nil "capped ~D" n))))))
              "a send below the cap is accepted"))
        (let ((line (request-line "send" (send-fields a "third"))))
          (is (refusal-p (exchange new line) "cap-reached" (line-id line))
              "the new cap of 2 refuses the third send"))))))

(test the-count-changes-in-the-transaction-of-the-send
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (is (hash-table-p (value-of (exchange bob (turn-line "conv" "bob-turn")))))
    (let* ((first (posted bob a "first"))
           (second (posted bob a "second"))
           (d1 (get-field first "delivery"))
           (d2 (get-field second "delivery")))
      (is (= 2 (launch-sends b)) "bob's sends")
      (is (hash-table-p (value-of (exchange alice (turn-line "conv" "alice-turn")))))
      (let* ((sent (value-of (exchange alice (request-line "send" (send-fields b "alice")))))
             (message (get-field sent "message"))
             (message-xmin (pomo:query "select xmin::text from messages where id = $1"
                                       (or-null message) :single)))
        (is (hash-table-p sent))
        (is (= 1 (launch-sends a)))
        (is (= 2 (launch-sends b)) "another launch's count does not move")
        (is (equal message-xmin (launch-xmin a))
            "the count is written in the transaction of the send"))
      (let ((calls (make-notes)))
        ;; No other request may decide between the decision of a send and its count.
        (call-with-notes-of-calls
         '(read-launch decide store-fact)
         (lambda (name &rest arguments)
           (declare (ignore arguments))
           (note (list name (state-lock-held-p broker) (pomo:query "select now()::text" :single))
                 calls))
         (lambda () (posted alice b "one transaction")))
        (is (equal '(read-launch decide store-fact store-fact store-fact)
                   (mapcar #'first (last (reverse (car calls)) 5)))
            "the row, the decision, and the message, the count and the record")
        (is (every #'second (car calls)) "each with the state lock held")
        (is (= 1 (length (remove-duplicates (mapcar #'third (last (reverse (car calls)) 5))
                                            :test #'string=)))
            "and in one transaction: ~S" (car calls)))
      (posted alice b "the last one")
      (is (= 3 (launch-sends a)) "three counted sends")
      (flet ((check-unchanged (line code)
               (let ((row-before (launch-snapshot a))
                     (content-before (mailbox-content))
                     (bob-before (launch-sends b)))
                 (is (refusal-p (exchange alice line) code (line-id line)) "~A" code)
                 (is (equal row-before (launch-snapshot a))
                     "~A changed the launch row" code)
                 (is (equal content-before (mailbox-content))
                     "~A changed the mailbox" code)
                 (is (= bob-before (launch-sends b))
                     "~A moved another launch's count" code))))
        (check-unchanged (request-line "send" (send-fields "ghost@1-2" "nowhere"))
                         "no-such-launch")
        (check-unchanged (request-line "send" (send-fields b "fourth")) "cap-reached"))
      (is (hash-table-p (value-of (exchange alice (turn-line "conv" "alice-turn-2")))))
      (is (zerop (launch-sends a)) "another turn resets the count")
      (let ((reply (value-of (exchange alice (reply-line d1)))))
        (is (hash-table-p reply))
        (is (equal "waiting" (get-field reply "wake")))
        (is (zerop (launch-sends a)) "the first reply is free"))
      (is (hash-table-p (value-of (ask alice "ack" "deliveries" (vector d2)))))
      (is (zerop (launch-sends a)) "an ack does not change sends")
      (let ((reply (value-of (exchange alice (reply-line d1)))))
        (is (hash-table-p reply))
        (is (equal "quiet" (get-field reply "wake")))
        (is (= 1 (launch-sends a)) "a second reply counts"))
      (is (= 2 (launch-sends b)) "another launch's count does not move"))))

;;; The races

(defun message-total ()
  "The number of rows of messages."
  (pomo:query "select count(*) from messages" :single))

(defun race-two-requests (broker client-a line-a client-b line-b &key overlap (first :a))
  "Send LINE-A from CLIENT-A and LINE-B from CLIENT-B so that they race for the state lock.
With OVERLAP, hold the first after its decision, until the other waits at the state lock. FIRST is :A or
:B, the client whose line is written first. Return the two answers, in A, B order."
  (let ((first-client (if (eq first :b) client-b client-a))
        (first-line (if (eq first :b) line-b line-a))
        (second-client (if (eq first :b) client-a client-b))
        (second-line (if (eq first :b) line-a line-b)))
    (if overlap
        (with-held-call (held 'decide)
          (send-line first-client first-line)
          (await-held held)
          (send-line second-client second-line)
          (await-at-state-lock broker)
          (release held))
        (progn
          (send-line first-client first-line)
          (send-line second-client second-line)))
    (list (answer-of client-a) (answer-of client-b))))

(test two-sends-race-for-the-last-one
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice" :send-cap 1)))
      (with-greeted (directory (one a) (two a))
        (labels ((send-round (turn first &key overlap)
                   (let ((before (message-total)))
                     (is (hash-table-p
                          (value-of (exchange one (turn-line "conv" turn))))
                         "~A: the turn report" turn)
                     (let* ((line-one (request-line
                                       "send" (send-fields a (format nil "one ~A" turn))))
                            (line-two (request-line
                                       "send" (send-fields a (format nil "two ~A" turn))))
                            (answers (race-two-requests broker one line-one two line-two
                                                        :overlap overlap :first first))
                            (answer-one (first answers))
                            (answer-two (second answers)))
                       (flet ((result-p (answer line)
                                (and (hash-table-p (value-of answer))
                                     (equal (line-id line) (get-field answer "id"))))
                              (cap-p (answer line)
                                (refusal-p answer "cap-reached" (line-id line))))
                         (is (or (and (result-p answer-one line-one)
                                      (cap-p answer-two line-two))
                                 (and (result-p answer-two line-two)
                                      (cap-p answer-one line-one)))
                             "~A: one send accepted, the other cap-reached: ~S ~S"
                             turn (plain answer-one) (plain answer-two)))
                       (is (= 1 (launch-sends a)) "~A: sends" turn)
                       (is (= (1+ before) (message-total)) "~A: one message stored" turn)))))
          (send-round "held" :a :overlap t)
          (dotimes (n 20)
            (send-round (format nil "free-~D" n) (if (evenp n) :a :b))))))))

(test two-replies-race-and-one-is-free
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice" :send-cap 1))
          (b (make-live broker directory "bob")))
      (with-greeted (directory (one a) (two a) (bob b))
        (labels ((new-turn (name)
                   (is (hash-table-p (value-of (exchange one (turn-line "conv" name))))
                       "~A: the turn report" name))
                 (incoming ()
                   (get-field (posted bob a "incoming") "delivery"))
                 (race-replies (delivery first &key overlap)
                   (let* ((line-one (request-line
                                     "reply" (list "delivery" delivery "text" "one")))
                          (line-two (request-line
                                     "reply" (list "delivery" delivery "text" "two")))
                          (answers (race-two-requests broker one line-one two line-two
                                                      :overlap overlap :first first)))
                     (list line-one line-two (first answers) (second answers)))))
          (labels ((at-cap-round (name first &key overlap)
                     (new-turn name)
                     (is (hash-table-p
                          (value-of (exchange one
                                              (request-line "send" (send-fields b "filler")))))
                         "~A: the filler send" name)
                     (is (= 1 (launch-sends a)) "~A: count at cap" name)
                     (destructuring-bind (line-one line-two answer-one answer-two)
                         (race-replies (incoming) first :overlap overlap)
                       (flet ((cap-p (answer line)
                                (refusal-p answer "cap-reached" (line-id line)))
                              (waiting-p (answer)
                                (equal "waiting" (get-field (value-of answer) "wake"))))
                         (is (or (and (cap-p answer-one line-one) (waiting-p answer-two))
                                 (and (cap-p answer-two line-two) (waiting-p answer-one)))
                             "~A: one reply waits, the other is cap-reached" name)))
                     (is (= 1 (launch-sends a)) "~A: sends unchanged" name)))
            (at-cap-round "a-held" :a :overlap t)
            (dotimes (n 10)
              (at-cap-round (format nil "a-free-~D" n) (if (evenp n) :a :b))))
          (labels ((room-round (name first &key overlap)
                     (new-turn name)
                     (destructuring-bind (line-one line-two answer-one answer-two)
                         (race-replies (incoming) first :overlap overlap)
                       (declare (ignore line-one line-two))
                       (is (and (hash-table-p (value-of answer-one))
                                (hash-table-p (value-of answer-two)))
                           "~A: both replies accepted" name)
                       (is (equal '("quiet" "waiting")
                                  (sort (list (get-field (value-of answer-one) "wake")
                                              (get-field (value-of answer-two) "wake"))
                                        #'string<))
                           "~A: one waiting and one quiet" name))
                     (is (= 1 (launch-sends a)) "~A: sends one more" name)))
            (room-round "b-held" :a :overlap t)
            (dotimes (n 10)
              (room-round (format nil "b-free-~D" n) (if (evenp n) :a :b)))))))))

;;; Hints and their results. The adapters here can be woken, and each test makes the checks itself.

(defmacro with-adapters ((broker directory log &rest settings) launches &body body)
  "Evaluate BODY with a broker, and with each of LAUNCHES, (CLIENT ID NAME): the ID of a live launch
with that name, and an adapter of it that can be woken without a conversation."
  `(with-broker (,broker ,directory ,log ,@settings)
     (let ,(loop for (nil id name) in launches
                 collect `(,id (make-live ,broker ,directory ,name)))
       (with-greeted (,directory ,@(loop for (client id) in launches
                                         collect `(,client ,id :wake "any")))
         ,@body))))

(test an-attempt-that-a-restart-cuts-off-is-uncertain-and-not-repeated
  (with-adapters (broker directory log) ((alice a "alice") (bob b "bob"))
    (let ((delivery (delivered alice b "first"))
          (seen (make-notes)))
      ;; The broker stops between the commit and the write: this POST does nothing.
      (call-with-wrapper
       'post
       (lambda (post &rest arguments)
         (declare (ignore post arguments))
         (note (list (getf (hint-row (hint-of delivery)) :outcome)
                     (wake-state delivery)
                     (state-lock-held-p broker)
                     (backend-state broker))
               seen)
         nil)
       (lambda () (check-launches broker)))
      (is (equal '((nil ("attempting" nil) nil "idle")) (car seen))
          "at the post the attempt is committed, and no lock is held and no transaction open: ~S"
          (car seen))
      (let ((hint (hint-of delivery)))
        (call-with-next-broker
         broker directory
         (lambda (next)
           (check-ended-uncertain hint delivery "connection")
           (with-greeted (directory (alice a :wake "any") (bob b :wake "any"))
             (check-changes-nothing "the next check, and a late result"
                                    (lambda ()
                                      (check-launches next)
                                      (no-wake-came bob)
                                      (send-line bob (wake-result-line hint "requested"))
                                      (no-wake-came bob)))
             (let ((later (delivered alice b "later")))
               (check-launches next)
               (is (equal (hint-of later) (read-wake bob)) "later mail gets a hint")
               (is (= 2 (length (hint-rows))))
               (is (equal hint (hint-of delivery)) "which does not cover the first")
               (is (equal '("uncertain" nil) (wake-state delivery)))))))))))

(test an-adapter-that-does-not-read-loses-its-connection
  ;; The limit is 5 s, and 0.5 s here. This is the one test of the rules that waits for its limit.
  (with-adapters (broker directory log :limits '(:answer-limit 0.5))
      ((alice a "alice") (bob b "bob") (carol c "carol"))
    (let ((delivery (delivered alice b "for one that does not read"))
          (thread (first (threads-of (id-text b) "connection")))
          (connection (first (connections (server broker) b))))
      (fill-socket broker b)
      (check-launches broker)
      (wait-until (lambda () (and (null (postal-broker/socket-server::connection-outbox connection))
                                  (blocked-in-p thread :poll))))
      (check-nothing-is-held broker)
      (let ((other (delivered alice c "for another launch")))
        (check-launches broker)
        (is (equal (hint-of other) (read-wake carol)) "another launch gets its wake meanwhile"))
      (await-disconnected b)
      (check-launches broker)
      (check-ended-uncertain (hint-of delivery) delivery "connection")
      (check-changes-nothing "the next check" (lambda () (check-launches broker))))))

(test a-wake-without-a-result-holds-up-nobody
  (with-adapters (broker directory log) ((alice a "alice") (bob b "bob") (carol c "carol"))
    (let ((delivery (delivered alice b "for a busy one"))
          (other (delivered alice c "for another launch")))
      (with-held-call (busy 'read-request :before t)
        (send-line bob (request-line "list-agents" '()))
        (await-held busy)
        (check-launches broker)
        (check-nothing-is-held broker)
        (is (equal (hint-of other) (read-wake carol)))
        (finish-hint carol (hint-of other) "requested")
        (is (equal '("requested" nil) (wake-state other)))
        (release busy)
        (is (value-of (answer-of bob)) "the request that kept it busy"))
      (let ((hint (read-wake bob)))
        (is (equal hint (hint-of delivery)))
        (age-hint hint 29)
        (check-changes-nothing "a check after 29 s" (lambda () (check-launches broker)))
        (no-wake-came bob)
        (check-nothing-is-held broker)
        (age-hint hint 1)
        (check-launches broker)
        (check-ended-uncertain hint delivery "30 s")
        (check-changes-nothing "a result after the limit"
                               (lambda ()
                                 (send-line bob (wake-result-line hint "requested"))
                                 (no-wake-came bob)))))))

(test a-wake-that-goes-out-late-changes-nothing
  (with-adapters (broker directory log) ((alice a "alice") (bob b "bob"))
    (let ((first (delivered alice b "one")) (second nil))
      (with-held-call (busy 'read-request :before t)
        (send-line bob (request-line "list-agents" '()))
        (await-held busy)
        (check-launches broker)
        (age-hint (hint-of first) 30)
        (check-launches broker)
        (check-ended-uncertain (hint-of first) first "30 s")
        (setf second (delivered alice b "two"))
        (check-launches broker)
        (release busy)
        (is (value-of (answer-of bob)) "the request that kept it busy"))
      (is (equal (hint-of first) (read-wake bob)) "the hint that has ended goes out late")
      (is (equal (hint-of second) (read-wake bob)) "and beside it the newer one")
      (check-changes-nothing "the result of the first"
                             (lambda ()
                               (send-line bob (wake-result-line (hint-of first) "requested"))
                               (no-wake-came bob)))
      (finish-hint bob (hint-of second) "requested")
      (is (equal '(("uncertain" nil) ("requested" nil))
                 (mapcar #'wake-state (list first second)))))))

(test a-result-that-is-not-stored-ends-by-the-limit
  (with-adapters (broker directory log) ((alice a "alice") (bob b "bob"))
    (let ((delivery (delivered alice b "pending")))
      (check-launches broker)
      (let ((hint (read-wake bob)))
        (check-changes-nothing
         "a result whose transaction fails"
         (lambda ()
           (setf (car log) '())
           (call-with-failure 'store-fact
                              (lambda ()
                                (send-line bob (wake-result-line hint "requested"))
                                (is (refusal-p (answer-of bob) "internal" hint))))
           (is (equal 1 (count-if (lambda (line) (logged-p line (id-text b) *failure*))
                                  (car log)))
               "the failure was reached: ~S" (car log))))
        (is (accepted-p bob (request-line "list-agents" '())) "the connection goes on")
        (age-hint hint 30)
        (check-launches broker)
        (check-ended-uncertain hint delivery "30 s")))))

(test a-sender-that-does-not-read-delays-no-wake
  (with-adapters (broker directory log) ((alice a "alice") (bob b "bob"))
    (flet ((sender-blocked-p ()
             (let ((thread (first (threads-of (id-text a) "connection"))))
               (and thread (blocked-in-p thread :poll)))))
      (fill-socket broker a)
      (send-line alice (request-line "send" (send-fields b "from one that does not read")))
      (wait-until #'wake-rows)
      (wait-until #'sender-blocked-p)
      (check-nothing-is-held broker)
      (let ((delivery (first (first (wake-rows)))))
        (check-launches broker)
        (is (equal (hint-of delivery) (read-wake bob)))
        (finish-hint bob (hint-of delivery) "requested")
        (is (equal '("requested" nil) (wake-state delivery))))
      (is (sender-blocked-p) "the sender still has no answer"))))

(test a-launch-that-retires-during-an-attempt-ends-it-uncertain
  (with-adapters (broker directory log) ((alice a "alice"))
    (with-ending-launches (broker directory end (b "bob"))
      (with-greeted (directory (bob b :wake "any"))
        (let ((delivery (delivered alice b "covered by the hint")))
          (check-launches broker)
          (let ((hint (read-wake bob))
                (later (delivered alice b "later")))
            (funcall end b)
            ;; The connection is still open and attached until the socket is closed.
            (with-held-call (closing 'close-launch-socket :before t)
              (let ((check (start-check broker)))
                (await-held closing)
                (is (= 1 (length (connections-in-memory broker b))))
                (is (null (hint-carrier (gethash (id-text b)
                                                 (postal-broker/broker::broker-memory broker))
                                        hint))
                    "nobody carries the hint")
                (check-changes-nothing "a result after the retirement"
                                       (lambda ()
                                         (send-line bob (wake-result-line hint "requested"))
                                         (is (refusal-p (answer-of bob) "retired" hint))))
                (is (eq :end (receive bob)))
                (release closing)
                (await-end check)))
            (check-ended-uncertain hint delivery "retired")
            (is (equal '("unneeded" nil) (wake-state later)))
            ;; Alice's own check may already have sent a hint for the stranded notices.
            (is (equal (list (launch-xmin b))
                       (pomo:query "select xmin::text from hints where id = $1
                                    union select xmin::text from wakes where delivery = any($2)"
                                   hint (vector delivery later) :column))
                "all of it is written in the transaction of the retirement")))))))

(test only-the-connection-that-carries-a-hint-can-end-it
  (with-adapters (broker directory log) ((alice a "alice") (bob b "bob"))
    ;; Both adapters are of one launch. Bob's started later, so it gets the wakes.
    (with-client (other (socket-path b directory))
      (is (greeted-p other :wake "any" :started 0 :instance (test-uuid 5)))
      (let ((first (delivered alice b "first")))
        (check-launches broker)
        (let ((hint (read-wake bob)))
          (check-changes-nothing
           "the right ID from another connection, and another ID from the right one"
           (lambda ()
             (send-line other (wake-result-line hint "requested"))
             (no-wake-came other)
             (send-line bob (wake-result-line (test-uuid 9999) "requested"))
             (no-wake-came bob)))
          (finish-hint bob hint "requested")
          (is (equal '("requested" nil) (wake-state first)))
          (no-wake-came bob)            ; and no answer to the result
          (check-changes-nothing "a second result"
                                 (lambda ()
                                   (send-line bob (wake-result-line hint "requested"))
                                   (send-line bob (wake-result-line hint "no-effect" "late"))
                                   (no-wake-came bob)))
          (age-hint hint 600)
          (let ((second (delivered alice b "second")))
            (check-launches broker)
            (let ((hint (read-wake bob)))
              ;; An error in answer to a wake is a result too.
              (send-line bob (wake-error-line hint "unknown-type" "there is no wake"))
              (check-ended hint "no-effect" "unknown-type: there is no wake")
              (is (equal '("waiting" nil) (wake-state second)))
              (no-wake-came bob))))))))

(test later-mail-is-hinted-at-once-after-a-read
  (with-adapters (broker directory log) ((alice a "alice") (bob b "bob"))
    (flet ((check-hint (delivery conversation)
             "Check that the next check sends a hint for DELIVERY alone, and let it work."
             (check-launches broker)
             (multiple-value-bind (hint its-conversation) (read-wake bob)
               (is (equal conversation its-conversation))
               (is (equal (list delivery)
                          (pomo:query "select delivery::text from wakes where hint = $1"
                                      hint :column)))
               (finish-hint bob hint "requested"))))
      (let ((first (delivered alice b "one")))
        (check-hint first nil)
        (let ((second (delivered alice b "while the hint is outstanding")))
          (check-changes-nothing "a check while the hint is outstanding"
                                 (lambda () (check-launches broker)))
          (no-wake-came bob)
          (is (equal (list first second) (entry-ids (inbox-entries bob))))
          (is (equal '(("requested" t) ("unneeded" t))
                     (mapcar #'wake-state (list first second))))))
      ;; No time has to pass after a read. The wake names the conversation of the moment.
      (is (accepted-p bob (report-line "conv-one")))
      (check-hint (delivered alice b "after the read") "conv-one")
      (is (= 3 (length (inbox-entries bob))))
      (is (accepted-p bob (report-line "conv-two")))
      (check-hint (delivered alice b "after another") "conv-two")
      ;; The same holds when the mail is read before the result of its wake has come.
      (is (= 4 (length (inbox-entries bob))))
      (let ((read-early (delivered alice b "read during the attempt")))
        (check-launches broker)
        (let ((hint (read-wake bob)))
          (is (= 5 (length (inbox-entries bob))))
          (finish-hint bob hint "requested")
          (is (equal '("requested" t) (wake-state read-early)))))
      (check-hint (delivered alice b "after that result") "conv-two"))))

(test reconnects-bring-one-hint-for-the-same-mail
  (with-adapters (broker directory log) ((alice a "alice"))
    (let* ((b (make-live broker directory "bob"))
           (delivery (delivered alice b "one")))
      (with-greeted (directory (bob b :wake "any"))
        (check-launches broker)
        (finish-hint bob (read-wake bob) "requested"))
      (check-changes-nothing "three reconnects, each with a check"
                             (lambda ()
                               (dotimes (round 3)
                                 (await-disconnected b)
                                 (with-greeted (directory (bob b :wake "any"))
                                   (check-launches broker)
                                   (no-wake-came bob)))))
      (is (equal '("requested" nil) (wake-state delivery)))
      ;; An adapter that leaves before it has given a result brings no second hint either.
      (age-hint (hint-of delivery) 600)
      (let ((unanswered (delivered alice b "two")))
        (with-greeted (directory (bob b :wake "any"))
          (check-launches broker)
          (is (equal (hint-of unanswered) (read-wake bob))))
        (dotimes (round 3)
          (await-disconnected b)
          (with-greeted (directory (bob b :wake "any"))
            (check-launches broker)
            (no-wake-came bob)))
        (check-ended-uncertain (hint-of unanswered) unanswered "connection")))))

(test the-log-tells-how-each-hint-ended
  (with-adapters (broker directory log) ((alice a "alice") (bob b "bob"))
    (let* ((delivery (delivered alice b "quokka hint-log-marker ocelot"))
           (send-lines (car log)))
      (setf (car log) '())
      (check-launches broker)
      (let ((failed (read-wake bob)))
        (finish-hint bob failed "no-effect" "no such thread")
        (age-hint failed 10)
        (check-launches broker)
        (let ((worked (read-wake bob)))
          (finish-hint bob worked "requested")
          (no-wake-came bob)            ; so the lines of the result are in the log
          (flet ((line (control &rest arguments)
                   (format nil "~?" control arguments)))
            (is (equal (list (line "hint-started ~A hint=~S deliveries=(~S)"
                                   (id-text b) failed delivery)
                             (line "hint-ended ~A hint=~S outcome=no-effect reason=~S"
                                   (id-text b) failed "no such thread")
                             (line "wakes-changed ~A status=waiting deliveries=(~S)"
                                   (id-text b) delivery)
                             (line "hint-started ~A hint=~S deliveries=(~S)"
                                   (id-text b) worked delivery)
                             (line "hint-ended ~A hint=~S outcome=requested reason=null"
                                   (id-text b) worked)
                             (line "wakes-changed ~A status=requested deliveries=(~S)"
                                   (id-text b) delivery))
                       (reverse (car log)))))
          (is (notany (lambda (line) (search "hint-log-marker" line))
                      (append send-lines (car log)))
              "no line has the text of the message"))))
    ;; A post to a connection that has gone.
    (is (inbox-entries bob))
    (delivered alice b "another")
    (setf (car log) '())
    (call-with-wrapper 'post (constantly "the connection has gone")
                       (lambda () (check-launches broker)))
    (is (equal (format nil "~A: wake failed: the connection has gone" (id-text b))
               (first (car log))))))

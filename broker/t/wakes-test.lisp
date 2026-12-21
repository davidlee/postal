(in-package #:postal-broker/tests)
(in-suite :wakes)

;;;; Which mail wakes, and what seeing it does, over real launch sockets and a database. Nothing
;;;; here sends a hint: every wake stays `waiting` until a person or a rule sees the mail.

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
        (is (equal (status-plain b "acknowledged" "unneeded") (status-of alice s1)))
        (is (equal (status-plain b "acknowledged" "quiet") (status-of alice s2)))
        (is (equal (status-plain a "acknowledged" "unneeded") (status-of bob r1)))
        (is (equal (status-plain a "pending" "waiting") (status-of bob r2)))
        (is (equal (status-plain a "pending" "quiet") (status-of bob r3)))
        (is (equal (status-plain b "pending" "quiet") (status-of alice r4))))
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
    (let* ((id (next-request-id))
           (line (request-line "send" (send-fields b "the answer is lost") :id id)))
      (with-client (gone (socket-path a directory))
        (is (greeted-p gone))
        (send-line gone line)
        (wait-until (lambda () (stored-result a id))))
      (let ((first-result (stored-result a id)))
        (is (equal "waiting" (get-field first-result "wake")))
        (with-client (new (socket-path a directory))
          (is (greeted-p new))
          (is (equal (plain first-result) (plain (value-of (exchange new line))))
              "the retry has the first result, its wake included"))
        (is (equal '(1 1 0 0 0 1) (mailbox-counts)) "one message and one delivery")
        (is (= 1 (length (wake-rows))) "and one wake")
        (is (= 1 (length (inbox-entries bob))))
        (is (equal (plain first-result) (plain (value-of (exchange alice line))))
            "once the recipient has read it, the retry still says waiting")
        (is (equal (status-plain b "pending" "unneeded")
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
            (is (equal (status-plain f "pending" "quiet")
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
                       (mapcar #'wake-state (list h1 h2 h3)))))))))))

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

(in-package #:postal-broker/tests)
(in-suite :rally)

;;;; The tick of the check loop over the store (SL-008 PHASE-16): the wake lifecycle of turn notices,
;;;; pauses and the dropped ball. Time passes only in the database: AGE-RALLY moves a rally back, and
;;;; no test sleeps. The helpers are those of rally-test.lisp and wakes-test.lisp.

;;; Helpers

(defun started-turn (client turn)
  "Report the start of TURN by CLIENT's launch."
  (is (accepted-p client (turn-line "conversation" turn (next-request-id)))))

(defun latest-notice (launch)
  "The ID of the delivery of the newest turn notice to LAUNCH."
  (pomo:query "select d.id::text from deliveries d join messages m on m.id = d.message
               where m.kind = 'turn-notice' and d.recipient = $1
               order by m.sent_at desc, d.id desc limit 1"
              (id-text launch) :single))

(defun turn-notices-sent (launch)
  "The turn notices that LAUNCH has been sent."
  (pomo:query "select count(*) from deliveries d join messages m on m.id = d.message
               where m.kind = 'turn-notice' and d.recipient = $1"
              (id-text launch) :single))

(defun rally-rows ()
  "Every row that a tick may write, as text: any change of them shows."
  (list (mailbox-content) (wake-versions)
        (pomo:query "select xmin::text, to_jsonb(r)::text from rallies r order by id")
        (pomo:query "select xmin::text, to_jsonb(p)::text from rally_parties p order by launch")
        (pomo:query "select xmin::text, to_jsonb(s)::text from stop_attempts s order by id, launch")))

(defun check-tick-writes-nothing (broker log label)
  "Check that a tick changes no row and logs nothing."
  (let ((rows (rally-rows)) (lines (length (car log))))
    (is (null (tick-rallies broker)) "~A: the tick went well" label)
    (is (equal rows (rally-rows)) "~A: the tick wrote a row" label)
    (is (= lines (length (car log))) "~A: the tick logged" label)))

(defun open-and-pass (client to)
  "Open a rally from CLIENT with the launch TO, whose turn it passes to TO by a message. Return the
ID of the rally."
  (prog1 (rally-of (ask client "rally-open" "with" (id-text to)))
    (posted client to "pass")))

;;; The wake lifecycle (VT-1, EX-2)

(test turn-notices-wake-the-holder-and-the-turn-moving-or-pausing-stands-the-wake-down-RV-042-F-10-F-19
  "A turn notice wakes the holder and an inbox sees it. A notice that a pass supersedes is never
woken if it waits, and ends unneeded and is not retried if it was being woken, also after a no-effect
result (RV-042 F-10). A pause stands its waiting or attempting notice down, a no-effect retry does not
wake the paused session, ordinary mail still wakes and the notice stays readable (RV-042 F-19)."
  (with-adapters (broker directory log)
      ((alice a "alice") (bob b "bob") (carol c "carol") (dave d "dave") (erin e "erin")
       (frank f "frank") (gus g "gus") (hal h "hal") (ivy i "ivy") (jon j "jon"))
    ;; A turn notice wakes the holder, and reading it through the inbox marks it seen.
    (open-and-pass alice b)
    (let ((notice (latest-notice b)))
      (check-launches broker)
      (is (equal (hint-of notice) (read-wake bob)) "the notice wakes the holder")
      (is (equal '("attempting" nil) (wake-state notice)))
      (is (entry-of-kind (ask bob "inbox") "turn-notice"))
      (is (equal '("attempting" t) (wake-state notice)) "the inbox saw it")
      (finish-hint bob (hint-of notice) "no-effect" "no such thread")
      (is (equal '("unneeded" t) (wake-state notice)) "a seen notice is not retried"))
    ;; A superseded notice whose wake is waiting is never woken.
    (open-and-pass carol d)
    (let ((first (latest-notice d)))
      (posted dave c "back")
      (is (equal "unneeded" (car (wake-state first))))
      (check-launches broker)
      (is (equal (hint-of (latest-notice c)) (read-wake carol)) "the new holder is woken")
      (finish-hint carol (hint-of (latest-notice c)) "requested")
      (no-wake-came dave)
      (is (null (getf (wake-row first) :hint)) "the superseded notice had no hint"))
    ;; One that is attempting ends unneeded, and a no-effect result does not retry it.
    (open-and-pass erin f)
    (let* ((first (latest-notice f)) (hint (progn (check-launches broker) (read-wake frank))))
      (is (equal hint (hint-of first)))
      (posted frank e "back")
      (is (equal '("attempting" t) (wake-state first)) "the pass sees it, and it ends with its hint")
      (finish-hint frank hint "no-effect" "no such thread")
      (is (equal "unneeded" (car (wake-state first))) "no-effect ends it unneeded, not waiting")
      (check-launches broker)
      (is (equal (hint-of (latest-notice e)) (read-wake erin)))
      (finish-hint erin (hint-of (latest-notice e)) "requested")
      (no-wake-came frank))
    ;; A pause stands the waiting notice down, and ordinary mail still wakes the paused session.
    (open-and-pass gus h)
    (let ((notice (latest-notice h)))
      (with-client (hook (socket-path h directory))
        (is (greeted-p hook :role "hook"))
        (started-turn hal "t1")
        (is (equal "paused" (get-field (value-of (ask hook "report-interrupt" "turn" "t1"))
                                       "state"))))
      (is (equal "unneeded" (car (wake-state notice))) "the pause stands the notice down")
      (check-launches broker)
      (no-wake-came hal)
      (let ((ordinary (get-field (posted ivy h "ordinary") "delivery")))
        (is (equal "waiting" (car (wake-state ordinary))))
        (check-launches broker)
        (is (equal (hint-of ordinary) (read-wake hal)) "ordinary mail wakes the paused session")
        (finish-hint hal (hint-of ordinary) "requested"))
      (is (find notice (entry-ids (inbox-entries hal)) :test #'equal) "the notice stays readable"))
    ;; A pause while the notice is attempting: a no-effect retry does not wake the paused session.
    (open-and-pass ivy j)
    (let* ((notice (latest-notice j)) (hint (progn (check-launches broker) (read-wake jon))))
      (is (equal hint (hint-of notice)))
      (with-client (hook (socket-path j directory))
        (is (greeted-p hook :role "hook"))
        (started-turn jon "t1")
        (is (equal "paused" (get-field (value-of (ask hook "report-interrupt" "turn" "t1"))
                                       "state"))))
      (finish-hint jon hint "no-effect" "no such thread")
      (is (equal "unneeded" (car (wake-state notice))) "the retry is not made")
      (check-launches broker)
      (no-wake-came jon)
      (is (find notice (entry-ids (inbox-entries jon)) :test #'equal)
          "the notice stays readable"))))

;;; The dropped ball over aged rows (VT-2, EX-3)

(defun check-nudged (broker rally launch nudges &key first-notice-p (tick #'tick-rallies))
  "Tick, and check that the open RALLY has nudged its holder LAUNCH NUDGES times: the rows say so, and
each nudge is a turn notice besides the one that the holder's turn began with, if FIRST-NOTICE-P.
TICK is the function of BROKER that ticks: CHECK-LAUNCHES ticks the live rallies after the launches."
  (is (null (funcall tick broker)))
  (is (view-shows-p (read-rally-view rally) :nudges nudges :state :open))
  (is (= (+ nudges (if first-notice-p 1 0)) (turn-notices-sent launch))))

(test check-rallies-nudges-and-stalls-a-dropped-ball-over-aged-rows-RV-042-F-2-F-8-F-15-F-16-RV-045-F-31
  "CHECK-RALLIES over rows that AGE-RALLY moves back: b, c (RV-042 F-2), the opener's first hold
(RV-042 F-8), two nudges and a stall with one notification (RV-042 F-15), the stop deadline that
resolves the holder's attempt only (RV-042 F-16) and an ack that does not restart c's clock
(RV-045 F-31). A tick that changes nothing writes nothing."
  (with-adapters (broker directory log)
             ((alice a "alice") (bob b "bob") (carol c "carol") (dave d "dave") (erin e "erin")
              (frank f "frank") (gus g "gus") (hal h "hal") (ivy i "ivy") (jon j "jon")
              (kay k "kay") (lee l "lee"))
    (call-noting-effects
     :notify
     (lambda (notified)
       (check-tick-writes-nothing broker log "no rally")
       ;; b: an unseen notice at 5 minutes, though the holder started a turn before it.
       (started-turn bob "t1")
       (let ((rally (open-and-pass alice b)))
         (age-rally rally 290)
         (check-tick-writes-nothing broker log "290 s")
         (age-rally rally 10)
         (check-nudged broker rally b 1 :first-notice-p t :tick #'check-launches))
       ;; A turn that started after the notice engages the holder: the nudge waits for 30 minutes.
       (let ((rally (open-and-pass carol d)))
         (started-turn dave "t1")
         (age-rally rally 300)
         (check-tick-writes-nothing broker log "300 s")
         (age-rally rally 1490)
         (check-tick-writes-nothing broker log "1790 s")
         (age-rally rally 10)
         (check-nudged broker rally d 1 :first-notice-p t))
       ;; c (RV-042 F-2): the notice read by an inbox in a turn that started before it, and no
       ;; turn since, nudges at 30 minutes.
       (started-turn frank "t1")
       (let ((rally (open-and-pass erin f)))
         (is (entry-of-kind (ask frank "inbox") "turn-notice"))
         (age-rally rally 300)
         (check-tick-writes-nothing broker log "seen at 300 s")
         (age-rally rally 1490)
         (check-tick-writes-nothing broker log "seen at 1790 s")
         (age-rally rally 10)
         (check-nudged broker rally f 1 :first-notice-p t))
       ;; An ack after N does not restart c's clock (RV-045 F-31).
       (let ((rally (open-and-pass gus h)))
         (age-rally rally 100)
         (is (accepted-p hal (request-line "ack" (list "deliveries" (vector (latest-notice h))))))
         (age-rally rally 1700)
         (check-nudged broker rally h 1 :first-notice-p t))
       ;; The stop deadline (RV-042 F-16): only the holder's attempt is resolved, by an allowed, and
       ;; the drop that it is found by the next tick.
       (let* ((rally (rally-of (ask ivy "rally-open" "with" (id-text j))))
              (attempt (next-request-id)))
         (flet ((attempt-by (launch)
                  (list :stop-attempted :rally rally :launch (id-text launch) :attempt attempt
                                        :hold 0 :generation nil)))
           (store-facts pomo:*database* (attempt-by i) (attempt-by j)))
         (age-rally rally 6)
         (is (null (tick-rallies broker)))
         (is (equal `((,(id-text i) ,rally "allowed") (,(id-text j) ,rally :null))
                    (stored-attempts attempt))
             "the holder's attempt only")
         (is (view-shows-p (read-rally-view rally) :nudges 0) "the drop waits for the next tick")
         (is (null (tick-rallies broker)))
         (is (view-shows-p (read-rally-view rally) :nudges 1)))
       ;; The opener's first hold, with no notice, nudges at 30 minutes (RV-042 F-8); two nudges and
       ;; a drop stall it, with one notification (RV-042 F-15).
       (let ((rally (rally-of (ask kay "rally-open" "with" (id-text l)))))
         (is (null (funcall notified)))
         (age-rally rally 1790)
         (check-tick-writes-nothing broker log "first hold, 1790 s")
         (age-rally rally 10)
         (check-nudged broker rally k 1)
         (age-rally rally 300)
         (check-nudged broker rally k 2)
         (is (null (funcall notified)) "nothing is notified by a nudge")
         (age-rally rally 300)
         (is (null (tick-rallies broker)))
         (is (view-shows-p (read-rally-view rally) :state :stalled :nudges 2))
         (is (= 1 (length (funcall notified))) "a stall notifies the human once: ~S"
             (funcall notified))
         (check-tick-writes-nothing broker log "a stalled rally")
         (is (= 1 (length (funcall notified)))))))))

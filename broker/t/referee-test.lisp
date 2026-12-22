(in-package #:postal-broker/tests)
(in-suite :rally)

;;;; The referee's runs against a stub referee (SL-008 PHASE-08): the claim that keeps a generation
;;;; to one run and one answer, and the cleanup of runs at the stop. The fixture is in
;;;; stub-referee.lisp.

;;; Helpers

(defun commit-ask (broker rally generation)
  "Commit a change whose only effect is (:ask-referee RALLY GENERATION), as a change that yields it
would."
  (postal-broker/broker::commit-change
   broker nil (lambda () (values '() nil (list (list :ask-referee rally generation))))))

(defun answer-as-a-run (broker rally generation)
  "Hand BROKER the stub's answer for GENERATION of RALLY, as the run of that generation would."
  (postal-broker/broker::answer-run
   broker rally generation
   (list :exit 0 :stdout (sb-ext:string-to-octets *raiser-turn* :external-format :utf-8))))

;;; Claims (VT-1, EX-1)

(test a-claim-keeps-each-generation-of-an-ask-referee-to-one-run-and-one-answer-RV-042-F-12
  "The claim of an :ask-referee is taken under the lock with its commit, so a tick between the commit
and the effect starts no second run; nor does a tick while the run lasts, nor a second effect for the
claimed generation. A duplicate answer, and a late one for another generation, change nothing and
keep the claim of the outstanding run (RV-042 F-12)."
  (with-referee-broker (broker directory log stub :latched t)
    (let ((a (make-refereed-live broker directory stub "alice"))
          (b (make-refereed-live broker directory stub "bob")))
      (with-greeted (directory (alice a) (bob b))
        (call-noting-effects
         :ask-referee
         (lambda (asks)
           (let ((rally nil))
             (with-held-call (hold 'postal-broker/broker::carry-out
                                   :before t :when #'ask-referee-effect-p)
               (setf rally (rally-of (open-refereed alice b)))
               (await-held hold)
               (is (null (tick-rallies broker)))
               (is (null (funcall asks)) "the tick between the commit and the effect asks nothing")
               (release hold)
               (await-referee-run stub 1))
             (is (equal `((,rally 1)) (funcall asks)))
             (is (null (tick-rallies broker)))
             (commit-ask broker rally 1)
             (is (equal `((,rally 1)) (funcall asks))
                 "neither a tick nor a second effect for generation 1 starts a run")
             (release-referee-run stub 1)
             (wait-until (lambda () (view-shows-p (read-rally-view rally) :state :open :answered 1)))
             ;; The raiser holds; its message to the other party asks for generation 2.
             (ask alice "send" "to" (id-text b) "text" "done?")
             (await-referee-run stub 2)
             (is (equal `((,rally 1) (,rally 2)) (funcall asks)))
             (let ((rows (rally-rows)))
               (answer-as-a-run broker rally 1)
               (is (equal rows (rally-rows)) "a duplicate answer changes nothing")
               (answer-as-a-run broker rally 3)
               (is (equal rows (rally-rows)) "a late answer for another generation changes nothing"))
             (is (null (tick-rallies broker)))
             (is (equal `((,rally 1) (,rally 2)) (funcall asks))
                 "the claim of generation 2 is kept: the tick does not ask again")
             (release-referee-run stub 2)
             (wait-until (lambda () (view-shows-p (read-rally-view rally) :answered 2)))
             (is (= 2 (length (referee-invocations stub))))
             (is (notany (lambda (line) (search "failed" line)) (car log))))))))))

;;; Binding and passing (VT-6, EX-7)

(defun referee-answer (turn &key over (parties '("raiser" "responder")))
  "The text of an answer of the stub: it names TURN, says whether the rally is OVER, and lists PARTIES."
  (format nil "{\"turn\": ~S, \"over\": ~A, \"parties\": [~{~S~^, ~}]}"
          turn (if over "true" "false") parties))

(defun open-and-bind (stub client other)
  "Open a refereed rally of CLIENT with OTHER, and wait until the stub's first answer has bound it.
Return the rally's ID."
  (let ((rally (rally-of (open-refereed client other))))
    (await-referee-run stub 1)
    (release-referee-run stub 1)
    (wait-until (lambda () (view-shows-p (read-rally-view rally) :answered 1)))
    rally))

(defun inbox-kinds (client)
  "The kinds of the entries of CLIENT's inbox."
  (mapcar (lambda (entry) (get-field entry "kind")) (inbox-entries client)))

(defun turn-notice-wakes (launch)
  "The status and the attempts of the wake of each turn notice to LAUNCH, oldest first."
  (pomo:query "select w.status, w.attempts from wakes w
               join deliveries d on d.id = w.delivery join messages m on m.id = d.message
               where m.kind = 'turn-notice' and d.recipient = $1 order by m.sent_at, d.id"
              (id-text launch)))

(defun open-and-bind-refused (stub client other)
  "Open a refereed rally, and wait until it has ended. Return its ID."
  (let ((rally (rally-of (open-refereed client other))))
    (await-referee-run stub 1)
    (wait-until (lambda () (view-shows-p (read-rally-view rally) :state :ended)))
    rally))

(defun check-binding-refused (answer code)
  "Check that a rally whose stub answers ANSWER at binding ends refused with CODE, that the opener
is told of it, and that the other party is never told or woken (DEC-049)."
  (with-referee-broker (broker directory log stub)
    (let ((a (make-refereed-live broker directory stub "alice"))
          (b (make-refereed-live broker directory stub "bob")))
      (with-greeted (directory (alice a) (bob b))
        (setf (stub-referee-answer stub) answer)
        (let ((rally (open-and-bind-refused stub alice b)))
          (is (equal (list "refused" code)
                     (pomo:query "select end_reason, refusal from rallies where id = $1" rally :row)))
          (is (equal '("rally-notice") (inbox-kinds alice)) "the opener is told")
          (is (zerop (pomo:query "select count(*) from deliveries where recipient = $1" (id-text b)
                                 :single))
              "nothing at all is delivered to the other party")
          (is (null (inbox-entries bob)))
          (is (null (rally-wakes)) "nothing is woken")
          (is (= 1 (length (referee-invocations stub)))))))))

(test a-binding-answer-that-is-over-refuses-the-rally-already-over-and-never-tells-the-other-party-DEC-049
  "The referee's answer over:true at binding ends the rally refused, `already-over`."
  (check-binding-refused (referee-answer "raiser" :over t) "already-over"))

(test a-binding-answer-with-other-labels-refuses-the-rally-roles-differ-and-never-tells-the-other-party-DEC-049
  "An answer whose parties are not the labels that the open named ends the rally refused,
`roles-differ`."
  (check-binding-refused (referee-answer "x" :parties '("x" "y")) "roles-differ"))

(test a-good-binding-opens-the-rally-and-tells-its-opener-and-the-holder
  "A good answer opens the rally with the holder that its turn names, and notifies the opener."
  (with-referee-broker (broker directory log stub)
    (let ((a (make-refereed-live broker directory stub "alice"))
          (b (make-refereed-live broker directory stub "bob")))
      (with-greeted (directory (alice a) (bob b))
        (let ((rally (open-and-bind stub alice b)))
          (is (view-shows-p (read-rally-view rally) :state :open :holder (id-text a) :asked 1
                                                    :answered 1))
          (is (equal '(("waiting" 0)) (turn-notice-wakes a)) "the holder's notice waits for a wake")
          (is (equal '("turn-notice" "rally-notice") (sort (inbox-kinds alice) #'string>)))
          (is (zerop (pomo:query "select count(*) from deliveries where recipient = $1" (id-text b)
                                 :single))))))))

(test a-referee-pass-settles-the-old-holders-waiting-notice-unneeded-and-never-wakes-it-RV-044-F-1-RV-042-F-10
  "An answer that names the other party passes the turn: the old holder's turn notice, still
waiting, is settled `unneeded` with no attempt at a wake (RV-044 F-1, RV-042 F-10), and the new holder
has one."
  (with-referee-broker (broker directory log stub)
    (let ((a (make-refereed-live broker directory stub "alice"))
          (b (make-refereed-live broker directory stub "bob")))
      (with-greeted (directory (alice a) (bob b))
        (let ((rally (open-and-bind stub alice b)))
          (is (equal '(("waiting" 0)) (turn-notice-wakes a)))
          (setf (stub-referee-answer stub) (referee-answer "responder"))
          (ask alice "send" "to" (id-text b) "text" "done?")
          (await-referee-run stub 2)
          (wait-until (lambda () (view-shows-p (read-rally-view rally) :holder (id-text b))))
          (is (equal '(("unneeded" 0)) (turn-notice-wakes a)) "the old holder's notice is unneeded")
          (is (equal '(("waiting" 0)) (turn-notice-wakes b)) "the new holder's notice waits"))))))

(test the-referee-gets-exactly-its-path-and-the-reference-in-the-rallys-worktree
  "argv[0] is the referee's path, there is one argument, the reference, and the directory is the
worktree of the rally."
  (with-referee-broker (broker directory log stub)
    (let ((a (make-refereed-live broker directory stub "alice"))
          (b (make-refereed-live broker directory stub "bob")))
      (with-greeted (directory (alice a) (bob b))
        (open-and-bind stub alice b)
        (is (equal `((,(stub-referee-path stub) "1" "RV-042" ,(stub-referee-worktree stub)))
                   (referee-invocations stub)))))))

;;; The stop guard against real runs (VT-4, EX-8)

(defun stop-poll (client attempt)
  "The hold and pending flags of the answer to a stop-check of ATTEMPT by CLIENT."
  (let ((value (value-of (ask client "stop-check" "attempt" attempt))))
    (list (get-field value "hold") (get-field value "pending"))))

(defun check-pending-polls (client attempt rally stub asked)
  "Check that ten polls of ATTEMPT by CLIENT answer pending, and ask nothing: the rally is still at
generation ASKED, asks no follow-up, and the stub has as many runs as ASKED."
  (loop repeat 10
        do (is (equal '(nil t) (stop-poll client attempt)) "a poll of a pending attempt"))
  (is (view-shows-p (read-rally-view rally) :asked asked :ask-again-p nil))
  (is (= asked (length (referee-invocations stub))) "the polls started no run"))

(test a-fast-referee-resolves-a-stop-attempt-on-the-next-poll-and-charges-one-refusal-over-ten-polls
  "The first stop-check of an attempt asks the referee, which holds the turn on: the next poll is the
refusal, and ten polls charge one refusal."
  (with-referee-broker (broker directory log stub)
    (let ((a (make-refereed-live broker directory stub "alice"))
          (b (make-refereed-live broker directory stub "bob")))
      (with-greeted (directory (alice a) (bob b))
        (let ((rally (open-and-bind stub alice b))
              (attempt (next-request-id)))
          (is (equal '(nil t) (stop-poll alice attempt)) "the first request is pending")
          (wait-until (lambda () (view-shows-p (read-rally-view rally) :answered 2)))
          (loop repeat 10
                do (is (equal '(t nil) (stop-poll alice attempt)) "refused, once resolved"))
          (is (view-shows-p (read-rally-view rally) :refusals 1 :asked 2))
          (is (= 2 (length (referee-invocations stub))) "one run for the attempt"))))))

(test a-slow-referee-is-asked-once-and-the-polls-answer-pending-until-that-run-answers
  "A run held on its latch is asked once, whatever the polls; its stop-check target is the generation after the
asked one; the polls answer pending until that run answers, and then the attempt is refused."
  (with-referee-broker (broker directory log stub :latched t :limit 20)
    (let ((a (make-refereed-live broker directory stub "alice"))
          (b (make-refereed-live broker directory stub "bob")))
      (with-greeted (directory (alice a) (bob b))
        (let ((rally (open-and-bind stub alice b))
              (attempt (next-request-id)))
          (is (equal '(nil t) (stop-poll alice attempt)))
          (await-referee-run stub 2)
          (is (view-shows-p (read-rally-view rally) :asked 2 :answered 1) "the target is generation 2")
          (check-pending-polls alice attempt rally stub 2)
          (release-referee-run stub 2)
          (wait-until (lambda () (view-shows-p (read-rally-view rally) :answered 2)))
          (is (equal '(t nil) (stop-poll alice attempt)))
          (is (view-shows-p (read-rally-view rally) :refusals 1)))))))

(test a-run-started-before-an-attempt-does-not-resolve-it-RV-042-F-1
  "An attempt made while a run is outstanding targets the generation after it: that run's answer
leaves it pending, and only the run asked for the attempt resolves it (RV-042 F-1)."
  (with-referee-broker (broker directory log stub :latched t :limit 20)
    (let ((a (make-refereed-live broker directory stub "alice"))
          (b (make-refereed-live broker directory stub "bob")))
      (with-greeted (directory (alice a) (bob b))
        (let ((rally (open-and-bind stub alice b))
              (attempt (next-request-id)))
          (ask alice "send" "to" (id-text b) "text" "done?") ; asks generation 2
          (await-referee-run stub 2)
          (is (equal '(nil t) (stop-poll alice attempt)))
          (is (view-shows-p (read-rally-view rally) :asked 2 :answered 1 :ask-again-p t)
              "the attempt waits behind the run that started before it")
          (release-referee-run stub 2)
          (await-referee-run stub 3)
          (is (view-shows-p (read-rally-view rally) :asked 3 :answered 2))
          (check-pending-polls alice attempt rally stub 3)
          (release-referee-run stub 3)
          (wait-until (lambda () (view-shows-p (read-rally-view rally) :answered 3)))
          (is (equal '(t nil) (stop-poll alice attempt)))
          (is (view-shows-p (read-rally-view rally) :refusals 1)))))))

;;; Cleanup (VT-7, EX-9)

(define-condition unwound (error) ()
  (:documentation "What a test signals to leave its fixture early."))

(test a-test-unwound-before-its-latch-is-released-leaves-no-child-process-and-no-answer-thread-RV-045-F-29
  "The fixture's UNWIND-PROTECT stops the broker before it releases the latch: STOP-BROKER sets the
flag that ends a run still held on its latch, and joins its thread, so when it returns no referee
thread and no process of the run are left, and the run has answered nothing (RV-045 F-29)."
  (let ((at-stop (make-notes)) (pid nil) (log nil))
    (call-with-wrapper
     'stop-broker
     (lambda (stop broker)
       (prog1 (funcall stop broker)
         (note (list (referee-threads) (probe-file (format nil "/proc/~D" pid))) at-stop)))
     (lambda ()
       (handler-case
           (with-referee-broker (broker directory broker-log stub :latched t)
             (let ((a (make-refereed-live broker directory stub "alice"))
                   (b (make-refereed-live broker directory stub "bob")))
               (with-greeted (directory (alice a))
                 (is (rally-of (open-refereed alice b)))
                 (setf pid (await-referee-run stub 1)
                       log broker-log)
                 (error 'unwound))))
         (unwound () nil))))
    (is (equal '((nil nil)) (car at-stop))
        "when STOP-BROKER returns, no referee thread and no leader process: ~S" (car at-stop))
    (is (wait-until (lambda () (process-group-gone-p pid))) "no process of the run is left")
    (is (notany (lambda (line) (or (search "referee-answered" line) (search "referee-faulted" line)
                                   (search "did not stop" line)))
                (car log))
        "the run answered nothing")))

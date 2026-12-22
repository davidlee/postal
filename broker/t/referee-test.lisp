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

;;; Restart and stop (VT-2 and VT-3: EX-2, EX-3, EX-4). The next broker is a restart: it reads the
;;; store that the first one left, and has none of its claims.

(defun claim-of (broker rally)
  "The generation of RALLY that BROKER has claimed, or NIL."
  (sb-thread:with-mutex ((postal-broker/broker::broker-lock broker))
    (values (gethash rally (postal-broker/broker::broker-claims broker)))))

(defun refereed-rally (broker directory stub &key (bind t))
  "The ID of a rally of two new launches refereed by STUB, which its first run has bound, or, with
BIND NIL, whose first run is ready and held on its latch. The launches' clients have gone."
  (let ((a (make-refereed-live broker directory stub "alice"))
        (b (make-refereed-live broker directory stub "bob")))
    (prog1 (with-greeted (directory (alice a))
             (if bind
                 (open-and-bind stub alice b)
                 (prog1 (rally-of (open-refereed alice b))
                   (await-referee-run stub 1))))
      (await-no-connection))))

(defun rally-fault (rally)
  "The code of the last fault of RALLY, or NIL."
  (let ((code (pomo:query "select fault from rallies where id = $1" rally :single)))
    (and (stringp code) code)))

(defun rally-end-reason (rally)
  "The end reason of RALLY, a word, or NIL while it lives."
  (let ((reason (pomo:query "select end_reason from rallies where id = $1" rally :single)))
    (and (stringp reason) reason)))

(defun answered-nothing-p (log)
  "Whether the lines of LOG show no answer of a run, and no run that outlived the stop."
  (notany (lambda (line) (or (search "referee-answered" line) (search "referee-faulted" line)
                             (search "did not stop" line)))
          (car log)))

(defun check-restart-answers-start-failed (label &key (registered t) start-thread)
  "Bind a rally, then restart with the stub REGISTERED or not and with START-THREAD, a thread
starter, if given. The fresh rally is asked by the next broker's first check, and its run cannot
start: CARRY-OUT commits the start-failed fault itself, which releases the claim (RV-042 F-21), and
the next tick asks nothing. Return the lines that the next broker logged."
  (with-referee-broker (broker directory log stub)
    (let ((rally (refereed-rally broker directory stub))
          (next-log (make-notes)))
      (call-with-next-broker
       broker directory
       (lambda (next)
         (is (view-shows-p (read-rally-view rally) :state :open :asked 2 :answered 2 :faults 1)
             "~A: the fresh ask is answered by its fault" label)
         (is (equal "start-failed" (rally-fault rally)) "~A: start-failed" label)
         (is (null (claim-of next rally)) "~A: the claim is released" label)
         (is (null (tick-rallies next)))
         (is (view-shows-p (read-rally-view rally) :asked 2) "~A: no tick asks again" label)
         (is (= 1 (length (referee-invocations stub))) "~A: the stub never ran again" label))
       :limits (append (stub-limits stub :registered registered)
                       (and start-thread (list :start-thread start-thread)))
       :log (lambda (line) (note line next-log)))
      (car next-log))))

(test a-referee-unregistered-after-a-restart-answers-start-failed-and-releases-the-claim-RV-042-F-21
  "start-failed: a referee name no longer registered after a restart makes CARRY-OUT commit
referee-answered with start-failed itself, a fault that releases the claim (RV-042 F-21)."
  (check-restart-answers-start-failed "unregistered" :registered nil))

(define-condition no-thread (error) ()
  (:documentation "What a thread starter of the tests signals: no thread can be made.")
  (:report "no thread can be made for this run"))

(test a-thread-starter-that-signals-answers-start-failed-and-releases-the-claim-RV-042-F-21
  "start-failed: a thread starter, the MAKE-BROKER key that makes each run's thread, that signals
makes CARRY-OUT commit referee-answered with start-failed itself, which releases the claim
(RV-042 F-21). The log says why."
  (let ((lines (check-restart-answers-start-failed
                "thread starter"
                :start-thread (lambda (function name)
                                (declare (ignore function name))
                                (error 'no-thread)))))
    (is (some (lambda (line) (search "no thread can be made for this run" line)) lines)
        "the log says why: ~S" lines)))

(test a-failed-answer-change-is-logged-drops-the-claim-and-the-tick-restarts-the-run
  "When the change of a run's answer fails, the failure is logged and the claim dropped, so the
outstanding generation has no claim, and the tick's restart asks it again (DEC-061)."
  (with-referee-broker (broker directory log stub :latched t)
    (let ((rally (refereed-rally broker directory stub :bind nil)))
      (call-with-failure 'postal-broker/broker::referee-answered-input
                         (lambda ()
                           (release-referee-run stub 1)
                           (wait-until (lambda () (null (claim-of broker rally))))))
      (is (some (lambda (line) (logged-p line rally "referee-answer failed" *failure*)) (car log)))
      (is (view-shows-p (read-rally-view rally) :state :binding :asked 1 :answered 0))
      (is (null (tick-rallies broker)))
      (await-referee-run stub 2)
      (is (view-shows-p (read-rally-view rally) :asked 1) "the same generation, asked again")
      (release-referee-run stub 2)
      (wait-until (lambda () (view-shows-p (read-rally-view rally) :state :open :answered 1))))))

(test after-a-restart-each-fresh-rally-is-asked-once
  "fresh: the next broker's first check asks each live rally with a referee, which leaves the fresh
set at that tick. The next ticks ask nothing, while the run lasts or after it has answered."
  (with-referee-broker (broker directory log stub :latched t)
    (let ((rally (refereed-rally broker directory stub)))
      (call-with-next-broker
       broker directory
       (lambda (next)
         (await-referee-run stub 2)
         (is (view-shows-p (read-rally-view rally) :asked 2 :answered 1) "the fresh rally is asked")
         (is (null (tick-rallies next)))
         (is (view-shows-p (read-rally-view rally) :asked 2 :ask-again-p nil)
             "a tick while the run lasts asks nothing")
         (release-referee-run stub 2)
         (wait-until (lambda () (view-shows-p (read-rally-view rally) :answered 2)))
         (is (null (tick-rallies next)))
         (is (view-shows-p (read-rally-view rally) :asked 2) "nor a tick after its answer")
         (is (= 2 (length (referee-invocations stub)))))
       :limits (stub-limits stub)))))

(test a-stop-broker-during-a-latched-run-stores-no-answer-and-call-with-next-broker-asks-it-again
  "stop-broker during a run held on its latch returns within the join limit and stores no answer.
The generation is outstanding with no claim, so the next start, call-with-next-broker, asks that
same generation again (DEC-061), and that run's answer binds the rally."
  (with-referee-broker (broker directory log stub :latched t)
    (let ((rally (refereed-rally broker directory stub :bind nil))
          (start (get-internal-real-time)))
      (stop-broker broker)
      (is (< (- (get-internal-real-time) start) (* +join-limit+ internal-time-units-per-second))
          "the stop returns within the join limit")
      (is (view-shows-p (read-rally-view rally) :state :binding :asked 1 :answered 0))
      (is (answered-nothing-p log) "the killed run answered nothing")
      (call-with-next-broker
       broker directory
       (lambda (next)
         (declare (ignore next))
         (await-referee-run stub 2)
         (is (view-shows-p (read-rally-view rally) :asked 1) "the same generation, asked again")
         (release-referee-run stub 2)
         (wait-until (lambda () (view-shows-p (read-rally-view rally) :state :open :answered 1))))
       :limits (stub-limits stub)))))

;;; Faults and the timer (VT-1, EX-1; design section 5, DEC-053, DEC-048). A start failure has its
;;; tests above: the unregistered name and the signalling starter.

(defun send-to-ask (client other generation stub)
  "Have the holder CLIENT message OTHER, which asks the referee for GENERATION, and wait until the
stub has started its run."
  (ask client "send" "to" (id-text other) "text" "done?")
  (await-referee-run stub generation))

(defparameter *fault-matrix*
  `((:exit-nonzero "exit-nonzero" :behaviour "exit 3")
    (:signal "exit-nonzero" :behaviour "kill -9 $$")
    (:too-long "too-long" :behaviour "head -c 70000 /dev/zero | tr '\\0' x")
    (:bad-json "bad-json" :behaviour "echo 'not json'")
    (:bad-shape "bad-shape" :behaviour "echo '{\"turn\": 1}'")
    (:not-a-party "not-a-party" :answer ,(referee-answer "nobody"))
    (:roles-differ "roles-differ" :answer ,(referee-answer "x" :parties '("x" "y"))))
  "Each case: a name, the fault code that the rally records, and the :BEHAVIOUR (shell text) or the
:ANSWER that makes the stub produce it. A signal, as an exit that is not 0, is exit-nonzero.")

(test each-fault-of-a-run-holds-the-turn-and-records-its-code-and-a-good-answer-clears-it
  "exit-nonzero (also by a signal), too-long (over 64 KiB), bad-json, bad-shape, not-a-party and
roles-differ: each is recorded as the rally's fault, as one in :faults, and holds the turn with the
rally still open. A good answer then resets the count and clears the fault."
  (with-referee-broker (broker directory log stub)
    (let ((a (make-refereed-live broker directory stub "alice"))
          (b (make-refereed-live broker directory stub "bob")))
      (with-greeted (directory (alice a) (bob b))
        (let ((rally (open-and-bind stub alice b))
              (generation 1))
          (flet ((round-of ()
                   (send-to-ask alice b (incf generation) stub)
                   (wait-until (lambda ()
                                 (view-shows-p (read-rally-view rally) :answered generation)))))
            (loop for (name code . settings) in *fault-matrix*
                  do (setf (stub-referee-behaviour stub) (getf settings :behaviour)
                           (stub-referee-answer stub) (or (getf settings :answer) *raiser-turn*))
                     (round-of)
                     (is (equal code (rally-fault rally)) "~A: the code" name)
                     (is (view-shows-p (read-rally-view rally) :state :open :faults 1
                                                               :holder (id-text a))
                         "~A: one fault, the turn held" name)
                     (setf (stub-referee-behaviour stub) nil
                           (stub-referee-answer stub) *raiser-turn*)
                     (round-of)
                     (is (view-shows-p (read-rally-view rally) :faults 0)
                         "~A: a good answer resets the count" name)
                     (is (null (rally-fault rally)) "~A: and clears the fault" name))))))))

(test a-run-that-outlasts-its-limit-answers-timeout-and-its-process-group-is-reaped
  "timeout: a run held on its latch past the 0.5 s limit is answered by the fault `timeout`, and no
process of its group is left."
  (with-referee-broker (broker directory log stub :latched t :limit 0.5)
    (let* ((rally (refereed-rally broker directory stub :bind nil))
           (pid (await-referee-run stub 1)))
      (wait-until (lambda () (view-shows-p (read-rally-view rally) :answered 1 :faults 1)))
      (is (equal "timeout" (rally-fault rally)))
      (is (view-shows-p (read-rally-view rally) :state :binding))
      (is (wait-until (lambda () (process-group-gone-p pid))) "the group is reaped"))))

(defun fault-and-retry (broker rally stub generation)
  "Make the stub run GENERATION of RALLY, which is due for the timer, with what it is set to do, and
wait for its answer. The rally ages 60 s first, and one tick asks."
  (age-rally rally 60)
  (is (null (tick-rallies broker)))
  (await-referee-run stub generation)
  (wait-until (lambda () (view-shows-p (read-rally-view rally) :answered generation))))

(test three-faults-in-a-row-end-the-rally-faulted-and-a-good-answer-between-them-restarts-the-count
  "A faulted binding is retried by the 60 s timer (RV-042 F-11): two faults, a good answer that binds
the rally and resets the count, then two more faults keep it open, and a third in a row ends it
:faulted. Each retry is the timer's, found by ageing the rally."
  (with-referee-broker (broker directory log stub)
    (setf (stub-referee-behaviour stub) "exit 3")
    (let* ((a (make-refereed-live broker directory stub "alice"))
           (b (make-refereed-live broker directory stub "bob"))
           (rally (with-greeted (directory (alice a))
                    (rally-of (open-refereed alice b)))))
      (await-no-connection)
      (wait-until (lambda () (view-shows-p (read-rally-view rally) :answered 1 :faults 1)))
      (is (view-shows-p (read-rally-view rally) :state :binding))
      (fault-and-retry broker rally stub 2)
      (is (view-shows-p (read-rally-view rally) :state :binding :faults 2))
      (setf (stub-referee-behaviour stub) nil)
      (fault-and-retry broker rally stub 3)
      (is (view-shows-p (read-rally-view rally) :state :open :faults 0) "a good answer binds it")
      (setf (stub-referee-behaviour stub) "exit 3")
      (fault-and-retry broker rally stub 4)
      (fault-and-retry broker rally stub 5)
      (is (view-shows-p (read-rally-view rally) :state :open :faults 2))
      (fault-and-retry broker rally stub 6)
      (is (view-shows-p (read-rally-view rally) :state :ended))
      (is (equal "faulted" (rally-end-reason rally)) "three in a row: :faulted")
      (age-rally rally 60)
      (is (null (tick-rallies broker)))
      (is (= 6 (length (referee-invocations stub))) "an ended rally is not asked again"))))

(defun set-rally-state (rally state)
  "Move the stored RALLY to STATE, a state word of an open rally, keeping its holder."
  (pomo:execute "update rallies set state = $2 where id = $1" rally state))

(test the-timer-finds-a-silent-pass-and-a-silent-over-in-open-paused-and-stalled-rallies
  "The referee said nothing while the rally was waiting: 60 s after its last answer, the tick asks
again and finds the pass (the holder changes), or over (the rally ends :over). The 60 s are the
ageing of the rally, in each of the states open, paused and stalled."
  (with-referee-broker (broker directory log stub)
    (loop for state in '("open" "paused" "stalled")
          do (let* ((rally (refereed-rally broker directory stub))
                    (holder (pomo:query "select holder from rallies where id = $1" rally :single))
                    (other (pomo:query "select launch from rally_parties where rally = $1 and launch <> $2"
                                       rally holder :single)))
               (set-rally-state rally state)
               (setf (stub-referee-answer stub) (referee-answer "responder"))
               (age-rally rally 60)
               (is (null (tick-rallies broker)))
               (wait-until (lambda () (view-shows-p (read-rally-view rally) :holder other)))
               (is (view-shows-p (read-rally-view rally) :holder other)
                   "~A: the silent pass is found" state)
               (setf (stub-referee-answer stub) (referee-answer "responder" :over t))
               (age-rally rally 60)
               (is (null (tick-rallies broker)))
               (wait-until (lambda () (view-shows-p (read-rally-view rally) :state :ended)))
               (is (equal "over" (rally-end-reason rally)) "~A: the silent over is found" state)
               (setf (stub-referee-answer stub) *raiser-turn*)))))

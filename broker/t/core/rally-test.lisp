(in-package #:postal-broker/core/tests)
(in-suite :core)

;;;; The rally view: only its shape. It holds no rules yet (SL-008 PHASE-01 EX-3, VT-5).

(defun rally-party-fixture (&rest changes)
  "A party; CHANGES, put first, replace the defaults."
  (apply #'make-rally-party (append changes '(:launch "postal.14@1-1" :name "postal.14" :opener-p t))))

(defun rally-view-fixture (&rest changes)
  "A rally view; CHANGES, put first, replace the defaults."
  (apply #'make-rally-view
         (append changes '(:id "3f9a21c0-0000-4000-8000-000000000001" :state :open :round-limit 20))))

(test a-rally-view-holds-every-slot-of-the-design ; EX-3
  (let* ((attempt (make-stop-attempt :id "a1" :hold 2 :generation 7 :age 1.5d0 :outcome :refused))
         (party (rally-party-fixture :label "raiser" :act-age 3 :turn-age 4.5d0
                                     :holder-attempt attempt))
         (view (rally-view-fixture :referee "doctrine-rv" :reference "RV-042" :passes 3
                                   :holder "postal.14@1-1" :parties (list party)
                                   :notice "d1" :notice-age 12 :notice-seen-p t
                                   :stop-allowed-since-notice-p t :refusals 1 :nudges 2
                                   :asked 5 :answered 4 :answered-age 9 :ask-again-p t
                                   :faults 1)))
    (is (equal '("a1" 2 7 1.5d0 :refused)
               (list (stop-attempt-id attempt) (stop-attempt-hold attempt)
                     (stop-attempt-generation attempt) (stop-attempt-age attempt)
                     (stop-attempt-outcome attempt))))
    (is (equal '("postal.14@1-1" "postal.14" t "raiser" 3 4.5d0)
               (list (rally-party-launch party) (rally-party-name party)
                     (rally-party-opener-p party) (rally-party-label party)
                     (rally-party-act-age party) (rally-party-turn-age party))))
    (is (eq attempt (rally-party-holder-attempt party)))
    (is (equal '("3f9a21c0-0000-4000-8000-000000000001" :open "doctrine-rv" "RV-042" 20 3
                 "postal.14@1-1" "d1" 12 t t 1 2 5 4 9 t 1)
               (list (rally-view-id view) (rally-view-state view) (rally-view-referee view)
                     (rally-view-reference view) (rally-view-round-limit view)
                     (rally-view-passes view) (rally-view-holder view) (rally-view-notice view)
                     (rally-view-notice-age view) (rally-view-notice-seen-p view)
                     (rally-view-stop-allowed-since-notice-p view) (rally-view-refusals view)
                     (rally-view-nudges view) (rally-view-asked view) (rally-view-answered view)
                     (rally-view-answered-age view) (rally-view-ask-again-p view)
                     (rally-view-faults view))))
    (is (equal (list party) (rally-view-parties view)))))

(test a-rally-view-starts-at-its-defaults ; EX-3
  (let ((view (rally-view-fixture)))
    (is (equal '(0 nil nil nil nil nil 0 0 0 0 nil nil 0)
               (list (rally-view-passes view) (rally-view-holder view) (rally-view-notice view)
                     (rally-view-notice-seen-p view)
                     (rally-view-stop-allowed-since-notice-p view)
                     (rally-view-ask-again-p view) (rally-view-refusals view)
                     (rally-view-nudges view) (rally-view-asked view) (rally-view-answered view)
                     (rally-view-notice-age view) (rally-view-answered-age view)
                     (rally-view-faults view))))
    (is (null (rally-view-parties view)))))

(test the-rally-view-structures-refuse-what-their-slots-do-not-allow ; EX-3
  (is (refuses-p #'make-rally-view '(:id "x" :round-limit 20)))        ; no state
  (is (refuses-p #'rally-view-fixture '(:state :running)))
  (is (refuses-p #'rally-view-fixture '(:round-limit 0)))
  (is (refuses-p #'rally-view-fixture '(:passes -1)))
  (is (refuses-p #'make-rally-party '(:launch "l" :name "n")))         ; no opener flag
  (is (refuses-p #'rally-party-fixture '(:holder-attempt "an attempt")))
  (is (refuses-p #'make-stop-attempt '(:id "a" :hold 0 :age 1 :outcome :pending))))

;;;; The time-independent rules (SL-008 PHASE-03): the open, §2's table, passes, ends, notices, the
;;;; referee's answer and the closes. Each test names the exit criterion and the RV-042 finding it
;;;; witnesses. Pure: no clock, no database.

;;; Fixtures

(defparameter *alice* "postal.14@1707857-1797296380")
(defparameter *bob* "postal.17@1707950-1797296450")
(defparameter *the-rally* "3f9a21c0-0000-4000-8000-000000000001")

(defun minted (n)
  "The pair (MESSAGE . DELIVERY) of a notice that was given its IDs before the decision."
  (cons (format nil "00000000-0000-4000-8000-0000000001~2,'0D" n)
        (format nil "00000000-0000-4000-8000-0000000002~2,'0D" n)))

(defun reads-fixture (&key wakes pending)
  "The reads of a pass or an end: the old holder's open WAKES, whether its notice is PENDING, and two
minted notices."
  (make-rally-reads :open-wakes wakes :notice-pending-p pending
                    :notices (list (minted 1) (minted 2))))

(defun waiting-wake (delivery)
  (make-wake :delivery delivery :status :waiting :attempts 0 :seen-p nil))

(defun parties-fixture (&key labels)
  "The opener postal.14 and postal.17, with the labels raiser and responder when LABELS."
  (list (rally-party-fixture :launch *alice* :name "postal.14" :opener-p t
                             :label (and labels "raiser"))
        (rally-party-fixture :launch *bob* :name "postal.17" :opener-p nil
                             :label (and labels "responder"))))

(defun referee-rally (&rest changes)
  "An open rally with the referee doctrine-rv, held by the opener."
  (apply #'rally-view-fixture
         (append changes
                 (list :id *the-rally* :holder *alice* :referee "doctrine-rv" :reference "RV-042"
                       :parties (parties-fixture :labels t) :notice "d-notice" :asked 1 :answered 1))))

(defun plain-rally (&rest changes)
  "An open rally with no referee, held by the opener."
  (apply #'rally-view-fixture
         (append changes
                 (list :id *the-rally* :holder *alice* :parties (parties-fixture)))))

(defun bodies-named (name bodies)
  (remove name bodies :key #'first :test-not #'eq))

(defun body-named (name bodies)
  (first (bodies-named name bodies)))

(defun fact-value (name key bodies)
  (getf (rest (body-named name bodies)) key))

(defun names-of (bodies)
  (mapcar #'first bodies))

(defun outcome-code (outcome)
  "The code of a refusal, or the word accepted."
  (if (eq (first outcome) :refused) (second outcome) :accepted))

(defun outcome-value (outcome key)
  "The KEY of the JSON value of an accepted outcome."
  (gethash key (third outcome)))

;;; open-answer (EX-1, VT-1)

(defun open-launch-fixture (address &rest changes)
  (apply #'make-open-launch
         (append changes (list :address address :standing :live :project "postal"
                               :confinement "unjailed" :worktree "/tmp/wt" :busy-p nil))))

(defun open-request (&rest changes)
  "A rally-open to *bob*; CHANGES replace its slots by key: :limit :referee :reference :mine :theirs."
  (flet ((slot (key default) (if (member key changes) (getf changes key) default)))
    (make-rally-open *the-rally* (make-hash-table :test #'equal) (launch-id-from *bob*)
                     (slot :limit nil) (slot :referee nil) (slot :reference nil)
                     (slot :mine nil) (slot :theirs nil))))

(defun referee-open-request (&rest changes)
  (apply #'open-request (append changes '(:referee "doctrine-rv" :reference "RV-042"
                                          :mine "raiser" :theirs "responder"))))

(defun open-reads-fixture (&key (caller (open-launch-fixture *alice*))
                             (other (open-launch-fixture *bob*))
                             (referees '("doctrine-rv")))
  (make-open-reads :caller caller :other other :referees referees :rally *the-rally*))

(defun open-code (request &rest reads)
  (outcome-code (open-answer request (apply #'open-reads-fixture reads))))

(test open-answer-refuses-bad-referee-fields-first ; EX-1, VT-1, rule 1
  ;; Only a protocol that skipped its own checks reaches these: the struct allows them.
  (is (eq :bad-message (open-code (open-request :referee "doctrine-rv"))))
  (is (eq :bad-message (open-code (referee-open-request :reference "bad ref"))))
  (is (eq :bad-message (open-code (referee-open-request :mine "Raiser"))))
  (is (eq :bad-message (open-code (referee-open-request :theirs "raiser"))))
  (is (eq :bad-message (open-code (referee-open-request :referee "Doctrine RV"))))
  (is (refuses-p #'open-request '(:limit 21)))       ; a limit outside 1 to 20 never parses
  (is (refuses-p #'open-request '(:limit 0)))
  ;; the first rule beats every later one
  (is (eq :bad-message (open-code (open-request :referee "x")
                                  :other nil :referees '()))))

(test open-answer-refuses-a-retired-caller ; EX-1
  (is (eq :retired (open-code (open-request)
                              :caller (open-launch-fixture *alice* :standing :retired)))))

(test open-answer-refuses-an-unknown-self-or-foreign-launch ; EX-1, VT-1, rule 2, RV-042 F-7
  (is (eq :no-such-launch (open-code (open-request) :other nil)))
  (is (eq :no-such-launch (open-code (open-request)
                                     :other (open-launch-fixture *bob* :standing :retired))))
  (is (eq :bad-message (open-code (open-request)
                                  :other (open-launch-fixture *alice*))))
  ;; other-project, with and without a referee
  (let ((other (open-launch-fixture *bob* :project "other")))
    (is (eq :other-project (open-code (open-request) :other other)))
    (is (eq :other-project (open-code (referee-open-request) :other other)))))

(test open-answer-refuses-a-launch-in-a-live-rally-on-either-side ; EX-1, VT-1, RV-042 F-6
  (is (eq :rally-busy (open-code (open-request)
                                 :caller (open-launch-fixture *alice* :busy-p t))))
  (is (eq :rally-busy (open-code (open-request)
                                 :other (open-launch-fixture *bob* :busy-p t)))))

(test open-answer-refuses-a-jailed-caller-naming-an-unjailed-launch ; EX-1, VT-1, rule 4
  (let ((jailed (open-launch-fixture *alice* :confinement "jailed")))
    (is (eq :jail-upwards (open-code (open-request) :caller jailed)))
    (is (eq :accepted (open-code (open-request) :caller jailed
                                 :other (open-launch-fixture *bob* :confinement "jailed"))))
    (is (eq :accepted (open-code (open-request)           ; downwards: an unjailed opener may name a jailed launch
                                 :other (open-launch-fixture *bob* :confinement "jailed"))))))

(test open-answer-refuses-an-unregistered-referee-and-different-worktrees ; EX-1, VT-1, rules 5, 6
  (is (eq :no-such-referee (open-code (referee-open-request) :referees '("other-referee"))))
  (is (eq :worktree-differs (open-code (referee-open-request)
                                       :other (open-launch-fixture *bob* :worktree "/tmp/elsewhere"))))
  (is (eq :accepted (open-code (open-request)           ; without a referee the worktree does not matter
                               :other (open-launch-fixture *bob* :worktree "/tmp/elsewhere")))))

(test open-answer-refuses-in-the-design-s-order ; EX-1, VT-1: each pair, the earlier rule wins
  (let ((busy-foreign (open-launch-fixture *bob* :project "other" :busy-p t))
        (busy-unjailed (open-launch-fixture *bob* :busy-p t))
        (jailed (open-launch-fixture *alice* :confinement "jailed"))
        (elsewhere (open-launch-fixture *bob* :worktree "/tmp/elsewhere")))
    (is (eq :other-project (open-code (open-request) :other busy-foreign)))       ; 2 before 3
    (is (eq :rally-busy (open-code (open-request) :caller jailed :other busy-unjailed))) ; 3 before 4
    (is (eq :jail-upwards (open-code (referee-open-request) :caller jailed
                                     :referees '())))                              ; 4 before 5
    (is (eq :no-such-referee (open-code (referee-open-request) :other elsewhere
                                        :referees '())))))                        ; 5 before 6

(test open-answer-accepts-without-a-referee-as-open-with-the-opener-holding ; EX-1, VT-1
  (let* ((outcome (open-answer (open-request) (open-reads-fixture)))
         (bodies (second outcome))
         (opened (rest (body-named :rally-opened bodies))))
    (is (eq :accepted (first outcome)))
    (is (equal '(:rally-opened) (names-of bodies)))
    (is (equal (list *the-rally* :open nil nil nil "postal" 20 *alice*)
               (mapcar (lambda (key) (getf opened key))
                       '(:rally :state :referee :reference :worktree :project :round-limit
                         :holder))))
    (is (equal (list (list :launch *alice* :opener t :label nil)
                     (list :launch *bob* :opener nil :label nil))
               (getf opened :parties)))
    (is (equal (list *the-rally* "open")
               (list (outcome-value outcome "rally") (outcome-value outcome "state"))))
    (is (null (fourth outcome)))          ; no referee to ask
    (is (= 5 (getf (rest (body-named :rally-opened
                                     (second (open-answer (open-request :limit 5)
                                                          (open-reads-fixture)))))
                   :round-limit)))))

(test open-answer-accepts-with-a-referee-as-binding-and-asks ; EX-1, VT-1
  (let* ((outcome (open-answer (referee-open-request) (open-reads-fixture)))
         (bodies (second outcome))
         (opened (rest (body-named :rally-opened bodies))))
    (is (equal '(:rally-opened :referee-asked) (names-of bodies)))
    (is (equal (list :binding "doctrine-rv" "RV-042" "/tmp/wt" nil)
               (mapcar (lambda (key) (getf opened key))
                       '(:state :referee :reference :worktree :holder))))
    (is (equal (list (list :launch *alice* :opener t :label "raiser")
                     (list :launch *bob* :opener nil :label "responder"))
               (getf opened :parties)))
    (is (equal (list *the-rally* 1) (list (fact-value :referee-asked :rally bodies)
                                         (fact-value :referee-asked :generation bodies))))
    (is (equal (list (list :ask-referee *the-rally* 1)) (fourth outcome)))
    (is (equal "binding" (outcome-value outcome "state")))))

;;; The transition table (EX-2, VT-2)

(defun answer-event (turn &key over (parties '("raiser" "responder")))
  (list :answer :turn turn :over over :parties parties))

(defun binding-rally (&rest changes)
  (apply #'referee-rally (append changes (list :state :binding :holder nil :notice nil
                                               :asked 1 :answered 0))))

(defun decision (view event)
  "The transition of EVENT as a list: kind, then what it names."
  (multiple-value-list (transition view event)))

(test rule-1-party-gone-ends-any-live-rally ; EX-2, VT-2
  (dolist (state '(:binding :open :paused :stalled))
    (is (equal '(:end :party-gone) (decision (referee-rally :state state) '(:party-gone))) "~S" state)))

(test rule-2-the-human-s-stop-ends-stopped ; EX-2, VT-2
  (is (equal '(:end :stopped) (decision (binding-rally) '(:stop))))
  (is (equal '(:end :stopped) (decision (referee-rally :state :stalled) '(:stop)))))

(test rule-3-a-party-s-close-ends-closed ; EX-2, VT-2
  (is (equal '(:end :closed) (decision (binding-rally) '(:close))))
  (is (equal '(:end :closed) (decision (plain-rally) '(:close)))))

(test rule-4-the-third-fault-in-a-row-ends-faulted ; EX-2, VT-2, RV-042 F-22
  (is (equal '(:unchanged) (decision (referee-rally :faults 0) '(:fault))))
  (is (equal '(:unchanged) (decision (referee-rally :faults 1) '(:fault))))
  (is (equal '(:end :faulted) (decision (referee-rally :faults 2) '(:fault))))
  (is (equal '(:end :faulted) (decision (binding-rally :faults 2) '(:fault)))))

(test rule-5-an-over-answer-while-binding-is-refused-already-over ; EX-2, VT-2, :over
  (is (equal '(:end :refused :already-over)
             (decision (binding-rally) (answer-event nil :over t)))))

(test rule-6-answer-with-other-labels-while-binding-is-refused-roles-differ ; EX-2, VT-2
  (is (equal '(:end :refused :roles-differ)
             (decision (binding-rally) (answer-event "raiser" :parties '("raiser" "someone")))))
  (is (equal '(:end :refused :already-over)           ; rule 5 comes first
             (decision (binding-rally) (answer-event nil :over t :parties '("x" "y"))))))

(test rule-7-a-good-answer-while-binding-opens-for-the-turn-holder ; EX-2, VT-2
  (is (equal (list :bind *bob*) (decision (binding-rally) (answer-event "responder"))))
  (is (equal (list :bind *alice*) (decision (binding-rally) (answer-event "raiser"))))
  (is (equal '(:unchanged) (decision (binding-rally) '(:message :from "x")))))

(test rule-8-an-over-answer-ends-over-in-every-open-state ; EX-2, VT-2, :over
  (dolist (state '(:open :paused :stalled))
    (is (equal '(:end :over) (decision (referee-rally :state state) (answer-event nil :over t)))
        "~S" state)))

(test rule-9-the-pass-that-completes-the-last-round-ends-limit ; EX-2, VT-2, :limit
  (is (equal (list :pass *bob*) (decision (referee-rally :round-limit 2 :passes 2)
                                          (answer-event "responder"))))
  (is (equal '(:end :limit) (decision (referee-rally :round-limit 2 :passes 3 :holder *bob*)
                                      (answer-event "raiser"))))
  (is (equal '(:end :limit) (decision (plain-rally :round-limit 1 :passes 1 :holder *bob*)
                                      (list :message :from *bob*)))))

(test over-that-is-also-a-pass-ends-over-not-limit ; EX-2, VT-2, :over, :limit
  (is (equal '(:end :over)
             (decision (referee-rally :round-limit 2 :passes 3 :holder *bob*)
                       (answer-event "raiser" :over t)))))

(test rule-10-a-turn-pass-moves-to-the-other-party ; EX-2, VT-2
  (is (equal (list :pass *bob*) (decision (referee-rally) (answer-event "responder"))))
  (is (equal (list :pass *alice*) (decision (referee-rally :holder *bob*) (answer-event "raiser"))))
  (is (equal (list :pass *bob*) (decision (plain-rally) (list :message :from *alice*)))))

(test an-answer-naming-the-current-holder-is-no-pass ; EX-2, VT-2
  (is (equal '(:unchanged) (decision (referee-rally) (answer-event "raiser")))))

(test a-message-passes-only-from-the-holder-without-a-referee ; EX-2, VT-2
  (is (equal '(:unchanged) (decision (plain-rally) (list :message :from *bob*))))
  (is (equal '(:unchanged) (decision (referee-rally) (list :message :from *alice*))))
  (is (equal '(:unchanged) (decision (plain-rally :state :binding :holder nil)
                                     (list :message :from *alice*)))))

(test a-referee-pass-reopens-a-paused-or-a-stalled-rally ; EX-2, VT-2, RV-042 F-3
  (dolist (state '(:paused :stalled))
    (let* ((view (referee-rally :state state))
           (bodies (transition-bodies view (answer-event "responder") (reads-fixture))))
      (is (equal (list :open) (list (fact-value :rally-state-changed :state bodies))) "~S" state)
      (is (equal *bob* (fact-value :turn-passed :holder bodies))))))

(test rule-15-anything-else-is-unchanged-and-an-ended-rally-is-final ; EX-2, EX-4, VT-2
  (is (equal '(:unchanged) (decision (referee-rally) '(:something-else))))
  (dolist (event (list '(:party-gone) '(:stop) '(:close) '(:fault) (answer-event "responder")
                       (answer-event nil :over t)))
    (let ((ended (referee-rally :state :ended :holder nil :notice nil)))
      (is (equal '(:unchanged) (decision ended event)))
      (is (null (transition-bodies ended event (reads-fixture)))))))

(test rule-7-bodies-bind-notify-the-holder-and-tell-the-opener ; EX-2, VT-2
  (let ((bodies (transition-bodies (binding-rally) (answer-event "responder") (reads-fixture))))
    (is (equal '(:rally-bound :message-sent :rally-noticed :message-sent) (names-of bodies)))
    (is (equal *bob* (fact-value :rally-bound :holder bodies)))
    (destructuring-bind (turn bound) (bodies-named :message-sent bodies)
      (is (equal (list "turn-notice" *bob* t (car (minted 1)) (cdr (minted 1)))
                 (mapcar (lambda (key) (getf (rest turn) key))
                         '(:kind :recipient :wake :message :delivery))))
      (is (equal (list "rally-notice" *alice* nil (car (minted 2)))
                 (mapcar (lambda (key) (getf (rest bound) key))
                         '(:kind :recipient :wake :message)))))
    (is (equal (cdr (minted 1)) (fact-value :rally-noticed :delivery bodies)))))

;;; Passes and ends (EX-3, EX-4, VT-3)

(test a-pass-names-the-old-holder-for-the-event-of-the-human-s-tail ; PHASE-09 EX-3
  (let ((bodies (turn-pass-bodies (referee-rally :passes 2) *bob* (reads-fixture))))
    (is (equal *alice* (fact-value :turn-passed :from bodies)) "the old holder")
    (is (equal *bob* (fact-value :turn-passed :holder bodies)) "the new holder")))

(test turn-pass-bodies-settle-the-old-notice-with-see ; EX-3, VT-3, RV-042 F-13
  (let* ((reads (reads-fixture :pending t :wakes (list (waiting-wake "d-notice"))))
         (bodies (turn-pass-bodies (referee-rally :passes 2) *bob* reads)))
    (is (equal '(:turn-passed :message-sent :rally-noticed :delivery-acknowledged
                 :mail-seen :wakes-changed)
               (names-of bodies)))
    (is (equal (list *bob* 3) (list (fact-value :turn-passed :holder bodies)
                                    (fact-value :turn-passed :passes bodies))))
    (is (equal (list *alice* "d-notice")
               (list (fact-value :delivery-acknowledged :launch bodies)
                     (fact-value :delivery-acknowledged :delivery bodies))))
    (is (equal '("d-notice") (fact-value :mail-seen :deliveries bodies)))
    (is (equal (list :unneeded '("d-notice"))
               (list (fact-value :wakes-changed :status bodies)
                     (fact-value :wakes-changed :deliveries bodies))))
    (is (search "round 2/20" (fact-value :message-sent :text bodies)))))

(test turn-pass-bodies-acknowledge-nothing-when-the-old-notice-is-not-pending ; EX-3, VT-3
  (let ((bodies (turn-pass-bodies (referee-rally) *bob* (reads-fixture :pending nil))))
    (is (equal '(:turn-passed :message-sent :rally-noticed) (names-of bodies))))
  (let ((bodies (turn-pass-bodies (referee-rally :notice nil) *bob* (reads-fixture :pending t))))
    (is (equal '(:turn-passed :message-sent :rally-noticed) (names-of bodies)))))

(test the-final-pass-ends-limit-with-no-turn-notice ; EX-3, VT-3, RV-042 F-9
  (let* ((view (referee-rally :round-limit 2 :passes 3 :holder *bob* :notice "d-notice"))
         (bodies (turn-pass-bodies view *alice*
                                   (reads-fixture :pending t :wakes (list (waiting-wake "d-notice"))))))
    (is (equal '(:rally-ended :delivery-acknowledged :mail-seen :wakes-changed
                 :message-sent :message-sent)
               (names-of bodies)))
    (is (equal (list :limit nil 4) (list (fact-value :rally-ended :reason bodies)
                                         (fact-value :rally-ended :refusal bodies)
                                         (fact-value :rally-ended :passes bodies))))
    (is (equal '("rally-notice" "rally-notice")
               (mapcar (lambda (body) (getf (rest body) :kind)) (bodies-named :message-sent bodies))))
    (is (null (bodies-named :turn-passed bodies)))
    (is (null (bodies-named :rally-noticed bodies)))))

(test every-end-settles-the-pending-notice-and-notifies-both-parties ; EX-4, VT-3, RV-042 F-13
  (dolist (reason '(:closed :stopped :over :faulted :party-gone))
    (let ((bodies (end-bodies (referee-rally) reason
                              (reads-fixture :pending t :wakes (list (waiting-wake "d-notice"))))))
      (is (equal '(:rally-ended :delivery-acknowledged :mail-seen :wakes-changed
                   :message-sent :message-sent)
                 (names-of bodies))
          "~S" reason)
      (is (equal (list reason nil 0) (list (fact-value :rally-ended :reason bodies)
                                           (fact-value :rally-ended :refusal bodies)
                                           (fact-value :rally-ended :passes bodies))))
      (is (equal (list *alice* *bob*)
                 (mapcar (lambda (body) (getf (rest body) :recipient))
                         (bodies-named :message-sent bodies))))
      (is (every (lambda (body) (and (string= "rally-notice" (getf (rest body) :kind))
                                     (null (getf (rest body) :wake))))
                 (bodies-named :message-sent bodies))))))

(test a-refused-end-notifies-the-opener-only ; EX-4, VT-3
  (let ((bodies (end-bodies (binding-rally) :refused (reads-fixture) :refusal :already-over)))
    (is (equal '(:rally-ended :message-sent) (names-of bodies)))
    (is (equal (list :refused :already-over)
               (list (fact-value :rally-ended :reason bodies)
                     (fact-value :rally-ended :refusal bodies))))
    (is (equal *alice* (fact-value :message-sent :recipient bodies)))))

(test a-party-gone-end-can-leave-the-notice-to-be-stranded ; EX-4, VT-3
  (let ((bodies (end-bodies (referee-rally) :party-gone
                            (reads-fixture :pending t :wakes (list (waiting-wake "d-notice")))
                            :settle-p nil)))
    (is (equal '(:rally-ended :message-sent :message-sent) (names-of bodies)))))

;;; Asking the referee (EX-5, VT-4)

(test ask-bodies-ask-the-next-generation-when-no-run-is-outstanding ; EX-5, VT-4
  (multiple-value-bind (bodies effects) (ask-bodies (referee-rally :asked 4 :answered 4))
    (is (equal (list (list :referee-asked :rally *the-rally* :generation 5)) bodies))
    (is (equal (list (list :ask-referee *the-rally* 5)) effects))))

(test ask-bodies-mark-ask-again-while-a-run-is-outstanding ; EX-5, VT-4
  (multiple-value-bind (bodies effects) (ask-bodies (referee-rally :asked 5 :answered 4))
    (is (equal (list (list :referee-again :rally *the-rally*)) bodies))
    (is (null effects)))
  (multiple-value-bind (bodies effects)
      (ask-bodies (referee-rally :asked 5 :answered 4 :ask-again-p t))
    (is (null bodies))
    (is (null effects))))

(test ask-bodies-do-nothing-without-a-referee-or-after-the-end ; EX-5, VT-4
  (is (null (ask-bodies (plain-rally))))
  (is (null (ask-bodies (referee-rally :state :ended :holder nil)))))

(test activity-adds-party-acted-to-the-ask ; EX-5, VT-4
  (multiple-value-bind (bodies effects) (activity-bodies (referee-rally) *bob*)
    (is (equal '(:party-acted :referee-asked) (names-of bodies)))
    (is (equal (list *the-rally* *bob*) (list (fact-value :party-acted :rally bodies)
                                             (fact-value :party-acted :launch bodies))))
    (is (equal (list (list :ask-referee *the-rally* 2)) effects)))
  (is (equal '(:party-acted) (names-of (activity-bodies (plain-rally) *alice*)))))

;;; parse-answer (EX-6, VT-4)

(defun parsed (view &key (exit 0) stdout failure)
  "The fault code of parse-answer, or the list (turn over parties) of its answer."
  (multiple-value-bind (answer fault)
      (parse-answer view :exit exit :stdout (and stdout (utf8-octets stdout)) :failure failure)
    (if fault fault (list (referee-answer-turn answer) (referee-answer-over answer)
                          (referee-answer-parties answer)))))

(defun good-json (&optional (turn "responder"))
  (format nil "{\"turn\": ~A, \"over\": false, \"parties\": [\"raiser\", \"responder\"]}"
          (json-string turn)))

(test parse-answer-reads-the-three-fields-and-ignores-the-others ; EX-6, VT-4
  (is (equal '("responder" nil ("raiser" "responder")) (parsed (referee-rally) :stdout (good-json))))
  (is (equal '("raiser" nil ("responder" "raiser"))        ; parties in any order, other fields ignored
             (parsed (referee-rally)
                     :stdout "{\"turn\":\"raiser\",\"over\":false,\"parties\":[\"responder\",\"raiser\"],\"x\":1}")))
  (is (equal '(nil t ("raiser" "responder"))
             (parsed (referee-rally)
                     :stdout "{\"turn\":null,\"over\":true,\"parties\":[\"raiser\",\"responder\"]}"))))

(test parse-answer-names-each-fault ; EX-6, VT-4, RV-042 F-22
  (let ((view (referee-rally)))
    (is (eq :start-failed (parsed view :exit nil :failure :start-failed)))
    (is (eq :timeout (parsed view :exit nil :failure :timeout)))
    (is (eq :too-long (parsed view :exit nil :failure :too-long)))
    (is (eq :exit-nonzero (parsed view :exit 1 :stdout (good-json))))
    (is (eq :bad-json (parsed view :stdout "not json")))
    (is (eq :bad-json (parsed view :stdout "[1,2]")))
    (is (eq :bad-json (parsed view :stdout "")))
    (is (eq :bad-json (nth-value 1 (parse-answer     ; invalid UTF-8 (RV-042 F-22)
                                    view :exit 0
                                         :stdout (concatenated-octets "{\"turn\":\"" '(#xff #xfe)
                                                                      "\"}")))))))

(test parse-answer-refuses-the-wrong-shape ; EX-6, VT-4
  (let ((view (referee-rally)))
    (dolist (stdout '("{}"
                      "{\"turn\":\"raiser\",\"over\":false}"
                      "{\"turn\":null,\"over\":false,\"parties\":[\"raiser\",\"responder\"]}"
                      "{\"turn\":\"raiser\",\"over\":\"no\",\"parties\":[\"raiser\",\"responder\"]}"
                      "{\"turn\":\"raiser\",\"over\":false,\"parties\":[\"raiser\"]}"
                      "{\"turn\":\"raiser\",\"over\":false,\"parties\":[\"raiser\",1]}"
                      "{\"turn\":7,\"over\":false,\"parties\":[\"raiser\",\"responder\"]}"
                      "{\"turn\":\"raiser\",\"over\":false,\"parties\":\"raiser\"}"))
      (is (eq :bad-shape (parsed view :stdout stdout)) "~A" stdout))))

(test parse-answer-checks-the-roles-after-binding ; EX-6, VT-4
  (is (eq :not-a-party (parsed (referee-rally) :stdout (good-json "stranger"))))
  (is (eq :roles-differ
          (parsed (referee-rally)
                  :stdout "{\"turn\":\"raiser\",\"over\":false,\"parties\":[\"raiser\",\"other\"]}")))
  ;; while binding, other labels are rule 6's refusal, not a fault
  (is (equal '("raiser" nil ("raiser" "other"))
             (parsed (binding-rally)
                     :stdout "{\"turn\":\"raiser\",\"over\":false,\"parties\":[\"raiser\",\"other\"]}")))
  (is (eq :not-a-party (parsed (binding-rally) :stdout (good-json "stranger")))))

;;; answered-bodies (EX-6, VT-4)

(defun answered (view generation &rest input)
  "The bodies and effects of answered-bodies for a good or a failed run."
  (multiple-value-list
   (apply #'answered-bodies view generation (reads-fixture) input)))

(defun good-run (&optional (turn "responder"))
  (list :exit 0 :stdout (utf8-octets (good-json turn))))

(test an-answer-applies-only-for-the-outstanding-generation ; EX-6, VT-4, RV-042 F-22
  (let ((view (referee-rally :asked 4 :answered 3)))
    (is (equal '(:referee-answered :turn-passed :message-sent :rally-noticed)
               (names-of (first (apply #'answered view 4 (good-run))))))
    (dolist (generation '(3 5 0))                      ; late, early, stale
      (is (equal '(nil nil) (apply #'answered view generation (good-run))) "~D" generation))
    (is (equal '(nil nil) (apply #'answered (referee-rally :asked 4 :answered 4) 4 (good-run)))) ; duplicate
    (is (equal '(nil nil)
               (apply #'answered (referee-rally :state :ended :holder nil :asked 4 :answered 3)
                      4 (good-run))))))

(test a-good-answer-resets-the-fault-count-and-holds-when-it-names-the-holder ; EX-6, VT-4
  (let ((bodies (first (apply #'answered (referee-rally :asked 2 :answered 1 :faults 2) 2
                              (good-run "raiser")))))
    (is (equal '(:referee-answered) (names-of bodies)))
    (is (equal (list *the-rally* 2) (list (fact-value :referee-answered :rally bodies)
                                         (fact-value :referee-answered :generation bodies))))))

(test a-fault-holds-the-turn-and-the-third-in-a-row-ends-faulted ; EX-6, VT-4, :faulted
  (let ((bodies (first (answered (referee-rally :asked 2 :answered 1 :faults 1) 2
                                 :failure :timeout))))
    (is (equal '(:referee-faulted) (names-of bodies)))
    (is (equal (list 2 "timeout") (list (fact-value :referee-faulted :generation bodies)
                                        (fact-value :referee-faulted :code bodies)))))
  (let ((bodies (first (answered (referee-rally :asked 2 :answered 1 :faults 2) 2
                                 :exit 3 :stdout nil))))
    (is (equal '(:referee-faulted :rally-ended :message-sent :message-sent) 
               (remove :delivery-acknowledged (names-of bodies))))
    (is (equal :faulted (fact-value :rally-ended :reason bodies)))))

(test an-over-answer-ends-over-and-a-binding-answer-is-bound ; EX-6, VT-4
  (let ((bodies (first (answered (referee-rally :asked 2 :answered 1) 2
                                 :exit 0
                                 :stdout (utf8-octets "{\"turn\":null,\"over\":true,\"parties\":[\"raiser\",\"responder\"]}")))))
    (is (equal :over (fact-value :rally-ended :reason bodies))))
  (let ((bodies (first (apply #'answered (binding-rally :asked 1 :answered 0) 1 (good-run)))))
    (is (equal '(:referee-answered :rally-bound) (subseq (names-of bodies) 0 2)))))

(test with-ask-again-the-bodies-end-with-the-next-ask ; EX-6, VT-4
  (destructuring-bind (bodies effects)
      (apply #'answered (referee-rally :asked 2 :answered 1 :ask-again-p t) 2 (good-run "raiser"))
    (is (equal '(:referee-answered :referee-asked) (names-of bodies)))
    (is (equal 3 (fact-value :referee-asked :generation bodies)))
    (is (equal (list (list :ask-referee *the-rally* 3)) effects)))
  (destructuring-bind (bodies effects)                       ; after a fault too
      (answered (referee-rally :asked 2 :answered 1 :ask-again-p t) 2 :failure :timeout)
    (is (equal '(:referee-faulted :referee-asked) (names-of bodies)))
    (is (equal (list (list :ask-referee *the-rally* 3)) effects)))
  (destructuring-bind (bodies effects)                       ; but not after an end
      (answered (referee-rally :asked 2 :answered 1 :ask-again-p t :faults 2) 2 :failure :timeout)
    (is (null (bodies-named :referee-asked bodies)))
    (is (null effects))))

;;; notice-text (EX-7, VT-5)

(defun words (kind view holder other &rest keys)
  (apply #'notice-text kind view holder other keys))

(defun parties-of (view)
  (values (first (rally-view-parties view)) (second (rally-view-parties view))))

(test notice-text-says-the-turn-with-a-referee ; EX-7, VT-5
  (multiple-value-bind (alice bob) (parties-of (referee-rally))
    (let ((text (words :turn (referee-rally :passes 6) bob alice)))
      (is (string= (format nil "postal: your turn in rally 3f9a21c0 with postal.14 (round 4/20). ~
                                Referee doctrine-rv RV-042: you are the responder.~%~
                                Act on RV-042 in its own system; the turn passes when the referee ~
                                says so. To end the rally, use postal_rally_close.")
                   text)))))

(test notice-text-says-the-turn-without-a-referee ; EX-7, VT-5
  (multiple-value-bind (alice bob) (parties-of (plain-rally))
    (is (string= (format nil "postal: your turn in rally 3f9a21c0 with postal.14 (round 1/20). ~
                              No referee: your next message to postal.14 passes the turn.~%~
                              To end the rally, use postal_rally_close.")
                 (words :turn (plain-rally) bob alice)))))

(test notice-text-says-a-nudge-the-binding-and-the-ends ; EX-7, VT-5
  (multiple-value-bind (alice bob) (parties-of (referee-rally :nudges 1))
    (let ((view (referee-rally :nudges 1)))
      (is (search "still your turn in rally 3f9a21c0" (words :nudge view alice bob)))
      (is (search "postal_rally_close" (words :nudge view alice bob)))
      (let ((bound (words :bound view alice bob :holder bob)))
        (is (search "rally 3f9a21c0 with postal.17 is open" bound))
        (is (search "doctrine-rv RV-042" bound))
        (is (search "bound you as raiser" bound))
        (is (search "postal.17 holds the first turn" bound)))
      (is (search "the referee says RV-042 is already over"
                  (words :refused view alice bob :refusal :already-over)))
      (is (search "raiser and responder" (words :refused view alice bob :refusal :roles-differ)))
      (dolist (case '((:closed "closed") (:stopped "the human stopped it")
                      (:over "the referee says it is over") (:limit "limit of 20 rounds")
                      (:faulted "failed 3 times in a row") (:party-gone "session ended")))
        (let ((text (words :ended view alice bob :reason (first case))))
          (is (search "rally 3f9a21c0 with postal.17 has ended" text) "~S" case)
          (is (search (second case) text) "~S" case)))
      (let ((stalled (words :stalled view alice bob)))
        (is (search "rally 3f9a21c0" stalled))
        (is (search "postal.14" stalled))
        (is (search "stalled" stalled))
        (is (search "postal rally stop 3f9a21c0" stalled))))))

(test notice-text-says-the-stop-check-words ; EX-7, VT-5
  (multiple-value-bind (alice bob) (parties-of (referee-rally))
    (let ((with (words :stop-check (referee-rally) alice bob))
          (without (words :stop-check (plain-rally) alice bob)))
      (is (string= (format nil "postal: you hold the turn in rally 3f9a21c0 with postal.17 ~
                                (round 1/20). Referee doctrine-rv RV-042: you are the raiser.~%~
                                Act on RV-042 in its own system before you stop; the turn passes ~
                                when the referee says so. If you need the human, say so and stop: ~
                                after 3 refusals while you hold the turn postal lets you stop. To end the rally, ~
                                use postal_rally_close.")
                   with))
      (is (search "No referee: your next message to postal.17 passes the turn." without))
      (is (search "after 3 refusals while you hold the turn postal lets you stop" without))
      (is (search "postal_rally_close" without)))))

(test every-notice-is-broker-text-that-names-its-rally ; EX-7, VT-5, DEC-032
  ;; The words take the view and nothing else, so no peer or referee text can enter them.
  (multiple-value-bind (alice bob) (parties-of (referee-rally))
    (let ((view (referee-rally)))
      (dolist (text (list (words :turn view alice bob) (words :nudge view alice bob)
                          (words :stop-check view alice bob) (words :bound view alice bob :holder bob)
                          (words :refused view alice bob :refusal :already-over)
                          (words :ended view alice bob :reason :closed) (words :stalled view alice bob)))
        (is (eql 0 (search "postal: " text)) "~A" text)
        (is (search "3f9a21c0" text) "~A" text)))))

;;; Closes (EX-8, VT-6)

(defun quiet-send (&optional (n 3))
  "The accepted result of the send rules for the text of a close: a quiet message M and delivery D."
  (list :accepted
        (list (list :message-sent :launch *alice* :message (car (minted n)) :kind "message"
                    :text "bye" :quiet t :follows nil :delivery (cdr (minted n))
                    :recipient *bob* :reply-to nil :wake nil)
              (list :send-counted :launch *alice* :sends 1))
        (json-object "message" (car (minted n)) "delivery" (cdr (minted n)) "wake" "quiet")))

(defun cap-refusal-result ()
  (list :refused :cap-reached "this turn has sent its 3 messages"))

(test a-close-ends-closed-in-one-call ; EX-8, VT-6, :closed
  (let ((outcome (close-answer (referee-rally) *bob* (reads-fixture :pending nil) nil)))
    (is (eq :accepted (first outcome)))
    (is (equal (list *the-rally* "ended" "closed")
               (list (outcome-value outcome "rally") (outcome-value outcome "state")
                     (outcome-value outcome "reason"))))
    (is (null (gethash "message" (third outcome))))
    (is (equal '(:rally-ended :message-sent :message-sent) (names-of (second outcome))))
    (is (eq :closed (fact-value :rally-ended :reason (second outcome))))))

(test a-close-with-text-sends-the-final-quiet-message-before-the-end ; EX-8, VT-6
  (let* ((outcome (close-answer (referee-rally) *alice* (reads-fixture :pending nil) (quiet-send)))
         (bodies (second outcome)))
    (is (eq :accepted (first outcome)))
    (is (equal '(:message-sent :send-counted :rally-ended :message-sent :message-sent) (names-of bodies)))
    (is (equal (list "message" nil) (list (getf (rest (first bodies)) :kind)
                                          (getf (rest (first bodies)) :wake))))
    (is (null (bodies-named :turn-passed bodies)))
    (is (null (bodies-named :referee-asked bodies)))
    (is (equal (list (car (minted 3)) (cdr (minted 3)))
               (list (outcome-value outcome "message") (outcome-value outcome "delivery"))))
    (is (equal "closed" (outcome-value outcome "reason")))))

(test a-close-with-text-at-the-cap-refuses-the-whole-close ; EX-8, VT-6, cap-reached
  (let ((outcome (close-answer (referee-rally) *alice* (reads-fixture) (cap-refusal-result))))
    (is (equal (cap-refusal-result) outcome))))

(test a-close-at-the-final-pass-gives-one-end-closed ; EX-8, VT-6, RV-042 F-14
  (let* ((view (plain-rally :round-limit 1 :passes 1 :holder *bob*))
         (outcome (close-answer view *bob* (reads-fixture) (quiet-send)))
         (bodies (second outcome)))
    (is (= 1 (length (bodies-named :rally-ended bodies))))
    (is (eq :closed (fact-value :rally-ended :reason bodies)))
    (is (null (bodies-named :turn-passed bodies)))))

(test a-close-while-binding-sends-ordinary-quiet-mail ; EX-8
  (let ((outcome (close-answer (binding-rally) *alice* (reads-fixture) (quiet-send))))
    (is (equal '(:message-sent :send-counted :rally-ended :message-sent :message-sent)
               (names-of (second outcome))))))

(test a-close-by-a-non-party-or-of-an-ended-rally-is-refused ; EX-8, VT-6, RV-042 F-24
  (let ((stranger "scout@1707999-1797296999"))
    (is (eq :no-such-rally (outcome-code (close-answer (referee-rally) stranger (reads-fixture) nil))))
    (is (eq :no-such-rally (outcome-code (close-answer nil *alice* (reads-fixture) nil)))))
  (let ((ended (referee-rally :state :ended :holder nil)))
    (is (eq :rally-ended (outcome-code (close-answer ended *alice* (reads-fixture) nil))))
    (is (eq :rally-ended (outcome-code (close-answer ended *bob* (reads-fixture) (quiet-send)))))
    (is (eq :no-such-rally (outcome-code (close-answer ended "scout@1707999-1797296999"
                                                       (reads-fixture) nil))))))

(test the-human-s-stop-sees-every-rally ; EX-8, VT-6
  (let ((outcome (stop-answer (referee-rally) (reads-fixture))))
    (is (equal (list *the-rally* "ended" "stopped")
               (list (outcome-value outcome "rally") (outcome-value outcome "state")
                     (outcome-value outcome "reason"))))
    (is (eq :stopped (fact-value :rally-ended :reason (second outcome)))))
  (is (eq :no-such-rally (outcome-code (stop-answer nil (reads-fixture)))))
  (is (eq :rally-ended (outcome-code (stop-answer (referee-rally :state :ended :holder nil)
                                                  (reads-fixture))))))

;;;; The rules that depend on time and on the stop guard (SL-008 PHASE-04): the dropped ball and
;;;; rules 11 to 14, the tick, the stop attempt and the interrupt. Ages are plain numbers. Each test
;;;; names its exit criterion and the RV-042 finding it witnesses.

;;; Fixtures

(defun drop-attempt (&key (id "attempt-1") (hold 0) generation (age 0) outcome)
  (make-stop-attempt :id id :hold hold :generation generation :age age :outcome outcome))

(defun drop-rally (&rest changes
                   &key (referee t) notice-age act-age turn-age attempt (notice "d-notice")
                     (seen nil)
                   &allow-other-keys)
  "An open rally held by the opener, whose notice is NOTICE-AGE seconds old and SEEN or not. The
holder's last act was ACT-AGE seconds ago and its last turn start TURN-AGE, ATTEMPT is its latest stop
attempt. Other keys go to the view, put first."
  (let ((parties (list (rally-party-fixture :launch *alice* :name "postal.14" :opener-p t
                                            :label (and referee "raiser") :act-age act-age
                                            :turn-age turn-age :holder-attempt attempt)
                       (rally-party-fixture :launch *bob* :name "postal.17" :opener-p nil
                                            :label (and referee "responder")))))
    (apply #'rally-view-fixture
           (append (loop for (key value) on changes by #'cddr
                         unless (member key '(:referee :notice-age :act-age :turn-age :attempt
                                              :notice :seen))
                           append (list key value))
                   (list :id *the-rally* :holder *alice* :parties parties :notice notice
                         :notice-age notice-age :notice-seen-p seen
                         :referee (and referee "doctrine-rv") :reference (and referee "RV-042")
                         :asked 1 :answered 1)))))

(defun drop-reads (&key (pending t))
  "The reads of a nudge or a pause: the opener's notice d-notice is pending with a waiting wake."
  (reads-fixture :pending pending :wakes (list (waiting-wake "d-notice"))))

(defun drop-kind (view)
  "What the tick does to VIEW: :nudge, :stall or :unchanged."
  (first (decision view '(:tick))))

(defun drop-bodies (view &optional (event '(:tick)))
  (transition-bodies view event (drop-reads)))

;;; The dropped ball (EX-1, VT-1)

(test dropped-ball-b-nudges-an-unseen-notice-after-five-minutes ; EX-1, VT-1, notice-age, RV-042 F-8
  (is (eq :nudge (drop-kind (drop-rally :notice-age 300))))
  (is (eq :unchanged (drop-kind (drop-rally :notice-age 299))))
  ;; a turn start since N is not an unseen notice: it is c's 30 minutes
  (is (eq :unchanged (drop-kind (drop-rally :notice-age 1799 :turn-age 10))))
  (is (eq :nudge (drop-kind (drop-rally :notice-age 1800 :turn-age 10))))
  ;; a turn start before N is no engagement with it
  (is (eq :nudge (drop-kind (drop-rally :notice-age 300 :turn-age 400)))))

(test dropped-ball-c-measures-thirty-minutes-from-the-later-of-notice-and-act ; EX-1, VT-1, RV-042 F-2
  (is (eq :nudge (drop-kind (drop-rally :seen t :notice-age 1800))))
  (is (eq :unchanged (drop-kind (drop-rally :seen t :notice-age 1799))))
  ;; the act is later than N: 29 minutes since the act is no drop, 30 is
  (is (eq :unchanged (drop-kind (drop-rally :seen t :notice-age 4000 :act-age 1799))))
  (is (eq :nudge (drop-kind (drop-rally :seen t :notice-age 4000 :act-age 1800))))
  ;; an act before N does not count
  (is (eq :unchanged (drop-kind (drop-rally :seen t :notice-age 1000 :act-age 9000)))))

(test dropped-ball-a-nudges-a-holder-whose-stop-was-allowed ; EX-1, VT-1, RV-042 F-8
  (is (eq :nudge (drop-kind (drop-rally :notice-age 20 :stop-allowed-since-notice-p t))))
  (is (eq :unchanged (drop-kind (drop-rally :notice-age 20 :seen t)))))

(test dropped-ball-nudges-keep-five-minutes-apart ; EX-1, EX-2, VT-1
  (is (eq :nudge (drop-kind (drop-rally :nudges 1 :notice-age 300 :stop-allowed-since-notice-p t))))
  (is (eq :unchanged (drop-kind (drop-rally :nudges 1 :notice-age 299
                                            :stop-allowed-since-notice-p t)))))

(test the-opener-s-first-hold-without-a-referee-counts-its-open-as-seen ; EX-1, VT-1, RV-042 F-8
  (flet ((first-hold (age) (drop-rally :referee nil :notice nil :notice-age age)))
    (is (eq :unchanged (drop-kind (first-hold 1799))))     ; not b's five minutes
    (is (eq :nudge (drop-kind (first-hold 1800))))))       ; a hook that failed: c

(test dropped-ball-is-found-only-in-an-open-rally ; EX-1, EX-3
  (dolist (state '(:paused :stalled :binding :ended))
    (is (eq :unchanged (drop-kind (drop-rally :state state :notice-age 99999))) "~S" state)))

;;; Rules 13 and 14 (EX-2, VT-2, VT-7)

(test rule-13-a-nudge-is-a-turn-notice-that-supersedes-the-old-one ; rule 13, EX-2, VT-7, :rally-nudged
  (let* ((bodies (drop-bodies (drop-rally :nudges 1 :notice-age 300)))
         (sent (body-named :message-sent bodies)))
    (is (equal '(:message-sent :rally-noticed :rally-nudged :delivery-acknowledged :mail-seen
                 :wakes-changed)
               (names-of bodies)))
    (is (equal (list "turn-notice" *alice* t) (list (getf (rest sent) :kind)
                                                    (getf (rest sent) :recipient)
                                                    (getf (rest sent) :wake))))
    (is (search "reminder" (getf (rest sent) :text)))
    (is (equal (cdr (minted 1)) (fact-value :rally-noticed :delivery bodies)))
    (is (eql 2 (fact-value :rally-nudged :nudges bodies)))
    (is (equal "d-notice" (fact-value :delivery-acknowledged :delivery bodies)))
    (is (null (bodies-named :turn-passed bodies)) "a nudge passes nothing")))

(test rule-13-with-an-acknowledged-notice-settles-nothing ; rule 13, EX-2, VT-7
  (is (equal '(:message-sent :rally-noticed :rally-nudged)
             (names-of (transition-bodies (drop-rally :notice-age 300) '(:tick)
                                          (drop-reads :pending nil))))))

(test rule-14-the-drop-after-two-nudges-stalls-the-rally ; rule 14, EX-2, VT-2, VT-7, :stalled, "human"
  (let* ((bodies (drop-bodies (drop-rally :nudges 2 :notice-age 300)))
         (sent (body-named :message-sent bodies)))
    (is (equal '(:rally-state-changed :message-sent) (names-of bodies)))
    (is (eq :stalled (fact-value :rally-state-changed :state bodies)))
    (is (equal (list "rally-notice" "human" nil)
               (list (getf (rest sent) :kind) (getf (rest sent) :recipient) (getf (rest sent) :wake))))
    (is (search "stalled" (getf (rest sent) :text)))
    (is (search "postal.14" (getf (rest sent) :text)))
    (is (null (bodies-named :delivery-acknowledged bodies)) "the holder keeps its notice")))

(test a-nudge-restarts-every-condition ; EX-2, VT-2, RV-042 F-4, :rally-nudged, :stalled
  ;; the drop held before the second nudge: it nudges, and a healthy wake after it is no drop
  (is (eq :nudge (drop-kind (drop-rally :nudges 1 :notice-age 300))))
  (is (eq :unchanged (drop-kind (drop-rally :nudges 2 :notice-age 10))))
  (is (eq :unchanged (drop-kind (drop-rally :nudges 2 :notice-age 299))))   ; b, delayed wake
  (is (eq :unchanged (drop-kind (drop-rally :nudges 2 :seen t :notice-age 1799))))
  ;; it holds again after the second nudge: now it stalls
  (is (eq :stall (drop-kind (drop-rally :nudges 2 :notice-age 300))))
  (is (eq :stall (drop-kind (drop-rally :nudges 2 :seen t :notice-age 1800))))
  (is (eq :stall (drop-kind (drop-rally :nudges 2 :notice-age 5 :stop-allowed-since-notice-p t)))))

;;; A stall, a pause (EX-3, VT-3)

(test a-stalled-holder-s-acts-change-nothing ; EX-3, VT-3, :stalled, RV-042 F-3
  (let ((stalled (drop-rally :state :stalled :nudges 2 :notice-age 99999)))
    (dolist (event (list '(:tick) (list :turn-start :from *alice*) (list :message :from *alice*)
                         (list :answer :turn "raiser" :over nil :parties '("raiser" "responder"))))
      (is (equal '(:unchanged) (decision stalled event)) "~S" event))
    ;; the human, the other party and the referee's pass still leave it
    (is (equal '(:end :stopped) (decision stalled '(:stop))))
    (is (equal (list :pass *bob*)
               (decision stalled (list :answer :turn "responder" :over nil
                                       :parties '("raiser" "responder")))))
    (is (equal (list :pass *bob*) (decision (drop-rally :referee nil :state :stalled)
                                            (list :message :from *alice*))))
    (is (find :turn-passed (drop-bodies stalled (list :answer :turn "responder" :over nil
                                                      :parties '("raiser" "responder")))
              :key #'first))))

(test a-pause-and-a-stall-count-for-nothing ; EX-3, VT-3, :paused, :stalled, RV-042 F-3
  (flet ((passes-nothing-p (bodies)
           (and (null (bodies-named :turn-passed bodies))
                (notany (lambda (body) (member :passes (rest body))) bodies))))
    (is (passes-nothing-p (drop-bodies (drop-rally :nudges 2 :notice-age 300))))
    (is (passes-nothing-p (drop-bodies (drop-rally :nudges 1 :notice-age 300))))
    (is (passes-nothing-p (drop-bodies (drop-rally) (list :interrupt :from *alice*))))
    (is (passes-nothing-p (drop-bodies (drop-rally :state :paused) (list :turn-start :from *alice*))))
    ;; the counts are the view's, and no body of a pause or its end writes them
    (is (null (bodies-named :rally-nudged
                            (append (drop-bodies (drop-rally) (list :interrupt :from *alice*))
                                    (drop-bodies (drop-rally :state :paused)
                                                 (list :turn-start :from *alice*))))))))

;;; Rules 11 and 12 (EX-6, VT-6, VT-7)

(test rule-11-the-holder-s-interrupt-pauses-an-open-rally ; rule 11, EX-6, VT-7, :paused
  (is (equal '(:pause) (decision (drop-rally) (list :interrupt :from *alice*))))
  (is (equal '(:unchanged) (decision (drop-rally) (list :interrupt :from *bob*))))
  (dolist (state '(:paused :stalled :binding))
    (is (equal '(:unchanged) (decision (drop-rally :state state) (list :interrupt :from *alice*)))
        "~S" state)))

(test rule-12-the-holder-s-turn-start-resumes-a-paused-rally ; rule 12, EX-6, VT-7, :paused
  (is (equal '(:resume) (decision (drop-rally :state :paused) (list :turn-start :from *alice*))))
  (is (equal '(:unchanged) (decision (drop-rally :state :paused) (list :turn-start :from *bob*))))
  (is (equal '(:unchanged) (decision (drop-rally) (list :turn-start :from *alice*))))
  (let ((bodies (drop-bodies (drop-rally :state :paused) (list :turn-start :from *alice*))))
    (is (equal '(:rally-state-changed) (names-of bodies)))
    (is (eq :open (fact-value :rally-state-changed :state bodies)))))

;;; The tick (EX-4, VT-4)

(defun tick-run (view &rest keys)
  "The bodies and the effects of a tick of VIEW, as a list, with the default drop reads."
  (multiple-value-list (apply #'rally-tick-bodies view (drop-reads) keys)))

(defun ask-effect (generation)
  (list :ask-referee *the-rally* generation))

(test the-tick-restarts-a-run-that-has-no-claim ; EX-4, VT-4, rally-tick, :ask-referee
  (is (equal (list nil (list (ask-effect 2)))
             (tick-run (drop-rally :asked 2 :answered 1))))
  (is (equal '(nil nil) (tick-run (drop-rally :asked 2 :answered 1) :claims (list *the-rally*))))
  (is (equal '(nil nil) (tick-run (drop-rally :asked 2 :answered 1)
                                  :claims (list "another-rally" *the-rally*)))))

(test the-tick-asks-a-fresh-rally-once ; EX-4, VT-4, fresh, :ask-referee
  (destructuring-bind (bodies effects) (tick-run (drop-rally) :fresh (list *the-rally*))
    (is (equal '(:referee-asked) (names-of bodies)))
    (is (eql 2 (fact-value :referee-asked :generation bodies)))
    (is (equal (list (ask-effect 2)) effects)))
  ;; step 1 restarted it: no second ask
  (is (equal (list nil (list (ask-effect 2)))
             (tick-run (drop-rally :asked 2 :answered 1) :fresh (list *the-rally*))))
  (is (equal '(nil nil) (tick-run (drop-rally) :fresh (list "another-rally")))))

(test the-tick-s-timer-asks-after-sixty-seconds ; EX-4, VT-4, answered-age, RV-042 F-11
  (dolist (state '(:binding :open :paused :stalled))
    (destructuring-bind (bodies effects)
        (tick-run (drop-rally :state state :answered-age 60))
      (is (equal '(:referee-asked) (names-of bodies)) "~S" state)
      (is (equal (list (ask-effect 2)) effects) "~S" state))
    (is (equal '(nil nil) (tick-run (drop-rally :state state :answered-age 59))) "~S" state))
  (is (equal '(nil nil) (tick-run (drop-rally :answered-age 600 :asked 2 :answered 1)
                                  :claims (list *the-rally*)))
      "a run is outstanding")
  (is (equal '(nil nil) (tick-run (drop-rally :referee nil :answered-age 600))) "no referee")
  (is (equal '(nil nil) (tick-run (drop-rally :state :ended :answered-age 600)))))

(test the-tick-resolves-a-holder-s-stop-attempt-five-seconds-old ; EX-4, VT-4, EX-1, :stop-allowed
  (flet ((deadline (&rest changes)
           (first (tick-run (apply #'drop-rally :attempt (drop-attempt :age 5) changes)))))
    (let ((bodies (deadline)))
      (is (equal '(:stop-resolved :stop-allowed) (names-of bodies)))
      (is (equal (list *alice* "attempt-1" :allowed)
                 (list (fact-value :stop-resolved :launch bodies)
                       (fact-value :stop-resolved :attempt bodies)
                       (fact-value :stop-resolved :outcome bodies))))
      (is (equal *the-rally* (fact-value :stop-allowed :rally bodies))))
    (is (null (first (tick-run (drop-rally :attempt (drop-attempt :age 4.9))))))
    (is (null (first (tick-run (drop-rally :attempt (drop-attempt :age 9 :outcome :refused))))))
    (is (null (first (tick-run (drop-rally :attempt (drop-attempt :age 9 :hold 1))))) "an old hold")
    (dolist (state '(:paused :stalled))
      (is (null (deadline :state state)) "~S" state))))

(test the-tick-nudges-and-stalls-through-rules-13-and-14 ; EX-4, VT-4
  (destructuring-bind (bodies effects) (tick-run (drop-rally :notice-age 300))
    (is (equal '(:message-sent :rally-noticed :rally-nudged :delivery-acknowledged :mail-seen
                 :wakes-changed)
               (names-of bodies)))
    (is (null effects)))
  (is (equal '(:rally-state-changed :message-sent)
             (names-of (first (tick-run (drop-rally :nudges 2 :notice-age 300)))))))

(test the-tick-runs-its-steps-in-order ; EX-4, VT-4
  ;; the ask of steps 1 and 2 comes before the nudge of step 4
  (destructuring-bind (bodies effects)
      (tick-run (drop-rally :notice-age 300) :fresh (list *the-rally*))
    (is (equal '(:referee-asked :message-sent :rally-noticed :rally-nudged :delivery-acknowledged
                 :mail-seen :wakes-changed)
               (names-of bodies)))
    (is (equal (list (ask-effect 2)) effects)))
  ;; the deadline's :stop-allowed would count as "since N" for the nudge it comes with:
  ;; the drop is found by the next tick
  (is (equal '(:stop-resolved :stop-allowed)
             (names-of (first (tick-run (drop-rally :notice-age 300 :attempt (drop-attempt :age 6))))))))

(test an-idle-tick-gives-no-bodies ; EX-4, VT-4
  (is (equal '(nil nil) (tick-run (drop-rally :notice-age 10 :seen t :answered-age 10))))
  (is (equal '(nil nil) (tick-run (drop-rally :referee nil :notice-age 10 :seen t))))
  (is (equal '(nil nil) (tick-run (drop-rally :state :ended)))))

;;; Interrupts (EX-6, VT-6)

(defun hook-reads-fixture (&key (current t) turn attempt (attempt-rally *the-rally*))
  (make-hook-reads :run-current-p current :turn turn :attempt attempt
                   :attempt-rally attempt-rally))

(defun hook-interrupt (view launch turn &key (current t) (stored-turn "T2") (pending t) wakes)
  "The outcome of report-interrupt TURN by LAUNCH, whose stored turn is STORED-TURN."
  (interrupt-answer view launch turn (hook-reads-fixture :current current :turn stored-turn)
                    (reads-fixture :pending pending :wakes wakes)))

(defun interrupt-state (outcome)
  (list (outcome-value outcome "rally") (outcome-value outcome "state")))

(test report-interrupt-pauses-the-open-holder-s-current-turn ; EX-6, VT-6, :paused, RV-042 F-18
  (let* ((outcome (hook-interrupt (drop-rally) *alice* "T2"
                                  :wakes (list (waiting-wake "d-notice"))))
         (bodies (second outcome)))
    (is (eq :accepted (first outcome)))
    (is (equal '(:rally-paused :mail-seen :wakes-changed) (names-of bodies)))
    (is (equal (list *the-rally* "d-notice")
               (list (fact-value :rally-paused :rally bodies)
                     (fact-value :rally-paused :delivery bodies))))
    (is (equal '("d-notice") (fact-value :mail-seen :deliveries bodies)))
    (is (eq :unneeded (fact-value :wakes-changed :status bodies)))
    (is (null (bodies-named :delivery-acknowledged bodies)) "the notice stays unacknowledged")
    (is (equal (list *the-rally* "paused") (interrupt-state outcome)))))

(test report-interrupt-leaves-a-seen-or-absent-wake-alone ; EX-6, VT-6, RV-042 F-19
  (is (equal '(:rally-paused)
             (names-of (second (hook-interrupt (drop-rally) *alice* "T2")))) "no open wake")
  (is (equal '(:rally-paused)
             (names-of (second (hook-interrupt
                                (drop-rally) *alice* "T2"
                                :wakes (list (make-wake :delivery "d-notice" :status :waiting
                                                        :attempts 0 :seen-p t)))))))
  (is (equal '(:rally-paused)
             (names-of (second (hook-interrupt (drop-rally :notice nil) *alice* "T2"))))
      "the opener's first hold has no notice")
  (is (equal '(:rally-paused)
             (names-of (second (hook-interrupt (drop-rally) *alice* "T2" :pending nil
                                               :wakes (list (waiting-wake "d-notice"))))))
      "an acknowledged notice has no wake to stand down"))

(test report-interrupt-of-anything-else-changes-nothing ; EX-6, VT-6, RV-042 F-18
  (flet ((unchanged (outcome state)
           (is (eq :accepted (first outcome)))
           (is (null (second outcome)))
           (is (equal (list *the-rally* state) (interrupt-state outcome)))))
    (unchanged (hook-interrupt (drop-rally) *alice* "T1") "open")               ; T1 after T2
    (unchanged (hook-interrupt (drop-rally) *alice* "T2" :current nil) "open")  ; an old run
    (unchanged (hook-interrupt (drop-rally) *alice* "T2" :stored-turn nil) "open")
    (unchanged (hook-interrupt (drop-rally) *bob* "T2") "open")                 ; not the holder
    (unchanged (hook-interrupt (drop-rally :state :paused) *alice* "T2") "paused")
    (unchanged (hook-interrupt (drop-rally :state :stalled) *alice* "T2") "stalled")
    (unchanged (hook-interrupt (drop-rally :state :binding :holder nil) *alice* "T2") "binding"))
  (let ((outcome (hook-interrupt nil *alice* "T2")))
    (is (null (second outcome)))
    (is (zerop (hash-table-count (third outcome))) "no rally, an empty answer")))

;;; The stop attempt (EX-5, VT-5)

(defun hook-stop (view launch &key (id "attempt-1") attempt (current t)
                                (attempt-rally *the-rally*))
  "The outcome of stop-check ID by LAUNCH, with the stored ATTEMPT of that ID, if any."
  (stop-check-answer view launch id (hook-reads-fixture :current current :attempt attempt
                                                        :attempt-rally attempt-rally)))

(defun stop-flags (outcome)
  "The hold and the pending of a stop answer, and whether it names the rally and carries words."
  (list (outcome-value outcome "hold") (outcome-value outcome "pending")
        (and (outcome-value outcome "rally") (stringp (outcome-value outcome "words")) t)))

(defun stop-bodies (outcome)
  (names-of (second outcome)))

(defun stop-effects (outcome)
  (fourth outcome))

(test stop-check-from-an-old-run-holds-nothing-and-stores-nothing ; EX-5, VT-5, rules 1, RV-042 F-18
  (let ((outcome (hook-stop (referee-rally) *alice* :current nil)))
    (is (equal '(nil nil nil) (stop-flags outcome)))
    (is (null (second outcome)))
    (is (null (stop-effects outcome))))
  (let ((outcome (hook-stop (referee-rally) *alice* :current nil
                                                    :attempt (drop-attempt :outcome :refused))))
    (is (equal '(nil nil nil) (stop-flags outcome)))))

(test stop-check-in-no-live-rally-with-an-unknown-id-holds-nothing ; EX-5, VT-5, rule 2
  (let ((outcome (hook-stop nil *alice*)))
    (is (equal '(nil nil nil) (stop-flags outcome)))
    (is (null (second outcome)))))

(test stop-check-of-an-ended-rally-s-attempt-holds-nothing ; EX-5, VT-5, rule 3
  (is (equal '(nil nil nil)
             (stop-flags (hook-stop nil *alice* :attempt (drop-attempt :outcome :refused)))))
  ;; the attempt belongs to a rally that ended: the caller is in another, which it names
  (let ((outcome (hook-stop (plain-rally :id "another-rally") *alice*
                            :attempt (drop-attempt :outcome :refused))))
    (is (equal '(nil nil t) (stop-flags outcome)))
    (is (null (second outcome)))))

(test stop-check-of-another-hold-is-expired-and-stores-nothing ; EX-5, VT-5, expired, RV-042 F-16
  (let ((outcome (hook-stop (referee-rally :passes 3) *alice*
                            :attempt (drop-attempt :hold 2 :generation 1))))
    (is (eq t (outcome-value outcome "expired")))
    (is (null (outcome-value outcome "hold")))
    (is (null (second outcome)))
    (is (null (stop-effects outcome)))))

(test stop-check-answers-a-resolved-attempt-with-its-stored-outcome ; EX-5, VT-5, RV-042 F-1
  (let ((refused (hook-stop (referee-rally) *alice*
                            :attempt (drop-attempt :generation 1 :outcome :refused)))
        (allowed (hook-stop (referee-rally) *alice*
                            :attempt (drop-attempt :generation 1 :outcome :allowed))))
    (is (equal '(t nil t) (stop-flags refused)))
    (is (equal '(nil nil t) (stop-flags allowed)))
    (is (null (second refused)))
    (is (null (second allowed)))))

(test stop-check-stores-a-first-request-and-asks-the-referee-once ; EX-5, VT-5, :pending, RV-042 F-1
  (let ((outcome (hook-stop (referee-rally :asked 1 :answered 1) *alice*)))
    (is (equal '(:stop-attempted :referee-asked) (stop-bodies outcome)))
    (is (equal (list *the-rally* *alice* "attempt-1" 0 2)
               (list (fact-value :stop-attempted :rally (second outcome))
                     (fact-value :stop-attempted :launch (second outcome))
                     (fact-value :stop-attempted :attempt (second outcome))
                     (fact-value :stop-attempted :hold (second outcome))
                     (fact-value :stop-attempted :generation (second outcome)))))
    (is (equal (list (ask-effect 2)) (stop-effects outcome)))
    (is (equal '(nil t t) (stop-flags outcome))))
  ;; behind a running generation the follow-up is the target and it asks to ask again
  (let ((outcome (hook-stop (referee-rally :asked 2 :answered 1) *alice*)))
    (is (equal '(:stop-attempted :referee-again) (stop-bodies outcome)))
    (is (eql 3 (fact-value :stop-attempted :generation (second outcome))))
    (is (null (stop-effects outcome)))))

(test stop-check-polls-of-a-slow-referee-never-ask ; EX-5, VT-5, :pending, RV-042 F-1
  (let ((attempt (drop-attempt :generation 2)))
    (dotimes (n 10)
      (let ((outcome (hook-stop (referee-rally :asked 2 :answered 1) *alice* :attempt attempt)))
        (is (equal '(nil t t) (stop-flags outcome)) "poll ~D" n)
        (is (null (second outcome)))
        (is (null (stop-effects outcome)))))))

(test an-earlier-run-does-not-resolve-a-later-attempt ; EX-5, VT-5, RV-042 F-1
  ;; the attempt waits for generation 3: the answer to generation 2 is not its answer
  (let ((outcome (hook-stop (referee-rally :asked 3 :answered 2) *alice*
                            :attempt (drop-attempt :generation 3))))
    (is (equal '(nil t t) (stop-flags outcome)))
    (is (null (second outcome)))))

(test a-fast-referee-resolves-an-attempt-once-and-ten-polls-charge-one-refusal ; EX-5, VT-5, :stop-refused, RV-042 F-1
  (let* ((view (referee-rally :asked 2 :answered 2))
         (first-poll (hook-stop view *alice* :attempt (drop-attempt :generation 2))))
    (is (equal '(:stop-resolved :stop-refused) (stop-bodies first-poll)))
    (is (equal (list *alice* "attempt-1" :refused)
               (list (fact-value :stop-resolved :launch (second first-poll))
                     (fact-value :stop-resolved :attempt (second first-poll))
                     (fact-value :stop-resolved :outcome (second first-poll)))))
    (is (eql 1 (fact-value :stop-refused :refusals (second first-poll))))
    (is (equal '(t nil t) (stop-flags first-poll)))
    ;; once stored as resolved, ten more polls charge nothing
    (dotimes (n 10)
      (let ((poll (hook-stop view *alice* :attempt (drop-attempt :generation 2 :outcome :refused))))
        (is (null (second poll)) "poll ~D" n)
        (is (equal '(t nil t) (stop-flags poll)))))))

(test the-answer-of-the-fresh-run-decides-who-holds ; EX-5, VT-5, RV-042 F-17
  ;; stored while alice held, the answer passed the turn to bob: bob's attempt is refused
  (let ((outcome (hook-stop (referee-rally :asked 2 :answered 2 :holder *bob* :passes 1) *bob*
                            :attempt (drop-attempt :generation 2 :hold 1))))
    (is (equal '(:stop-resolved :stop-refused) (stop-bodies outcome)))
    (is (equal '(t nil t) (stop-flags outcome))))
  ;; and alice, no longer the holder, is let go without touching the holder's marker
  (let ((outcome (hook-stop (referee-rally :asked 2 :answered 2 :holder *bob* :passes 1) *alice*
                            :attempt (drop-attempt :generation 2 :hold 1))))
    (is (equal '(:stop-resolved) (stop-bodies outcome)))
    (is (eq :allowed (fact-value :stop-resolved :outcome (second outcome))))
    (is (equal '(nil nil t) (stop-flags outcome)))))

(test without-a-referee-an-attempt-resolves-at-once ; EX-5, VT-5
  (let ((outcome (hook-stop (plain-rally) *alice*)))
    (is (equal '(:stop-attempted :stop-resolved :stop-refused) (stop-bodies outcome)))
    (is (null (fact-value :stop-attempted :generation (second outcome))))
    (is (null (stop-effects outcome)))
    (is (equal '(t nil t) (stop-flags outcome)))))

(test the-fourth-stop-of-a-hold-is-allowed-and-marks-the-drop ; EX-5, VT-5, :stop-allowed
  (dolist (refusals '(0 1 2))
    (let ((outcome (hook-stop (plain-rally :refusals refusals) *alice*)))
      (is (equal '(:stop-attempted :stop-resolved :stop-refused) (stop-bodies outcome)) "~D" refusals)
      (is (eql (1+ refusals) (fact-value :stop-refused :refusals (second outcome))))))
  (let ((outcome (hook-stop (plain-rally :refusals 3) *alice*)))
    (is (equal '(:stop-attempted :stop-resolved :stop-allowed) (stop-bodies outcome)))
    (is (eq :allowed (fact-value :stop-resolved :outcome (second outcome))))
    (is (equal *the-rally* (fact-value :stop-allowed :rally (second outcome))))
    (is (equal '(nil nil t) (stop-flags outcome)))))

(test the-other-party-and-a-stop-out-of-an-open-hold-are-allowed-without-the-marker ; EX-5, VT-5, RV-042 F-17
  (flet ((marker-free-allowed (view launch)
           (let ((outcome (hook-stop view launch)))
             (is (equal '(:stop-attempted :stop-resolved) (stop-bodies outcome)))
             (is (eq :allowed (fact-value :stop-resolved :outcome (second outcome))))
             (is (equal '(nil nil t) (stop-flags outcome))))))
    (marker-free-allowed (plain-rally) *bob*)                                  ; the other party
    (marker-free-allowed (plain-rally :state :paused) *alice*)
    (marker-free-allowed (plain-rally :state :stalled :nudges 2) *alice*)
    (marker-free-allowed (plain-rally :state :binding :holder nil) *alice*)))

(test a-stop-while-paused-stalled-or-binding-with-a-referee-answers-pending-then-allowed ; EX-5, VT-5, :pending, RV-042 F-17
  (dolist (state '(:paused :stalled :binding))
    (let* ((view (referee-rally :state state :asked 1 :answered 1))
           (first-request (hook-stop view *alice*)))
      (is (equal '(:stop-attempted :referee-asked) (stop-bodies first-request)) "~S" state)
      (is (equal '(nil t t) (stop-flags first-request)) "~S" state)
      (let ((poll (hook-stop (referee-rally :state state :asked 2 :answered 2) *alice*
                             :attempt (drop-attempt :generation 2))))
        (is (equal '(:stop-resolved) (stop-bodies poll)) "~S" state)
        (is (equal '(nil nil t) (stop-flags poll)) "~S" state)))))

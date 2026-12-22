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
                                after 3 refusals in a turn postal lets you stop. To end the rally, ~
                                use postal_rally_close.")
                   with))
      (is (search "No referee: your next message to postal.17 passes the turn." without))
      (is (search "after 3 refusals in a turn postal lets you stop" without))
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

;;;; Rallies: the view of one, and the rules that act on it (SL-008, design sections 2 and 4). Pure,
;;;; without a clock: ages come as numbers. It may use wakes.lisp and never mail.lisp, which calls it.
;;;; This part holds the rules that do not depend on time: the open's refusals, the transition table
;;;; for answers, passes and ends, the notices, and the referee's answer. Rules 11 to 14, the tick and
;;;; the stop attempt are SL-008 PHASE-04: they join TRANSITION as clauses before the last row.

(defpackage #:postal-broker/core/rally
  (:use #:cl)
  (:import-from #:postal-broker/core/json #:read-object #:json-object)
  (:import-from #:postal-broker/core/fields #:short-id)
  (:import-from #:postal-broker/core/launch-id #:launch-id-text)
  (:import-from #:postal-broker/core/wakes #:see)
  (:import-from #:postal-broker/core/protocol
                #:rally-open-with #:rally-open-limit #:rally-open-referee
                #:rally-open-reference #:rally-open-mine #:rally-open-theirs
                #:rally-open-problem)
  (:export #:refusal #:acceptance
           #:make-stop-attempt #:stop-attempt-id #:stop-attempt-hold #:stop-attempt-generation
           #:stop-attempt-age #:stop-attempt-outcome
           #:make-rally-party #:rally-party-launch #:rally-party-name #:rally-party-opener-p
           #:rally-party-label #:rally-party-act-age #:rally-party-turn-age
           #:rally-party-holder-attempt
           #:make-rally-view #:rally-view-id #:rally-view-state #:rally-view-referee
           #:rally-view-reference #:rally-view-round-limit #:rally-view-passes
           #:rally-view-holder #:rally-view-parties #:rally-view-notice #:rally-view-notice-age
           #:rally-view-notice-seen-p #:rally-view-stop-allowed-since-notice-p
           #:rally-view-refusals #:rally-view-nudges #:rally-view-asked #:rally-view-answered
           #:rally-view-answered-age #:rally-view-ask-again-p #:rally-view-faults
           #:+default-round-limit+ #:+refusal-limit+ #:+nudge-limit+ #:+fault-limit+
           #:make-open-launch #:make-open-reads #:open-answer
           #:make-rally-reads #:rally-reads-open-wakes #:rally-reads-notice-pending-p
           #:rally-reads-notices
           #:transition #:transition-bodies #:turn-pass-bodies #:turn-notice-bodies #:end-bodies
           #:notice-text #:ask-bodies #:activity-bodies
           #:parse-answer #:referee-answer-turn #:referee-answer-over #:referee-answer-parties
           #:answered-bodies #:close-answer #:stop-answer))

(in-package #:postal-broker/core/rally)

(defstruct (stop-attempt (:predicate nil) (:copier nil))
  "A stop attempt of a rally's holder. HOLD is the rally's passes when it began, GENERATION its
target, AGE the seconds since it began, OUTCOME NIL while it is unresolved."
  (id (error "ID is required.") :type string :read-only t)
  (hold (error "HOLD is required.") :type (integer 0) :read-only t)
  (generation nil :type (or null integer) :read-only t)
  (age (error "AGE is required.") :type real :read-only t)
  (outcome nil :type (member nil :refused :allowed) :read-only t))

(defstruct (rally-party (:predicate nil) (:copier nil))
  "One of a rally's two launches. ACT-AGE is the seconds since its last act, TURN-AGE those since
the launch's last turn start. HOLDER-ATTEMPT is the oldest unresolved stop attempt of the current
hold, else the latest of it, and only for the holder."
  (launch (error "LAUNCH is required.") :type string :read-only t)
  (name (error "NAME is required.") :type string :read-only t)
  (opener-p (error "OPENER-P is required.") :type boolean :read-only t)
  (label nil :type (or null string) :read-only t)
  (act-age nil :type (or null real) :read-only t)
  (turn-age nil :type (or null real) :read-only t)
  (holder-attempt nil :type (or null stop-attempt) :read-only t))

(defstruct (rally-view (:predicate nil) (:copier nil))
  "A rally as the rules read it, in the transaction of the change. NOTICE is the delivery of the
latest turn notice N, NOTICE-AGE its seconds. NOTICE-SEEN-P: its wake was seen, or it was
acknowledged. STOP-ALLOWED-SINCE-NOTICE-P: the holder's stop attempt was allowed after N."
  (id (error "ID is required.") :type string :read-only t)
  (state (error "STATE is required.") :type (member :binding :open :paused :stalled :ended)
                                      :read-only t)
  (referee nil :type (or null string) :read-only t)
  (reference nil :type (or null string) :read-only t)
  (round-limit (error "ROUND-LIMIT is required.") :type (integer 1) :read-only t)
  (passes 0 :type (integer 0) :read-only t)
  (holder nil :type (or null string) :read-only t)
  (parties '() :type list :read-only t)
  (notice nil :type (or null string) :read-only t)
  (notice-age nil :type (or null real) :read-only t)
  (notice-seen-p nil :type boolean :read-only t)
  (stop-allowed-since-notice-p nil :type boolean :read-only t)
  (refusals 0 :type (integer 0) :read-only t)
  (nudges 0 :type (integer 0) :read-only t)
  (asked 0 :type (integer 0) :read-only t)
  (answered 0 :type (integer 0) :read-only t)
  (answered-age nil :type (or null real) :read-only t)
  (ask-again-p nil :type boolean :read-only t)
  (faults 0 :type (integer 0) :read-only t))

;;; Words and answers shared by the rules

(defconstant +default-round-limit+ 20
  "The round limit of a rally whose opener gave none (DEC-044).")
(defconstant +refusal-limit+ 3
  "The stop refusals that a hold has, after which postal lets the holder stop (DEC-058).")
(defconstant +nudge-limit+ 2
  "The nudges that a hold has before a dropped ball stalls the rally (DEC-059).")
(defconstant +fault-limit+ 3
  "The faults in a row that end a rally as faulted (DEC-053).")

(defun refusal (code message)
  "The outcome of a request that is refused."
  (list :refused code message))

(defun acceptance (bodies value &optional effects)
  "The outcome of a request that is accepted: the BODIES to store, the answer VALUE and, when
there are any, the EFFECTS to carry out."
  (list* :accepted bodies value (and effects (list effects))))

(defun state-word (state)
  (string-downcase (symbol-name state)))

(defun rally-live-p (view)
  (not (eq (rally-view-state view) :ended)))

(defun open-state-p (view)
  "True for the states in which a holder holds the turn."
  (member (rally-view-state view) '(:open :paused :stalled)))

(defun party-of (view launch)
  (find launch (rally-view-parties view) :key #'rally-party-launch :test #'string=))

(defun other-party (view party)
  (find party (rally-view-parties view) :test-not #'eq))

(defun party-labelled (view label)
  (and label (find label (rally-view-parties view) :key #'rally-party-label :test #'equal)))

(defun opener-party (view)
  (find-if #'rally-party-opener-p (rally-view-parties view)))

(defun round-number (passes)
  "The round that PASSES turn passes have reached: a round is two passes."
  (1+ (floor passes 2)))

;;; Opening a rally

(defstruct (open-launch (:predicate nil) (:copier nil))
  "A launch as the open reads it. BUSY-P: it is in a live rally. CONFINEMENT is \"jailed\" or
\"unjailed\"."
  (address (error "ADDRESS is required.") :type string :read-only t)
  (standing (error "STANDING is required.") :type (member :live :retired) :read-only t)
  (project (error "PROJECT is required.") :type string :read-only t)
  (confinement (error "CONFINEMENT is required.") :type string :read-only t)
  (worktree (error "WORKTREE is required.") :type string :read-only t)
  (busy-p nil :type boolean :read-only t))

(defstruct (open-reads (:predicate nil) (:copier nil))
  "CALLER and OTHER are open-launches, OTHER NIL when `with` names no stored launch. REFEREES are
the registered names, RALLY the new rally's ID."
  (caller (error "CALLER is required.") :type open-launch :read-only t)
  (other nil :type (or null open-launch) :read-only t)
  (referees nil :type list :read-only t)
  (rally (error "RALLY is required.") :type string :read-only t))

(defun jailed-p (launch)
  (string= (open-launch-confinement launch) "jailed"))

(defun open-refusal (request reads)
  "The refusal of REQUEST, in design section 4's order, or NIL. Rule 1's limit needs no check: the
request cannot hold one outside 1 to 20."
  (let* ((caller (open-reads-caller reads))
         (other (open-reads-other reads))
         (referee (rally-open-referee request))
         (problem (rally-open-problem referee (rally-open-reference request)
                                      (rally-open-mine request) (rally-open-theirs request))))
    (cond ((eq (open-launch-standing caller) :retired)
           (refusal :retired "this launch has retired"))
          (problem
           (refusal :bad-message problem))
          ((or (null other) (eq (open-launch-standing other) :retired))
           (refusal :no-such-launch
                    (format nil "no live launch has the ID ~A"
                            (launch-id-text (rally-open-with request)))))
          ((string= (open-launch-address other) (open-launch-address caller))
           (refusal :bad-message "a rally needs another launch than the caller"))
          ((string/= (open-launch-project other) (open-launch-project caller))
           (refusal :other-project "rallies stay within a project"))
          ((or (open-launch-busy-p caller) (open-launch-busy-p other))
           (refusal :rally-busy "a launch of this rally is already in a live rally"))
          ((and (jailed-p caller) (not (jailed-p other)))
           (refusal :jail-upwards "a jailed launch cannot open a rally with an unjailed one"))
          ((and referee (not (member referee (open-reads-referees reads) :test #'string=)))
           (refusal :no-such-referee (format nil "no referee is registered as ~A" referee)))
          ((and referee (string/= (open-launch-worktree caller) (open-launch-worktree other)))
           (refusal :worktree-differs
                    "a rally with a referee needs both launches in the same worktree")))))

(defun asking (rally generation)
  "The bodies and the effect that ask the referee of RALLY for GENERATION, as two values."
  (values (list (list :referee-asked :rally rally :generation generation))
          (list (list :ask-referee rally generation))))

(defun opened-answer (request reads)
  "The acceptance of REQUEST: without a referee the rally opens with the opener holding, with one
it binds and asks."
  (let* ((caller (open-reads-caller reads))
         (other (open-reads-other reads))
         (referee (rally-open-referee request))
         (rally (open-reads-rally reads))
         (state (if referee :binding :open)))
    (multiple-value-bind (ask effects) (and referee (asking rally 1))
      (acceptance
       (cons (list :rally-opened :rally rally :state state :referee referee
                                 :reference (rally-open-reference request)
                                 :worktree (and referee (open-launch-worktree caller))
                                 :project (open-launch-project caller)
                                 :round-limit (or (rally-open-limit request) +default-round-limit+)
                                 :holder (and (not referee) (open-launch-address caller))
                                 :parties (list (list :launch (open-launch-address caller)
                                                      :opener t :label (rally-open-mine request))
                                                (list :launch (open-launch-address other)
                                                      :opener nil :label (rally-open-theirs request))))
             ask)
       (json-object "rally" rally "state" (state-word state))
       effects))))

(defun open-answer (request reads)
  "The outcome of a fresh rally-open REQUEST: (:REFUSED CODE MESSAGE), or (:ACCEPTED BODIES VALUE
[EFFECTS]), as the mail rules give. The other party is sent nothing: its first turn notice is its
first word of the rally."
  (or (open-refusal request reads)
      (opened-answer request reads)))

;;; Notices: their words

(defparameter *close-words* "To end the rally, use postal_rally_close.")

(defun standing-words (view party other)
  "What PARTY is in the rally and how the turn passes: the referee and its label, or the next message."
  (if (rally-view-referee view)
      (format nil "Referee ~A ~A: you are the ~A."
              (rally-view-referee view) (rally-view-reference view) (rally-party-label party))
      (format nil "No referee: your next message to ~A passes the turn." (rally-party-name other))))

(defun action-words (view &optional (when-words ""))
  "What to do while holding the turn, or NIL without a referee. WHEN-WORDS follow `Act on` ... ."
  (and (rally-view-referee view)
       (format nil "Act on ~A in its own system~A; the turn passes when the referee says so."
               (rally-view-reference view) when-words)))

(defun joined (&rest sentences)
  (format nil "~{~A~^ ~}" (remove nil sentences)))

(defun turn-words (lead view party other passes)
  "The words of a turn notice or a nudge to PARTY, who holds the turn."
  (format nil "postal: ~A in rally ~A with ~A (round ~D/~D). ~A~%~A"
          lead (short-id (rally-view-id view)) (rally-party-name other)
          (round-number passes) (rally-view-round-limit view)
          (standing-words view party other)
          (joined (action-words view) *close-words*)))

(defun stop-check-words (view party other)
  "The words that a refused stop gives to the holder."
  (format nil "postal: you hold the turn in rally ~A with ~A (round ~D/~D). ~A~%~A"
          (short-id (rally-view-id view)) (rally-party-name other)
          (round-number (rally-view-passes view)) (rally-view-round-limit view)
          (standing-words view party other)
          (joined (or (action-words view " before you stop") "Send that message before you stop.")
                  (format nil "If you need the human, say so and stop: after ~D refusals in a turn ~
                               postal lets you stop."
                          +refusal-limit+)
                  *close-words*)))

(defun bound-words (view party other holder)
  (format nil "postal: rally ~A with ~A is open. Referee ~A ~A bound you as ~A; ~A holds the first turn.~%~A"
          (short-id (rally-view-id view)) (rally-party-name other)
          (rally-view-referee view) (rally-view-reference view) (rally-party-label party)
          (if (eq holder party) "you" (rally-party-name holder))
          *close-words*))

(defun refusal-words (view party other refusal)
  (format nil "postal: rally ~A with ~A was refused: ~A"
          (short-id (rally-view-id view)) (rally-party-name other)
          (ecase refusal
            (:already-over (format nil "the referee says ~A is already over."
                                   (rally-view-reference view)))
            (:roles-differ (format nil "the referee does not know the roles ~A and ~A."
                                   (rally-party-label party) (rally-party-label other))))))

(defun reason-words (view reason)
  (ecase reason
    (:closed "it was closed")
    (:stopped "the human stopped it")
    (:over "the referee says it is over")
    (:limit (format nil "it reached its limit of ~D rounds" (rally-view-round-limit view)))
    (:faulted (format nil "the referee failed ~D times in a row" +fault-limit+))
    (:party-gone "a party's session ended")))

(defun ended-words (view other reason)
  (format nil "postal: rally ~A with ~A has ended: ~A. Mail between you is ordinary again."
          (short-id (rally-view-id view)) (rally-party-name other) (reason-words view reason)))

(defun stalled-words (view holder other)
  (format nil "postal: rally ~A between ~A and ~A has stalled (~D/~D): ~A did not act after ~D ~
               nudges. Stop it with `postal rally stop ~A`."
          (short-id (rally-view-id view)) (rally-party-name holder) (rally-party-name other)
          (round-number (rally-view-passes view)) (rally-view-round-limit view)
          (rally-party-name holder) +nudge-limit+ (short-id (rally-view-id view))))

(defun notice-text (kind view party other &key reason refusal holder (passes (rally-view-passes view)))
  "The words of a notice of KIND: :TURN, :NUDGE, :BOUND, :REFUSED, :ENDED, :STALLED or :STOP-CHECK.
They are fixed text and values of VIEW only, never a peer's or the referee's text (DEC-032). PARTY
is the party the words address, or the holder for :STALLED, and OTHER the other one. PASSES is the
pass count the words speak of (a pass's words speak of the new one); REASON and REFUSAL say how an
end came; HOLDER is the party that holds the first turn, for :BOUND."
  (ecase kind
    (:turn (turn-words "your turn" view party other passes))
    (:nudge (turn-words "reminder, it is still your turn" view party other passes))
    (:stop-check (stop-check-words view party other))
    (:bound (bound-words view party other holder))
    (:refused (refusal-words view party other refusal))
    (:ended (ended-words view other reason))
    (:stalled (stalled-words view party other))))

;;; Notices: their bodies

(defstruct (rally-reads (:predicate nil) (:copier nil))
  "What a pass or an end reads besides the view. OPEN-WAKES are the old holder's open wakes.
NOTICE-PENDING-P: the delivery of the view's notice is still unacknowledged. NOTICES are the
(MESSAGE . DELIVERY) IDs that were minted before the decision, at most two are used, in the order of
the bodies: a bind's turn notice then its bound notice, an end's notices in party order."
  (open-wakes nil :type list :read-only t)
  (notice-pending-p nil :type boolean :read-only t)
  (notices nil :type list :read-only t))

(defun minted-notice (reads index)
  (or (nth index (rally-reads-notices reads))
      (error "No notice was minted for position ~D." index)))

(defun notice-body (kind recipient text ids rally &key wake)
  "The :MESSAGE-SENT body of a notice from postal, sender-less, with the IDs (MESSAGE . DELIVERY)."
  (list :message-sent :launch nil :message (car ids) :kind kind :text text :quiet nil
                      :follows nil :delivery (cdr ids) :recipient recipient :reply-to nil
                      :wake wake :rally rally))

(defun turn-notice-bodies (view kind party other ids passes)
  "The bodies of a turn notice, or a nudge when KIND is :NUDGE, to PARTY, and the fact that it is
now N. IDS is its (MESSAGE . DELIVERY)."
  (list (notice-body "turn-notice" (rally-party-launch party)
                     (notice-text kind view party other :passes passes) ids (rally-view-id view)
                     :wake t)
        (list :rally-noticed :rally (rally-view-id view) :delivery (cdr ids))))

(defun settle-notice-bodies (view reads)
  "The bodies that acknowledge the holder's pending turn notice and settle its wake, as an ack does."
  (let ((notice (rally-view-notice view)))
    (and notice
         (rally-reads-notice-pending-p reads)
         (cons (list :delivery-acknowledged :launch (rally-view-holder view) :delivery notice)
               (see (rally-reads-open-wakes reads) (list notice))))))

;;; Ends, binds and passes

(defun end-notice-body (view reason refusal party ids)
  "The quiet rally notice to PARTY that the rally ended."
  (notice-body "rally-notice" (rally-party-launch party)
               (if (eq reason :refused)
                   (notice-text :refused view party (other-party view party) :refusal refusal)
                   (notice-text :ended view party (other-party view party) :reason reason))
               ids (rally-view-id view)))

(defun final-pass-p (view)
  "True when one more pass completes the last round."
  (= (1+ (rally-view-passes view)) (* 2 (rally-view-round-limit view))))

(defun end-bodies (view reason reads &key refusal (settle-p t))
  "The bodies of every end: the fact, which clears holder and hold, the settling of the pending turn
notice unless SETTLE-P is NIL, and a quiet notice to each party, to the opener only for a refusal."
  (let ((recipients (if (eq reason :refused)
                        (list (opener-party view))
                        (rally-view-parties view))))
    (append (list (list :rally-ended :rally (rally-view-id view) :reason reason :refusal refusal
                                     :passes (if (eq reason :limit)
                                                 (* 2 (rally-view-round-limit view))
                                                 (rally-view-passes view))))
            (and settle-p (settle-notice-bodies view reads))
            (loop for party in recipients
                  for index from 0
                  collect (end-notice-body view reason refusal party (minted-notice reads index))))))

(defun bind-bodies (view holder-launch reads)
  "Rule 7: the rally opens for HOLDER-LAUNCH, who gets a turn notice, and the opener its outcome."
  (let* ((holder (party-of view holder-launch))
         (opener (opener-party view)))
    (append (list (list :rally-bound :rally (rally-view-id view) :holder holder-launch))
            (turn-notice-bodies view :turn holder (other-party view holder)
                                (minted-notice reads 0) 0)
            (list (notice-body "rally-notice" (rally-party-launch opener)
                               (notice-text :bound view opener (other-party view opener)
                                                   :holder holder)
                               (minted-notice reads 1) (rally-view-id view))))))

(defun turn-pass-bodies (view to-launch reads)
  "The one function for a pass of the turn to TO-LAUNCH: the new hold, the turn notice and the
settling of the old holder's. The pass that completes the last round is the end `limit` instead,
with no turn notice. A paused or a stalled rally opens again."
  (if (final-pass-p view)
      (end-bodies view :limit reads)
      (let* ((to (party-of view to-launch))
             (passes (1+ (rally-view-passes view))))
        (append (list (list :turn-passed :rally (rally-view-id view) :holder to-launch
                                         :passes passes))
                (and (not (eq (rally-view-state view) :open))
                     (list (list :rally-state-changed :rally (rally-view-id view) :state :open)))
                (turn-notice-bodies view :turn to (other-party view to) (minted-notice reads 0)
                                    passes)
                (settle-notice-bodies view reads)))))

;;; The transition table

(defun labels-match-p (view parties)
  "True when PARTIES are the two role labels of the rally."
  (let ((labels (mapcar #'rally-party-label (rally-view-parties view))))
    (and (= (length parties) (length labels))
         (null (set-exclusive-or labels parties :test #'equal)))))

(defun pass-target (view event)
  "The launch that EVENT passes the turn to, or NIL: an answer naming the other party, or the
holder's message in a rally without a referee."
  (when (open-state-p view)
    (let ((holder (rally-view-holder view)))
      (case (first event)
        (:answer (let ((party (party-labelled view (getf (rest event) :turn))))
                   (and party (string/= (rally-party-launch party) holder)
                        (rally-party-launch party))))
        (:message (and (null (rally-view-referee view))
                       (string= (getf (rest event) :from) holder)
                       (rally-party-launch (other-party view (party-of view holder)))))))))

(defun transition (view event)
  "Design section 2's table, rules 1 to 10 and 15, for EVENT on VIEW, as values: :END with a reason
and, for a refusal, its kind; :BIND with the new holder's launch; :PASS with the launch that the turn
goes to; or :UNCHANGED. The first row that matches applies, so the clauses keep the table's order.
EVENT is (:PARTY-GONE), (:STOP), (:CLOSE), (:FAULT), (:ANSWER :TURN label :OVER flag :PARTIES labels)
or (:MESSAGE :FROM launch). Rules 11 to 14 (interrupt, resume, the dropped ball) join before the last
clause."
  (let ((kind (first event))
        (binding-p (eq (rally-view-state view) :binding))
        (over-p (getf (rest event) :over))
        (target (pass-target view event)))
    (cond ((not (rally-live-p view)) :unchanged)
          ((eq kind :party-gone) (values :end :party-gone))                          ; 1
          ((eq kind :stop) (values :end :stopped))                                   ; 2
          ((eq kind :close) (values :end :closed))                                   ; 3
          ((and (eq kind :fault)
                (>= (1+ (rally-view-faults view)) +fault-limit+))
           (values :end :faulted))                                                   ; 4
          ((and binding-p (eq kind :answer) over-p)
           (values :end :refused :already-over))                                     ; 5
          ((and binding-p (eq kind :answer)
                (not (labels-match-p view (getf (rest event) :parties))))
           (values :end :refused :roles-differ))                                     ; 6
          ((and binding-p (eq kind :answer))
           (let ((holder (party-labelled view (getf (rest event) :turn))))           ; 7
             (if holder
                 (values :bind (rally-party-launch holder))
                 :unchanged)))
          ((and (open-state-p view) (eq kind :answer) over-p)
           (values :end :over))                                                      ; 8
          ((and target (final-pass-p view)) (values :end :limit))                    ; 9
          (target (values :pass target))                                             ; 10
          (t :unchanged))))                                                          ; 15

(defun transition-bodies (view event reads &key (settle-p t))
  "The bodies of the transition of EVENT on VIEW. SETTLE-P NIL leaves the pending turn notice of an
end to the caller, which strands it."
  (multiple-value-bind (kind first second) (transition view event)
    (ecase kind
      (:unchanged '())
      (:end (end-bodies view first reads :refusal second :settle-p settle-p))
      (:bind (bind-bodies view first reads))
      (:pass (turn-pass-bodies view first reads)))))

;;; Asking the referee

(defun ask-bodies (view)
  "The bodies and the effects, as two values, that mark VIEW's referee to be asked: the next
generation when no run is outstanding, else a note to ask again once, and nothing without a referee."
  (cond ((or (null (rally-view-referee view)) (not (rally-live-p view)))
          (values '() '()))
        ((= (rally-view-asked view) (rally-view-answered view))
         (asking (rally-view-id view) (1+ (rally-view-asked view))))
        ((rally-view-ask-again-p view)
         (values '() '()))
        (t (values (list (list :referee-again :rally (rally-view-id view))) '()))))

(defun activity-bodies (view launch)
  "The bodies and the effects of rally activity by LAUNCH: that it acted, then the ask."
  (if (rally-live-p view)
      (multiple-value-bind (bodies effects) (ask-bodies view)
        (values (cons (list :party-acted :rally (rally-view-id view) :launch launch) bodies)
                effects))
      (values '() '())))

;;; The referee's answer

(defstruct (referee-answer (:predicate nil) (:copier nil))
  "A good answer: TURN is a role label, or NIL when OVER; PARTIES are the two labels."
  (turn nil :type (or null string) :read-only t)
  (over nil :type boolean :read-only t)
  (parties nil :type list :read-only t))

(defun answer-from (object)
  "The REFEREE-ANSWER in OBJECT, or NIL when it is not {turn, over, parties}: `turn` a label, null
only when `over`, and two labels. Other fields are ignored."
  (multiple-value-bind (turn turn-p) (gethash "turn" object)
    (multiple-value-bind (over over-p) (gethash "over" object)
      (let ((parties (gethash "parties" object)))
        (when (and turn-p over-p
                   (or (stringp turn) (eq turn 'null))
                   (member over '(t nil))
                   (simple-vector-p parties)
                   (= (length parties) 2)
                   (every #'stringp parties)
                   (or over (stringp turn)))
          (make-referee-answer :turn (and (stringp turn) turn) :over over
                               :parties (coerce parties 'list)))))))

(defun answer-fault (view answer)
  "The fault code of ANSWER, a shaped answer, against the labels of VIEW, or NIL. While binding,
other labels are not a fault: rule 6 refuses the rally."
  (let ((turn (referee-answer-turn answer)))
    (cond ((labels-match-p view (referee-answer-parties answer))
           (and turn (not (party-labelled view turn)) :not-a-party))
          ((eq (rally-view-state view) :binding) nil)
          (t :roles-differ))))

(defun parse-answer (view &key exit stdout failure)
  "A run's result as two values: the REFEREE-ANSWER, or NIL and the fault code. FAILURE is
:START-FAILED, :TIMEOUT or :TOO-LONG when the run did not end with an exit status. EXIT and STDOUT, in
octets, otherwise."
  (flet ((fault (code) (values nil code)))
    (cond (failure (fault failure))
          ((not (eql exit 0)) (fault :exit-nonzero))
          (t (let* ((object (read-object stdout))
                    (answer (and object (answer-from object))))
               (cond ((null object) (fault :bad-json))
                     ((null answer) (fault :bad-shape))
                     (t (let ((code (answer-fault view answer)))
                          (if code (fault code) answer)))))))))

(defun answer-outstanding-p (view generation)
  "True when GENERATION is the run that VIEW waits for: asked, and not yet answered."
  (and (rally-live-p view)
       (= generation (rally-view-asked view))
       (> (rally-view-asked view) (rally-view-answered view))))

(defun answered-bodies (view generation reads &key exit stdout failure)
  "The bodies and the effects, as two values, of the referee's answer for GENERATION: none unless it
is the outstanding one. A good answer resets the faults and applies the table, a fault holds the turn
until the third in a row ends the rally, and a rally that is still live asks again if it was marked to."
  (if (not (answer-outstanding-p view generation))
      (values '() '())
      (multiple-value-bind (answer fault) (parse-answer view :exit exit :stdout stdout
                                                              :failure failure)
        (let* ((record (if fault
                           (list :referee-faulted :rally (rally-view-id view) :generation generation
                                                  :code (string-downcase fault))
                           (list :referee-answered :rally (rally-view-id view)
                                                   :generation generation)))
               (event (if fault
                          '(:fault)
                          (list :answer :turn (referee-answer-turn answer)
                                        :over (referee-answer-over answer)
                                        :parties (referee-answer-parties answer))))
               (bodies (cons record (transition-bodies view event reads))))
          (if (and (rally-view-ask-again-p view)
                   (not (find :rally-ended bodies :key #'first)))
              (multiple-value-bind (ask effects) (asking (rally-view-id view) (1+ generation))
                (values (append bodies ask) effects))
              (values bodies '()))))))

;;; Closing

(defun ended-value (view reason send-value)
  "The answer of a close or a stop: the ended rally and why, with the final message's IDs."
  (let ((value (json-object "rally" (rally-view-id view) "state" "ended"
                            "reason" (state-word reason))))
    (when send-value
      (dolist (key '("message" "delivery"))
        (setf (gethash key value) (gethash key send-value))))
    value))

(defun ending-answer (view member-p event reads send-result)
  "The outcome of a close or a stop: refused for no such rally or an ended one, or SEND-RESULT's
refusal, or the end after the final message's bodies."
  (cond ((or (null view) (not member-p))
         (refusal :no-such-rally "no such rally"))
        ((not (rally-live-p view))
         (refusal :rally-ended "that rally has ended"))
        ((eq (first send-result) :refused)
         send-result)
        (t
         (let ((reason (nth-value 1 (transition view event))))
           (acceptance (append (second send-result) (transition-bodies view event reads))
                       (ended-value view reason (third send-result)))))))

(defun close-answer (view launch reads send-result)
  "The outcome of a fresh rally-close by LAUNCH of the rally VIEW, NIL when none is stored. SEND-RESULT
is the outcome of the send rules for the close's text, NIL without text: its refusal refuses the
whole close, its bodies come before the end. A party is read from the party rows, live or not."
  (ending-answer view (and view (party-of view launch)) '(:close) reads send-result))

(defun stop-answer (view reads)
  "The outcome of a fresh rally-stop of the rally VIEW, NIL when none is stored. The human sees every
rally."
  (ending-answer view t '(:stop) reads nil))

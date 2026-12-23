;;;; Rallies: the view of one, and the rules that act on it (SL-008, design sections 2 and 4). Pure,
;;;; without a clock: ages come as numbers. It may use wakes.lisp and never mail.lisp, which calls it.
;;;; It holds the open's refusals, the transition table (rules 1 to 15), the notices, the referee's
;;;; answer, the tick of the check loop, the stop attempt and the interrupt. The rules that need a
;;;; time read ages from the view, as numbers.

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
  (:export #:rally-live-p #:refusal #:acceptance #:rally-view #:rally-reads #:open-reads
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
           #:rally-view-opened-at #:rally-view-fault #:rally-view-end-reason
           #:round-number #:state-word #:party-of
           #:+default-round-limit+ #:+refusal-limit+ #:+nudge-limit+ #:+fault-limit+
           #:make-open-launch #:make-open-reads #:open-answer
           #:make-rally-reads #:rally-reads-open-wakes #:rally-reads-notice-pending-p
           #:rally-reads-notices
           #:transition #:transition-bodies #:turn-pass-bodies #:turn-notice-bodies #:end-bodies
           #:notice-text #:ask-bodies #:activity-bodies #:dropped-ball-p #:rally-tick-bodies
           #:make-hook-reads #:stop-check-answer #:interrupt-answer
           #:parse-answer #:referee-answer-turn #:referee-answer-over #:referee-answer-parties
           #:answered-bodies #:close-answer #:stop-answer
           #:party-acted-body #:rally-other-launch #:rally-retirement-bodies
           #:mail-share-rally #:mail-share-bodies #:mail-share-effects #:mail-share-value
           #:mail-share-free-p #:rally-mail-share #:close-share))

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
acknowledged. STOP-ALLOWED-SINCE-NOTICE-P: the holder's stop attempt was allowed after N. OPENED-AT is the wire's time of the open, FAULT the last fault code and
END-REASON the reason of an ended rally, for the answer of rally-show."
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
  (faults 0 :type (integer 0) :read-only t)
  (opened-at nil :type (or null string) :read-only t)
  (fault nil :type (or null string) :read-only t)
  (end-reason nil :type (or null string) :read-only t))

;;; Words and answers shared by the rules

(defconstant +default-round-limit+ 20
  "The round limit of a rally whose opener gave none (DEC-044).")
(defconstant +refusal-limit+ 3
  "The stop refusals that a hold has, after which postal lets the holder stop (DEC-058).")
(defconstant +nudge-limit+ 2
  "The nudges that a hold has before a dropped ball stalls the rally (DEC-059).")
(defconstant +fault-limit+ 3
  "The faults in a row that end a rally as faulted (DEC-053).")

(defconstant +unseen-notice-limit+ 300
  "The seconds after which an unseen turn notice is a dropped ball (DEC-059 b), and the least
spacing of two nudges.")
(defconstant +idle-limit+ 1800
  "The seconds without an act of the holder, since its notice, that are a dropped ball (DEC-059 c).")
(defconstant +stop-deadline+ 5
  "The seconds after which an unresolved stop attempt of the holder is recorded as allowed.")
(defconstant +answer-timer+ 60
  "The seconds after which a referee that is not running is asked again.")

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
  "True when VIEW is a rally that has not ended. No rally (NIL) is not live."
  (and view (not (eq (rally-view-state view) :ended))))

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
                  (format nil "If you need the human, say so and stop: after ~D refusals while you hold the turn ~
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

(defun pending-notice (view reads)
  "The delivery of the holder's turn notice when it is still unacknowledged, else NIL."
  (and (rally-reads-notice-pending-p reads) (rally-view-notice view)))

(defun see-notice-bodies (view reads)
  "The bodies that stand down the wake of the holder's pending turn notice, as an ack does."
  (let ((notice (pending-notice view reads)))
    (and notice (see (rally-reads-open-wakes reads) (list notice)))))

(defun settle-notice-bodies (view reads)
  "The bodies that acknowledge the holder's pending turn notice and settle its wake, as an ack does."
  (let ((notice (pending-notice view reads)))
    (and notice
         (cons (list :delivery-acknowledged :launch (rally-view-holder view) :delivery notice)
               (see-notice-bodies view reads)))))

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

(defun end-bodies (view reason reads &key refusal (settle-p t) except)
  "The bodies of every end: the fact, which clears holder and hold, the settling of the pending turn
notice unless SETTLE-P is NIL, and a quiet notice to each party, to the opener only for a refusal, and
to none that is the launch EXCEPT."
  (let ((recipients (remove except
                            (if (eq reason :refused)
                                (list (opener-party view))
                                (rally-view-parties view))
                            :key #'rally-party-launch :test #'equal)))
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
                                         :passes passes :from (rally-view-holder view)))
                (and (not (eq (rally-view-state view) :open))
                     (list (state-changed-body view :open)))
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

(defun dropped-ball-p (view)
  "True when the holder of the open rally VIEW has dropped the ball (design section 2, DEC-059),
measured from N, the latest turn notice of the hold. N counts as seen when it is the open itself,
which has no notice. a: a stop of the holder was allowed since N. b: N is unseen, no turn of the
holder has started since N, and N is 5 minutes old. c: the holder is engaged with N, seen or a turn
started since, and 30 minutes have passed since the later of N and its last act."
  (let ((age (rally-view-notice-age view))
        (holder (party-of view (rally-view-holder view))))
    (and (eq (rally-view-state view) :open) holder age
         (let* ((turn-age (rally-party-turn-age holder))
                (turned-p (and turn-age (< turn-age age)))
                (seen-p (or (null (rally-view-notice view)) (rally-view-notice-seen-p view))))
           (or (rally-view-stop-allowed-since-notice-p view)
               (and (not seen-p) (not turned-p) (>= age +unseen-notice-limit+))
               (and (or seen-p turned-p)
                    (>= (min age (or (rally-party-act-age holder) age)) +idle-limit+)))))))

(defun nudge-due-p (view)
  "True when the hold has had fewer than 2 nudges, the last (which is N) 5 minutes ago."
  (and (< (rally-view-nudges view) +nudge-limit+)
       (or (zerop (rally-view-nudges view))
           (>= (rally-view-notice-age view) +unseen-notice-limit+))))

(defun transition (view event)
  "Design section 2's table for EVENT on VIEW, as values: :END with a reason and, for a refusal, its
kind; :BIND with the new holder's launch; :PASS with the launch that the turn goes to; :PAUSE,
:RESUME, :NUDGE or :STALL; or :UNCHANGED. The first row that matches applies, so the clauses keep the
table's order. EVENT is (:PARTY-GONE), (:STOP), (:CLOSE), (:FAULT), (:ANSWER :TURN label :OVER flag
:PARTIES labels), (:MESSAGE :FROM launch), (:INTERRUPT :FROM launch), (:TURN-START :FROM launch) or
(:TICK)."
  (let* ((kind (first event))
         (state (rally-view-state view))
         (binding-p (eq state :binding))
         (over-p (getf (rest event) :over))
         (target (pass-target view event))
         (holder-p (equal (getf (rest event) :from) (rally-view-holder view)))
         (dropped-p (and (eq kind :tick) (dropped-ball-p view))))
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
          ((and (eq kind :interrupt) (eq state :open) holder-p) :pause)              ; 11
          ((and (eq kind :turn-start) (eq state :paused) holder-p) :resume)          ; 12
          ((and dropped-p (nudge-due-p view)) :nudge)                                ; 13
          ((and dropped-p (>= (rally-view-nudges view) +nudge-limit+)) :stall)       ; 14
          (t :unchanged))))                                                          ; 15

(defun state-changed-body (view state)
  (list :rally-state-changed :rally (rally-view-id view) :state state))

(defun pause-bodies (view reads)
  "Rule 11: the rally pauses and the wake of the pending turn notice stands down. The notice stays
unacknowledged: the holder reads it at its next turn start, which resumes the rally."
  (cons (list :rally-paused :rally (rally-view-id view) :delivery (rally-view-notice view))
        (see-notice-bodies view reads)))

(defun nudge-bodies (view reads)
  "Rule 13: a nudge is a new turn notice to the holder, which is N from now on, and the superseded
notice is settled."
  (let* ((holder (party-of view (rally-view-holder view)))
         (nudges (1+ (rally-view-nudges view))))
    (append (turn-notice-bodies view :nudge holder (other-party view holder)
                                (minted-notice reads 0) (rally-view-passes view))
            (list (list :rally-nudged :rally (rally-view-id view) :nudges nudges))
            (settle-notice-bodies view reads))))

(defun stall-bodies (view reads)
  "Rule 14: the rally stalls for the rest of the hold, and the human gets a rally notice."
  (let ((holder (party-of view (rally-view-holder view))))
    (list (state-changed-body view :stalled)
          (notice-body "rally-notice" "human"
                       (notice-text :stalled view holder (other-party view holder))
                       (minted-notice reads 0) (rally-view-id view)))))

(defun transition-bodies (view event reads &key (settle-p t) except)
  "The bodies of the transition of EVENT on VIEW. SETTLE-P NIL leaves the pending turn notice of an
end to the caller, which strands it, and EXCEPT is a launch that an end sends no notice to."
  (multiple-value-bind (kind first second) (transition view event)
    (ecase kind
      (:unchanged '())
      (:end (end-bodies view first reads :refusal second :settle-p settle-p :except except))
      (:bind (bind-bodies view first reads))
      (:pass (turn-pass-bodies view first reads))
      (:pause (pause-bodies view reads))
      (:resume (list (state-changed-body view :open)))
      (:nudge (nudge-bodies view reads))
      (:stall (stall-bodies view reads)))))

;;; Asking the referee

(defun ask-bodies (view)
  "The bodies and the effects, as two values, that mark VIEW's referee to be asked: the next
generation when no run is outstanding, else a note to ask again once, and nothing without a referee
or a live rally (VIEW may be NIL)."
  (cond ((or (not (rally-live-p view)) (null (rally-view-referee view)))
          (values '() '()))
        ((= (rally-view-asked view) (rally-view-answered view))
         (asking (rally-view-id view) (1+ (rally-view-asked view))))
        ((rally-view-ask-again-p view)
         (values '() '()))
        (t (values (list (list :referee-again :rally (rally-view-id view))) '()))))

(defun party-acted-body (view launch)
  "The fact that LAUNCH acted in the rally VIEW: its last act, for condition c of the dropped ball."
  (list :party-acted :rally (rally-view-id view) :launch launch))

(defun activity-bodies (view launch)
  "The bodies and the effects of rally activity by LAUNCH: that it acted, then the ask."
  (if (rally-live-p view)
      (multiple-value-bind (bodies effects) (ask-bodies view)
        (values (cons (party-acted-body view launch) bodies) effects))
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

;;; The tick

(defun tick-ask (view claims fresh)
  "Steps 1 and 2 of the tick, as bodies and effects: a run that is outstanding with no claim is
restarted, else a rally that is FRESH or has waited for 60 seconds with no run is asked. CLAIMS and
FRESH are lists of rally IDs."
  (let ((id (rally-view-id view))
        (outstanding-p (> (rally-view-asked view) (rally-view-answered view))))
    (cond ((or (null (rally-view-referee view)) (not (rally-live-p view)))
           (values '() '()))
          ((and outstanding-p (not (member id claims :test #'string=)))
           (values '() (list (list :ask-referee id (rally-view-asked view)))))
          ((member id fresh :test #'string=)
           (ask-bodies view))
          ((and (not outstanding-p) (rally-view-answered-age view)
                (>= (rally-view-answered-age view) +answer-timer+))
           (ask-bodies view))
          (t (values '() '())))))

(defun stop-deadline-bodies (view)
  "Step 3 of the tick: the holder's stop attempt in this hold is still unresolved 5 seconds after it
began, so its hook has given up: the attempt is allowed, and that is the holder's drop marker."
  (let* ((holder (rally-view-holder view))
         (party (and holder (party-of view holder)))
         (attempt (and party (rally-party-holder-attempt party))))
    (and (eq (rally-view-state view) :open) attempt
         (null (stop-attempt-outcome attempt))
         (= (stop-attempt-hold attempt) (rally-view-passes view))
         (>= (stop-attempt-age attempt) +stop-deadline+)
         (list (list :stop-resolved :launch holder :attempt (stop-attempt-id attempt)
                                    :outcome :allowed)
               (list :stop-allowed :rally (rally-view-id view))))))

(defun rally-tick-bodies (view reads &key claims fresh)
  "The bodies and the effects, as two values, of one tick of the live rally VIEW, in the order of
design section 4: the ask (restart, fresh or timer), the stop deadline, the dropped ball. The deadline
and the dropped ball are exclusive in one tick: a :STOP-ALLOWED of the same transaction would count as
\"since N\" for the nudge that it came with, so the drop is found by the next tick. CLAIMS are the IDs of
the rallies with a run, FRESH those not yet asked since the broker started. A tick that changes nothing
gives no bodies."
  (multiple-value-bind (ask effects) (tick-ask view claims fresh)
    (let ((deadline (stop-deadline-bodies view)))
      (values (append ask
                      (or deadline (transition-bodies view '(:tick) reads)))
              effects))))

;;; Hooks: the stop attempt and the interrupt

(defstruct (hook-reads (:predicate nil) (:copier nil))
  "What a hook request of a launch reads besides its rally view. RUN-CURRENT-P: the connection's run
is the launch's current run. TURN: the launch's stored current turn. ATTEMPT: the stop attempt that
the launch stored under the request's ID, and ATTEMPT-RALLY the rally that it belongs to."
  (run-current-p t :type boolean :read-only t)
  (turn nil :type (or null string) :read-only t)
  (attempt nil :type (or null stop-attempt) :read-only t)
  (attempt-rally nil :type (or null string) :read-only t))

(defun stop-value (view launch &key hold pending)
  "The answer of a stop-check: the HOLD and PENDING flags, and while LAUNCH is in the live rally VIEW
its ID and the words."
  (let ((party (and view (rally-live-p view) (party-of view launch))))
    (apply #'json-object
           "hold" hold
           (append (and party (list "rally" (rally-view-id view)))
                   (list "pending" pending)
                   (and party (list "words" (notice-text :stop-check view party
                                                         (other-party view party))))))))

(defun may-refuse-p (view launch)
  "True when LAUNCH holds the open rally VIEW and has refusals left in the hold."
  (and (eq (rally-view-state view) :open)
       (equal launch (rally-view-holder view))
       (< (rally-view-refusals view) +refusal-limit+)))

(defun stop-resolution (view launch attempt)
  "The bodies and the outcome, as two values, of resolving ATTEMPT of LAUNCH now: refused while
the open rally's holder has refusals left, else allowed. Only an allowed stop of the holder of an
open rally is the drop marker (condition a)."
  (let ((id (rally-view-id view))
        (refused-p (may-refuse-p view launch)))
    (values (append (list (list :stop-resolved :launch launch :attempt (stop-attempt-id attempt)
                                               :outcome (if refused-p :refused :allowed)))
                    (cond (refused-p
                           (list (list :stop-refused :rally id
                                                     :refusals (1+ (rally-view-refusals view)))))
                          ((and (eq (rally-view-state view) :open)
                                (equal launch (rally-view-holder view)))
                           (list (list :stop-allowed :rally id)))))
            (if refused-p :refused :allowed))))

(defun stop-decision (view launch attempt bodies effects)
  "Rules 5 and 6 for ATTEMPT, after BODIES and EFFECTS of its first request: pending while it waits
for a generation above the answered one, whoever holds, else resolved now."
  (if (and (stop-attempt-generation attempt)
           (> (stop-attempt-generation attempt) (rally-view-answered view)))
      (acceptance bodies (stop-value view launch :pending t) effects)
      (multiple-value-bind (resolution outcome) (stop-resolution view launch attempt)
        (acceptance (append bodies resolution)
                    (stop-value view launch :hold (eq outcome :refused))
                    effects))))

(defun new-stop-attempt (view launch attempt-id)
  "Rule 4: the stop attempt that LAUNCH makes now, its bodies and the effects of its ask."
  (multiple-value-bind (ask effects) (and (rally-view-referee view) (ask-bodies view))
    (let ((generation (and (rally-view-referee view) (1+ (rally-view-asked view)))))
      (values (make-stop-attempt :id attempt-id :hold (rally-view-passes view)
                                 :generation generation :age 0)
              (cons (list :stop-attempted :rally (rally-view-id view) :launch launch
                                          :attempt attempt-id :hold (rally-view-passes view)
                                          :generation generation)
                    ask)
              effects))))

(defun stored-stop-check (view launch attempt reads)
  "Rule 3: the answer for an ATTEMPT that LAUNCH made before."
  (cond ((or (null view) (not (equal (hook-reads-attempt-rally reads) (rally-view-id view))))
         (acceptance '() (stop-value view launch)))            ; its rally has ended
        ((/= (stop-attempt-hold attempt) (rally-view-passes view))
         (acceptance '() (json-object "expired" t)))
        ((stop-attempt-outcome attempt)
         (acceptance '() (stop-value view launch :hold (eq (stop-attempt-outcome attempt) :refused))))
        (t (stop-decision view launch attempt '() '()))))

(defun stop-check-answer (view launch attempt-id reads)
  "The outcome of a stop-check ATTEMPT-ID by LAUNCH, in design section 7's order. VIEW is the live
rally of LAUNCH, NIL if none, and READS a hook-reads. The first request of an attempt stores it and
asks the referee, the polls only read."
  (let ((attempt (hook-reads-attempt reads)))
    (cond ((not (hook-reads-run-current-p reads))                     ; 1
           (acceptance '() (stop-value nil launch)))
          (attempt (stored-stop-check view launch attempt reads))     ; 3
          ((null view) (acceptance '() (stop-value nil launch)))      ; 2
          (t (multiple-value-bind (new bodies effects) (new-stop-attempt view launch attempt-id)
               (stop-decision view launch new bodies effects))))))    ; 4, 5, 6

(defun interrupt-answer (view launch turn reads rally-reads)
  "The outcome of a report-interrupt of TURN by LAUNCH, whose live rally is VIEW, NIL if none.
It pauses (rule 11) only from the current run, naming the stored current turn of a holder of an open
rally. Anything else is answered and changes nothing. The value is {rally, state} of the rally
that LAUNCH is in, else empty. RALLY-READS are those of a pass."
  (let* ((event (list :interrupt :from launch))
         (pause-p (and view
                       (hook-reads-run-current-p reads)
                       (hook-reads-turn reads)
                       (equal turn (hook-reads-turn reads))
                       (eq :pause (transition view event)))))
    (acceptance (and pause-p (transition-bodies view event rally-reads))
                (if view
                    (json-object "rally" (rally-view-id view)
                                 "state" (state-word (if pause-p :paused (rally-view-state view))))
                    (json-object)))))

;;; Mail between the two parties

(defstruct (mail-share (:predicate nil) (:copier nil))
  "What a rally adds to a message of one party to the other: the RALLY's ID that the message carries,
the BODIES and EFFECTS that follow it, the VALUE of the answer's \"rally\" (NIL for a closing text)
and FREE-P: the message passed the turn or ended the rally, so the cap does not count it (DEC-057)."
  (rally (error "RALLY is required.") :type string :read-only t)
  (bodies '() :type list :read-only t)
  (effects '() :type list :read-only t)
  (value nil :type (or null hash-table) :read-only t)
  (free-p nil :type boolean :read-only t))

(defun mail-rally-p (view from to)
  "True when mail from FROM to TO is rally mail: VIEW is open, paused or stalled, and the two are its
parties. A rally that is binding, or ended, leaves mail ordinary (DEC-050)."
  (and view (open-state-p view) (string/= from to)
       (party-of view from) (party-of view to)))

(defun message-turn (view kind from)
  "The `turn` word of a message's `rally` value for the :KIND of its transition, then the keys and
values that follow it: `woken` or `reason`, where there is one."
  (case kind
    (:pass (list "passed" "woken" (rally-party-name
                                   (other-party view (party-of view from)))))
    (:end (list "ended" "reason" "limit"))
    (t (list (if (rally-view-referee view) "referee" "unchanged")))))

(defun rally-mail-share (view from to reads)
  "The MAIL-SHARE of a message from FROM to TO in the rally VIEW, NIL when mail is ordinary. Without a
referee the holder's message passes the turn, free of the cap; else it is activity, and with one the
referee decides. READS are the reads of a pass."
  (when (mail-rally-p view from to)
    (let* ((event (list :message :from from))
           (kind (transition view event)))
      (multiple-value-bind (bodies effects)
          (if (member kind '(:pass :end))
              (values (transition-bodies view event reads) '())
              (activity-bodies view from))
        (make-mail-share :rally (rally-view-id view) :bodies bodies :effects effects
                         :free-p (and (member kind '(:pass :end)) t)
                         :value (apply #'json-object "id" (rally-view-id view) "turn"
                                       (message-turn view kind from)))))))

(defun close-share (view from to)
  "The MAIL-SHARE of the text of a close by FROM, to TO: rally mail with no wake, pass, ask or turn
notice, so only its rally ID. NIL when mail is ordinary."
  (when (mail-rally-p view from to)
    (make-mail-share :rally (rally-view-id view))))

(defun rally-other-launch (view launch)
  "The launch text of the other party of the live rally VIEW when LAUNCH is a party, else NIL."
  (let ((party (and (rally-live-p view) (party-of view launch))))
    (and party (rally-party-launch (other-party view party)))))

;;; Retirement and new runs

(defun rally-retirement-bodies (view launch reads &key gone-p)
  "Rule 1: the live rally VIEW of LAUNCH, which retires (GONE-P) or starts a new run, ends
`party-gone`, with the end notice to the other party. The pending turn notice is settled with
acknowledgement and `see`, whoever holds it, except that a retiring holder's own is left for
STRAND, which strands it silently. Nothing for no rally."
  (and (rally-live-p view)
       (transition-bodies view '(:party-gone) reads
                          :settle-p (not (and gone-p (equal launch (rally-view-holder view))))
                          :except launch)))

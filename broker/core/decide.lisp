;;;; Every rule about a launch's state: state and input to facts, new memory and effects.

(defpackage #:postal-broker/core/decide
  (:use #:cl)
  (:import-from #:postal-broker/core/fields #:uuid)
  (:import-from #:postal-broker/core/launch-id
                #:launch-id #:launch-id-pid #:launch-id-text #:launch-id-name #:launch-id-from)
  (:import-from #:postal-broker/core/process #:make-process-identity)
  (:import-from #:postal-broker/core/registration
                #:registration #:registration-run #:registration-boot
                #:registration-pid-namespace #:registration-start-ticks
                #:registration-project #:registration-worktree
                #:registration-harness #:registration-confinement
                #:registration-send-cap)
  (:import-from #:postal-broker/core/protocol
                #:request #:request-id #:hello
                #:report-conversation #:report-conversation-conversation
                #:report-turn #:report-turn-turn #:report-notice #:report-notice-deliveries
                #:stop-check #:stop-check-attempt #:report-interrupt #:report-interrupt-turn
                #:rally-stop
                #:list-agents #:send #:inbox #:reply #:ack #:status
                #:cap #:cap-launch #:cap-set
                #:make-protocol-error #:closes-connection-p
                #:hello-result #:report-result #:turn-result #:make-result
                #:wake-result #:wake-result-outcome #:wake-result-reason)
  (:import-from #:postal-broker/core/attachments #:attach #:detach #:forget-hint)
  (:import-from #:postal-broker/core/wakes
                #:wake-reads #:wake-reads-hint #:hint-id
                #:settle-retired #:take-result #:next-step #:see)
  (:import-from #:postal-broker/core/mail
                #:make-caller #:caller-address #:+human-caller+ #:answer-mail #:strand
                #:*old-run-message* #:+default-send-cap+ #:name-holder)
  (:import-from #:postal-broker/core/rally
                #:rally-view #:rally-reads #:make-rally-reads #:rally-view-holder
                #:activity-bodies #:transition-bodies #:party-acted-body #:rally-retirement-bodies
                #:rally-tick-bodies #:answered-bodies #:stop-check-answer #:interrupt-answer)
  (:import-from #:postal-broker/core/notification #:notification)
  (:export #:stored-launch #:make-stored-launch #:make-launch-caller
           #:stored-launch-boot #:stored-launch-pid-namespace
           #:stored-launch-start-ticks #:stored-launch-run
           #:stored-launch-project #:stored-launch-conversation #:stored-launch-turn
           #:stored-launch-sends #:stored-launch-send-cap #:stored-launch-cap-override
           #:stored-launch-retired-p
           #:state #:make-state #:state-stored
           #:turn-reads #:make-turn-reads
           #:turn-reads-pending #:turn-reads-oldest
           #:make-check #:make-hello-received #:make-report-received
           #:make-mail-received #:make-human-mail-received #:make-wake-result-received
           #:make-connection-closed
           #:process-to-check #:names-another-process-p #:new-run-p
           #:make-hook-received #:make-referee-answered #:make-rally-ticked
           #:decide #:decide-human #:decide-rally #:decide-cap #:cap-target #:make-cap-received))

(in-package #:postal-broker/core/decide)

;;; State

(defstruct (stored-launch (:predicate nil) (:copier nil))
  "What the launch's row says, as far as a decision depends on it. Like the row, it has
no pid: that is always the launch ID's."
  (boot (error "BOOT is required.") :type uuid :read-only t)
  (pid-namespace (error "PID-NAMESPACE is required.") :type (integer 0) :read-only t)
  (start-ticks (error "START-TICKS is required.") :type (integer 0) :read-only t)
  (run (error "RUN is required.") :type uuid :read-only t)
  (project nil :type (or null string) :read-only t)
  (conversation nil :type (or null string) :read-only t)
  (turn nil :type (or null string) :read-only t)
  (sends 0 :type (integer 0) :read-only t)
  (send-cap nil :type (or null (integer 1 1000)) :read-only t)
  (cap-override nil :type (or null (integer 1 1000)) :read-only t)
  (retired-p nil :type boolean :read-only t))

(defstruct (state (:predicate nil) (:copier nil))
  "STORED is NIL when the launch has no row. ATTACHMENTS is the memory."
  (launch-id (error "LAUNCH-ID is required.") :type launch-id :read-only t)
  (stored (error "STORED is required.") :type (or null stored-launch) :read-only t)
  (attachments (error "ATTACHMENTS is required.") :type list :read-only t)
  (socket-open-p (error "SOCKET-OPEN-P is required.") :type boolean :read-only t))

;;; Inputs. A REGISTRATION is NIL when the launch's file is bad or absent.

(defstruct (check
            (:constructor %make-check
                (registration conclusion evidence undelivered wake-reads rally rally-reads))
            (:predicate nil)
            (:copier nil))
  "The launch's file, and what CONCLUDE says about the process of PROCESS-TO-CHECK.
UNDELIVERED is the mail that is pending when the launch is about to retire, for STRAND.
WAKE-READS is what the wakes of a stored live launch need, or NIL. RALLY is the launch's live rally,
NIL when it has none, and RALLY-READS what the end of it reads."
  (registration nil :type (or null registration) :read-only t)
  (conclusion nil :type (member :present :gone :unknown) :read-only t)
  (evidence nil :type (member :rebooted :process-ended nil) :read-only t)
  (undelivered nil :type list :read-only t)
  (wake-reads nil :type (or null wake-reads) :read-only t)
  (rally nil :type (or null rally-view) :read-only t)
  (rally-reads (make-rally-reads) :type rally-reads :read-only t))

(defun make-check (registration conclusion &optional evidence undelivered wake-reads
                                                     rally (rally-reads (make-rally-reads)))
  "CONCLUSION and EVIDENCE are the values of CONCLUDE. UNDELIVERED only matters with :GONE;
WAKE-READS, RALLY and RALLY-READS only when the launch is stored and live."
  (unless (eq (eq conclusion :gone) (and evidence t))
    (error "Evidence ~S does not belong to ~S." evidence conclusion))
  (%make-check registration conclusion evidence undelivered wake-reads rally rally-reads))

(defstruct (request-received (:constructor nil) (:predicate nil) (:copier nil))
  (connection nil :read-only t)
  (request nil :type request :read-only t))

(defstruct (cap-received
            (:constructor make-cap-received (connection request))
            (:predicate nil)
            (:copier nil))
  "The admin's cap request on CONNECTION, for REQUEST."
  (connection nil :read-only t)
  (request nil :type cap :read-only t))

(defstruct (hello-received
            (:include request-received (request nil :type hello :read-only t))
            (:constructor make-hello-received
                (connection request registration &optional rally (rally-reads (make-rally-reads))))
            (:predicate nil)
            (:copier nil))
  "RALLY is the launch's live rally, NIL when it has none, and RALLY-READS what its end reads, when the
hello starts a new run."
  (registration nil :type (or null registration) :read-only t)
  (rally nil :type (or null rally-view) :read-only t)
  (rally-reads (make-rally-reads) :type rally-reads :read-only t))

(defstruct (turn-reads
            (:constructor make-turn-reads (pending oldest &optional rally))
            (:predicate nil)
            (:copier nil))
  "PENDING is the number of all pending deliveries; OLDEST are the IDs of the oldest ones. RALLY is
the launch's live rally, NIL when it has none."
  (pending (error "PENDING is required.") :type (integer 0) :read-only t)
  (oldest (error "OLDEST is required.") :type list :read-only t)
  (rally nil :type (or null rally-view) :read-only t))

(defstruct (report-received
            (:include request-received
                      (request nil :type (or report-conversation report-notice) :read-only t))
            (:constructor make-report-received (connection run request &optional reads))
            (:predicate nil)
            (:copier nil))
  "RUN is the one that this connection's hello named. READS is the read set for REQUEST:
NIL for a report-conversation, a TURN-READS for a report-turn, or the open wakes for a
report-notice."
  (run nil :type uuid :read-only t)
  (reads nil :type t :read-only t))

(defstruct (mail-received
            (:include request-received)
            (:constructor make-mail-received (connection request reads))
            (:predicate nil)
            (:copier nil))
  "READS is the read set for REQUEST, chosen by its type."
  (reads nil :type t :read-only t))

(defstruct (human-mail-received
            (:include mail-received)
            (:constructor make-human-mail-received (connection request reads))
            (:predicate nil)
            (:copier nil))
  "READS is the read set for a human's REQUEST.")

(defstruct (wake-result-received
            (:include request-received (request nil :type wake-result :read-only t))
            (:constructor make-wake-result-received (connection request reads))
            (:predicate nil)
            (:copier nil))
  "What the adapter did with a wake, or the error that it gave. Its run does not matter."
  (reads nil :type wake-reads :read-only t))

(defstruct (hook-received
            (:include request-received
                      (request nil :type (or stop-check report-interrupt) :read-only t))
            (:constructor make-hook-received
                (connection request rally hook-reads &optional (rally-reads (make-rally-reads))))
            (:predicate nil)
            (:copier nil))
  "A hook's stop-check or report-interrupt. RALLY is the launch's live rally, NIL when it has none,
HOOK-READS what the hook reads of the launch, and RALLY-READS those of a pass or an end."
  (rally nil :type (or null rally-view) :read-only t)
  (hook-reads nil :type t :read-only t)
  (rally-reads (make-rally-reads) :type rally-reads :read-only t))

(defstruct (referee-answered
            (:constructor make-referee-answered
                (rally generation reads &key exit stdout failure))
            (:predicate nil)
            (:copier nil))
  "What the referee's run of GENERATION gave for the rally view RALLY: its EXIT status and STDOUT
octets, or its FAILURE. READS are those of a pass or an end."
  (rally nil :type rally-view :read-only t)
  (generation nil :type (integer 1) :read-only t)
  (reads nil :type rally-reads :read-only t)
  (exit nil :read-only t)
  (stdout nil :read-only t)
  (failure nil :read-only t))

(defstruct (rally-ticked
            (:constructor make-rally-ticked (rally reads &key claims fresh))
            (:predicate nil)
            (:copier nil))
  "One tick of the check loop for the live rally view RALLY. CLAIMS and FRESH are lists of rally IDs:
those with a run, and those not asked since the broker started."
  (rally nil :type rally-view :read-only t)
  (reads nil :type rally-reads :read-only t)
  (claims nil :type list :read-only t)
  (fresh nil :type list :read-only t))

(defstruct (connection-closed
            (:constructor make-connection-closed (connection))
            (:predicate nil)
            (:copier nil))
  (connection nil :read-only t))

;;; The process and the run that a registration names

(defun registration-process (state registration)
  (make-process-identity :pid (launch-id-pid (state-launch-id state))
                         :boot (registration-boot registration)
                         :pid-namespace (registration-pid-namespace registration)
                         :start-ticks (registration-start-ticks registration)))

(defun stored-process (state)
  (let ((stored (state-stored state)))
    (make-process-identity :pid (launch-id-pid (state-launch-id state))
                           :boot (stored-launch-boot stored)
                           :pid-namespace (stored-launch-pid-namespace stored)
                           :start-ticks (stored-launch-start-ticks stored))))

(defun process-to-check (state registration)
  "The process to look for: the stored one, or else the registration's, or else NIL.
A conclusion about any other process could retire a launch that is alive."
  (cond ((state-stored state) (stored-process state))
        (registration (registration-process state registration))))

(defun names-another-process-p (state registration)
  "True when REGISTRATION names another process than the stored one. All runs of a
launch share its process, so this makes the file a bad one."
  (and (state-stored state)
       registration
       (not (equalp (registration-process state registration) (stored-process state)))))

(defun new-run-p (state registration)
  "True when REGISTRATION starts another run of the stored launch."
  (and registration
       (not (names-another-process-p state registration))
       (string/= (registration-run registration)
                 (stored-launch-run (state-stored state)))))

;;; Facts. Each is a name and a plist of every new value, so that a reader needs
;;; neither the row nor the input.

(defun fact (name state &rest values)
  (list* name :launch (launch-id-text (state-launch-id state)) values))

(defparameter *rally-facts*
  '(:rally-opened :rally-bound :turn-passed :rally-noticed :rally-nudged :rally-state-changed
    :rally-ended :referee-asked :referee-again :referee-answered :referee-faulted
    :stop-refused :stop-allowed :rally-paused)
  "The facts of a rally that no launch makes: they name only the rally.")

(defun launch-fact-p (body)
  "True when BODY needs the stamp of a launch: it is no fact of a rally, and carries no :LAUNCH of its
own, as a notice from postal (NIL) and a fact about another launch do."
  (destructuring-bind (name &rest values) body
    (not (or (member name *rally-facts*)
             (loop for key in values by #'cddr thereis (eq key :launch))))))

(defun stamped-by (address bodies)
  "BODIES, which come from the mail and rally rules, as facts of ADDRESS: a launch ID text or
\"human\". A body that names its own launch or is a rally's own fact stays as it is."
  (loop for body in bodies
        collect (if (launch-fact-p body)
                    (list* (first body) :launch address (rest body))
                    body)))

(defun stamped (state bodies)
  "BODIES, which come from the mail rules, as facts of the launch of STATE."
  (stamped-by (launch-id-text (state-launch-id state)) bodies))

(defun notify-effects (facts name project)
  "The :notify effects of the human's FACTS of the launch NAME in PROJECT."
  (loop for fact in facts
        when (destructuring-bind (kind &key recipient &allow-other-keys) fact
               (and (member kind '(:message-sent :notice-sent))
                    (equal recipient "human")))
          collect (multiple-value-bind (title body)
                      (notification fact name project)
                    (list :notify title body (getf (rest fact) :delivery)))))

(defun run-values (registration)
  (list :run (registration-run registration)
        :project (registration-project registration)
        :worktree (registration-worktree registration)
        :harness (registration-harness registration)
        :confinement (registration-confinement registration)
        :send-cap (registration-send-cap registration)))

(defun launch-registered (state registration)
  (apply #'fact :launch-registered state
         :boot (registration-boot registration)
         :pid-namespace (registration-pid-namespace registration)
         :start-ticks (registration-start-ticks registration)
         (run-values registration)))

(defun run-started (state registration)
  "The new run has no conversation yet, and the fact says so."
  (apply #'fact :run-started state
         (append (run-values registration) '(:conversation nil))))

;;; Decisions. The clauses below are the rows of the two tables in SL-003's design,
;;; section 4, and their order matters.

(defun retirement-bodies (state check)
  "The bodies that strand the mail of the launch that CHECK retires, then settle its wakes."
  (let ((wake-reads (check-wake-reads check)))
    (append (strand (launch-id-text (state-launch-id state)) (check-undelivered check))
            (and wake-reads (settle-retired wake-reads)))))

(defun rally-end-bodies (state view reads &key gone-p)
  "The bodies, as facts of the launch of STATE, that end its live rally VIEW because the launch retires
(GONE-P) or starts a new run."
  (stamped state (rally-retirement-bodies view (launch-id-text (state-launch-id state)) reads
                                          :gone-p gone-p)))

(defun attachments-after-retirement (state check)
  "The memory, in which nobody carries the hint that the retirement ended."
  (let* ((attachments (state-attachments state))
         (wake-reads (check-wake-reads check))
         (hint (and wake-reads (wake-reads-hint wake-reads))))
    (if hint
        (forget-hint attachments (hint-id hint))
        attachments)))

(defun take-wake-step (state check)
  "The facts, the new memory and the effects of the one step that CHECK takes for the wakes of a
live launch."
  (let ((stored (state-stored state))
        (wake-reads (check-wake-reads check)))
    (if wake-reads
        (multiple-value-bind (bodies attachments wake)
            (next-step wake-reads (state-attachments state)
                       (stored-launch-run stored) (stored-launch-conversation stored))
          (values (stamped state bodies)
                  attachments
                  (and wake (list (list :wake (car wake) (cdr wake))))))
        (values '() (state-attachments state) '()))))

(defun decide-check (state check)
  "The facts, the new memory and the effects. Only :GONE retires a launch. Unknown changes nothing
but the wakes: a check that neither retires the launch nor finds a new run takes their next step."
  (let* ((stored (state-stored state))
         (registration (check-registration check))
         (conclusion (check-conclusion check))
         (attachments (state-attachments state))
         (open-if-closed (if (state-socket-open-p state) '() '((:open-socket)))))
    (cond ((and stored (stored-launch-retired-p stored))
           (values '() attachments '((:delete-files))))
          ((and stored (eq conclusion :gone))
           (let* ((facts (cons (fact :launch-retired state :evidence (check-evidence check))
                               (append (stamped state (retirement-bodies state check))
                                       (rally-end-bodies state (check-rally check)
                                                         (check-rally-reads check) :gone-p t))))
                  (notifies (notify-effects facts
                                            (launch-id-name (state-launch-id state))
                                            (stored-launch-project stored))))
             (values facts
                     (attachments-after-retirement state check)
                     (append '((:close-socket) (:delete-files)) notifies))))
          ((and stored (new-run-p state registration))
           (values (cons (run-started state registration)
                         (rally-end-bodies state (check-rally check) (check-rally-reads check)))
                   attachments open-if-closed))
          (stored
           (multiple-value-bind (facts attachments wake-effects) (take-wake-step state check)
             (values facts attachments (append open-if-closed wake-effects))))
          ((and registration (eq conclusion :present))
           (values (list (launch-registered state registration)) attachments
                   '((:open-socket))))
          ((and registration (eq conclusion :gone))
           (values '() attachments '((:delete-files))))
          (t
           (values '() attachments '())))))

(defun input-connection (input)
  "The connection that INPUT answers on."
  (etypecase input
    (cap-received (cap-received-connection input))
    (request-received (request-received-connection input))))

(defun input-request (input)
  "The request of INPUT."
  (etypecase input
    (cap-received (cap-received-request input))
    (request-received (request-received-request input))))

(defun answer-effects (input answer)
  (list (list :answer (input-connection input) answer)))

(defun refusal-effects (input code message)
  (let ((answer (make-protocol-error code message (request-id (input-request input)))))
    (append (answer-effects input answer)
            (and (closes-connection-p answer)
                 (list (list :close-connection (input-connection input)))))))

(defun decide-hello (state input)
  (let ((hello (request-received-request input))
        (registration (hello-received-registration input)))
    (values (and (new-run-p state registration)
                 (cons (run-started state registration)
                       (rally-end-bodies state (hello-received-rally input)
                                         (hello-received-rally-reads input))))
            (attach (state-attachments state) (request-received-connection input) hello)
            (answer-effects input
                            (hello-result (request-id hello)
                                          (launch-id-text (state-launch-id state)))))))

(defun make-launch-caller (address stored)
  "The caller of the launch with text ADDRESS, whose stored row is STORED."
  (make-caller address
               (stored-launch-run stored)
               (stored-launch-conversation stored)
               (stored-launch-turn stored)
               (stored-launch-sends stored)
               (or (stored-launch-cap-override stored)
                   (stored-launch-send-cap stored))
               t))

(defun mail-decision (input caller &optional name project)
  "The facts and the effects of the mail request of INPUT from CALLER. With NAME and
PROJECT, the accepted facts also notify the human of the launch's mail."
  (let* ((request (request-received-request input))
         (outcome (answer-mail caller request (mail-received-reads input))))
    (ecase (first outcome)
      (:refused
       (destructuring-bind (code message) (rest outcome)
         (values '() (refusal-effects input code message))))
      (:accepted
       (destructuring-bind (bodies value &optional effects) (rest outcome)
         (let* ((facts (stamped-by (caller-address caller) bodies))
                (answer (answer-effects input (make-result (request-id request) value)))
                (notifies (and name (notify-effects facts name project))))
           (values facts (append answer effects notifies))))))))

(defun decide-mail (state input)
  "The facts and the effects."
  (let ((stored (state-stored state))
        (launch-id (state-launch-id state)))
    (mail-decision input
                   (make-launch-caller (launch-id-text launch-id) stored)
                   (launch-id-name launch-id)
                   (stored-launch-project stored))))

(defun human-request (request)
  "REQUEST when the human socket takes its type; otherwise an error."
  (etypecase request
    ((or list-agents send inbox reply ack status) request)))

(defun decide-human (input)
  "The facts and the effects of a human's mail request."
  (human-request (request-received-request input))
  (mail-decision input +human-caller+))

(defun decide-rally (input)
  "The facts and the effects of a change that belongs to a rally and to no launch, with no memory key: the
human's rally-stop, a referee's answer and a tick of the check loop. Facts that no launch makes carry no
launch. A stall's facts give the one :notify effect, whose title is postal's own words."
  (etypecase input
    (human-mail-received
     (etypecase (request-received-request input)
       (rally-stop (mail-decision input +human-caller+))))
    (referee-answered
     (answered-bodies (referee-answered-rally input) (referee-answered-generation input)
                      (referee-answered-reads input) :exit (referee-answered-exit input)
                      :stdout (referee-answered-stdout input)
                      :failure (referee-answered-failure input)))
    (rally-ticked
     (multiple-value-bind (bodies effects)
         (rally-tick-bodies (rally-ticked-rally input) (rally-ticked-reads input)
                            :claims (rally-ticked-claims input) :fresh (rally-ticked-fresh input))
       (values bodies (append effects (notify-effects bodies nil nil)))))))

(defun conversation-facts (state report)
  "The fact that REPORT names another conversation than the stored one, or NIL."
  (let ((conversation (report-conversation-conversation report)))
    (unless (equal conversation (stored-launch-conversation (state-stored state)))
      (list (fact :conversation-changed state :conversation conversation)))))

(defun turn-rally-bodies (state view turn-started-p)
  "The bodies and the effects, as two values, of a report-turn in the live rally VIEW of the launch of
STATE: when a turn started, rule 12 (a paused rally resumes), then activity: the launch acted, and the
referee is asked."
  (let ((launch (launch-id-text (state-launch-id state))))
    (multiple-value-bind (activity effects) (activity-bodies view launch)
      (values (append (and view turn-started-p
                           (transition-bodies view (list :turn-start :from launch)
                                              (make-rally-reads)))
                      activity)
              effects))))

(defun report-outcome (state report reads)
  "The facts, the value and the effects of an accepted REPORT, whose READS are its read set."
  (etypecase report
    (report-turn
     (let* ((turn (report-turn-turn report))
            (started-p (not (equal turn (stored-launch-turn (state-stored state))))))
       (multiple-value-bind (rally-bodies effects)
           (turn-rally-bodies state (turn-reads-rally reads) started-p)
         (values (append (conversation-facts state report)
                         (when started-p
                           (list (fact :turn-started state :turn turn)))
                         (stamped state rally-bodies))
                 (turn-result (request-id report)
                              (turn-reads-pending reads)
                              (turn-reads-oldest reads))
                 effects))))
    (report-conversation
     (values (conversation-facts state report)
             (report-result (request-id report))))
    (report-notice
     (values (stamped state (see reads (report-notice-deliveries report)))
             (report-result (request-id report))))))

(defun decide-report (state input)
  "The facts and the effects."
  (let ((stored (state-stored state))
        (report (request-received-request input)))
    (if (string/= (report-received-run input) (stored-launch-run stored))
        (values '() (refusal-effects input :old-run *old-run-message*))
        (multiple-value-bind (facts value effects)
            (report-outcome state report (report-received-reads input))
          (values facts (append (answer-effects input value) effects))))))

(defun holder-acted (view launch bodies)
  "BODIES, and after each stop attempt of LAUNCH, the holder of the rally VIEW, that it acted: §2's
condition c and §3's last act count a stop attempt as one, though §4's row of stop-check omits the fact."
  (loop for body in bodies
        collect body
        when (and (eq (first body) :stop-attempted) (equal launch (rally-view-holder view)))
          collect (party-acted-body view launch)))

(defun hook-outcome (state input)
  "The outcome of the hook request of INPUT, as the rally rules give it."
  (let* ((request (request-received-request input))
         (view (hook-received-rally input))
         (launch (launch-id-text (state-launch-id state)))
         (hook-reads (hook-received-hook-reads input)))
    (etypecase request
      (stop-check
       (destructuring-bind (tag bodies &rest more)
           (stop-check-answer view launch (stop-check-attempt request) hook-reads)
         (list* tag (holder-acted view launch bodies) more)))
      (report-interrupt
       (interrupt-answer view launch (report-interrupt-turn request) hook-reads
                         (hook-received-rally-reads input))))))

(defun decide-hook (state input)
  "The facts and the effects of a stop-check or a report-interrupt."
  (destructuring-bind (bodies value &optional effects) (rest (hook-outcome state input))
    (values (stamped state bodies)
            (append (answer-effects input (make-result (request-id (request-received-request input))
                                                        value))
                    effects))))

(defun decide-wake-result (state input)
  "The facts, the new memory and no effect: a result gets no answer."
  (let ((request (request-received-request input)))
    (multiple-value-bind (bodies memory)
        (take-result (wake-result-received-reads input)
                     (state-attachments state)
                     (request-received-connection input)
                     (request-id request)
                     (wake-result-outcome request)
                     (wake-result-reason request))
      (values (stamped state bodies) memory '()))))

(defun cap-in-force (override send-cap)
  "The cap in force and its source: OVERRIDE, else SEND-CAP, else the default."
  (cond (override (values override "override"))
        (send-cap (values send-cap "launch"))
        (t (values +default-send-cap+ "default"))))

(defun cap-value (state stored override)
  "The JSON value of the cap of STORED in STATE with OVERRIDE in force."
  (multiple-value-bind (cap source)
      (cap-in-force override (stored-launch-send-cap stored))
    (let ((object (make-hash-table :test #'equal)))
      (setf (gethash "launch" object) (launch-id-text (state-launch-id state))
            (gethash "cap" object) cap
            (gethash "source" object) source
            (gethash "sends" object) (stored-launch-sends stored)
            (gethash "turn" object) (not (null (stored-launch-turn stored))))
      object)))

(defun cap-target (input holders)
  "The launch ID that the cap request of INPUT targets, or NIL and the refusal effects.
HOLDERS are the live launches with that name; ignored for an ID text."
  (let* ((launch (cap-launch (cap-received-request input)))
         (id (launch-id-from launch)))
    (cond (id (values id nil))
          (t
           (multiple-value-bind (holder code message)
               (name-holder launch holders)
             (if holder
                 (values (launch-id-from holder) nil)
                 (values nil (refusal-effects input code message))))))))

(defun decide-cap (state input)
  "The facts and the effects of the cap request of INPUT."
  (let* ((request (cap-received-request input))
         (launch (launch-id-text (state-launch-id state)))
         (new-cap (cap-set request))
         (stored (state-stored state)))
    (cond ((null stored)
           (values '()
                   (refusal-effects input :no-such-launch
                                    (format nil "no launch was ever registered with the ID ~A"
                                            launch))))
          ((stored-launch-retired-p stored)
           (values '()
                   (refusal-effects input :recipient-retired
                                    (format nil "the launch ~A has retired" launch))))
          (t
           (let ((override (if (eq new-cap :absent)
                               (stored-launch-cap-override stored)
                               new-cap)))
             (values (unless (eq new-cap :absent)
                       (list (fact :cap-set state :cap new-cap)))
                     (answer-effects input
                                     (make-result (request-id request)
                                                  (cap-value state stored override)))))))))

(defun decide (state input)
  "What INPUT changes, as three values: the facts to store, the new memory, and the
effects to carry out in order once the facts are stored. The facts, as lists:
  (:launch-registered :launch :boot :pid-namespace :start-ticks
                      :run :project :worktree :harness :confinement :send-cap)
  (:run-started :launch :run :project :worktree :harness :confinement :send-cap
                :conversation)
  (:conversation-changed :launch :conversation)
  (:launch-retired :launch :evidence)
  (:message-sent :launch :message :kind :text :quiet :follows :delivery :recipient
                 :reply-to :wake)
  (:delivery-acknowledged :launch :delivery)
  (:claim-set :launch :role :refs :summary :conversation)
  (:delivery-stranded :launch :delivery)
  (:notice-sent :launch :message :notice-of :delivery :recipient :wake)
  (:request-recorded :launch :request :type :content :result)
  (:cap-set :launch :cap)
  (:hint-started :launch :hint :deliveries)
  (:hint-ended :launch :hint :outcome :reason)
  (:wakes-changed :launch :status :deliveries)
  (:mail-seen :launch :deliveries)
  (:turn-started :launch :turn)
  (:send-counted :launch :sends)
and the facts of a rally (SL-008), of which those without :LAUNCH are made by no launch:
  (:rally-opened :rally :state :referee :reference :worktree :project :round-limit :holder
                 :parties)
  (:rally-bound :rally :holder)
  (:turn-passed :rally :holder :passes :from)
  (:rally-noticed :rally :delivery)
  (:rally-nudged :rally :nudges)
  (:rally-state-changed :rally :state)
  (:rally-ended :rally :reason :refusal :passes)
  (:rally-paused :rally :delivery)
  (:referee-asked :rally :generation)
  (:referee-again :rally)
  (:referee-answered :rally :generation)
  (:referee-faulted :rally :generation :code)
  (:stop-attempted :rally :launch :attempt :hold :generation)
  (:stop-resolved :launch :attempt :outcome)
  (:stop-refused :rally :refusals)
  (:stop-allowed :rally)
  (:party-acted :rally :launch)
with a value after each key, except that :CLAIM-SET leaves out what the claim does not change.
:MESSAGE-SENT also takes :RALLY, and a turn notice or rally notice from postal has :LAUNCH NIL.
:CONTENT and :RESULT are JSON text, and :REFS is a list. :STATUS and :OUTCOME are string
designators, :REASON is a string or NIL, and :DELIVERIES is a list of IDs. The effects:
  (:open-socket)                   of this launch
  (:close-socket)                  of this launch, with all its connections
  (:delete-files)                  of this launch
  (:wake CONNECTION WAKE-REQUEST)  the hint that has just started
  (:answer CONNECTION ANSWER)
  (:close-connection CONNECTION)
  (:ask-referee RALLY GENERATION)  run the referee of RALLY for GENERATION
  (:notify TITLE BODY DELIVERY)    a notification, after every other effect; DELIVERY is the full ID text

DECIDE-RALLY decides what belongs to a rally and to no launch, with the same facts and effects."
  (flet ((with-same-memory (facts effects)
           (values facts (state-attachments state) effects)))
    (etypecase input
      (check
       (decide-check state input))
      (connection-closed
       (values '()
               (detach (state-attachments state) (connection-closed-connection input))
               '()))
      (cap-received
       (multiple-value-call #'with-same-memory (decide-cap state input)))
      (request-received
       (let ((stored (or (state-stored state)
                         (error "A request came for a launch that is not stored."))))
         (cond ((stored-launch-retired-p stored)
                (with-same-memory '() (refusal-effects input :retired
                                                       "this launch has retired")))
               ((typep input 'hello-received)
                (decide-hello state input))
               ((typep input 'mail-received)
                (multiple-value-call #'with-same-memory (decide-mail state input)))
               ((typep input 'hook-received)
                (multiple-value-call #'with-same-memory (decide-hook state input)))
               ((typep input 'wake-result-received)
                (decide-wake-result state input))
               (t
                (multiple-value-call #'with-same-memory
                  (decide-report state input)))))))))

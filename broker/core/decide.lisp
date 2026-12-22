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
                #:*old-run-message* #:+default-send-cap+ #:name-refusal)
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
           #:process-to-check #:names-another-process-p
           #:decide #:decide-human #:decide-cap #:cap-target #:make-cap-received))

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
                (registration conclusion evidence undelivered wake-reads))
            (:predicate nil)
            (:copier nil))
  "The launch's file, and what CONCLUDE says about the process of PROCESS-TO-CHECK.
UNDELIVERED is the mail that is pending when the launch is about to retire, for STRAND.
WAKE-READS is what the wakes of a stored live launch need, or NIL."
  (registration nil :type (or null registration) :read-only t)
  (conclusion nil :type (member :present :gone :unknown) :read-only t)
  (evidence nil :type (member :rebooted :process-ended nil) :read-only t)
  (undelivered nil :type list :read-only t)
  (wake-reads nil :type (or null wake-reads) :read-only t))

(defun make-check (registration conclusion &optional evidence undelivered wake-reads)
  "CONCLUSION and EVIDENCE are the values of CONCLUDE. UNDELIVERED only matters with :GONE;
WAKE-READS only when the launch is stored and live."
  (unless (eq (eq conclusion :gone) (and evidence t))
    (error "Evidence ~S does not belong to ~S." evidence conclusion))
  (%make-check registration conclusion evidence undelivered wake-reads))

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
            (:constructor make-hello-received (connection request registration))
            (:predicate nil)
            (:copier nil))
  (registration nil :type (or null registration) :read-only t))

(defstruct (turn-reads
            (:constructor make-turn-reads (pending oldest))
            (:predicate nil)
            (:copier nil))
  "PENDING is the number of all pending deliveries; OLDEST are the IDs of the oldest ones."
  (pending (error "PENDING is required.") :type (integer 0) :read-only t)
  (oldest (error "OLDEST is required.") :type list :read-only t))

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

(defun stamped-by (address bodies)
  "BODIES, which come from the mail rules, as facts of ADDRESS: a launch ID text or \"human\"."
  (loop for (name . values) in bodies
        collect (list* name :launch address values)))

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
                               (stamped state (retirement-bodies state check))))
                  (notifies (notify-effects facts
                                            (launch-id-name (state-launch-id state))
                                            (stored-launch-project stored))))
             (values facts
                     (attachments-after-retirement state check)
                     (append '((:close-socket) (:delete-files)) notifies))))
          ((and stored (new-run-p state registration))
           (values (list (run-started state registration)) attachments open-if-closed))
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
                 (list (run-started state registration)))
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
       (destructuring-bind (bodies value) (rest outcome)
         (let* ((facts (stamped-by (caller-address caller) bodies))
                (answer (answer-effects input (make-result (request-id request) value)))
                (notifies (and name (notify-effects facts name project))))
           (values facts (append answer notifies))))))))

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

(defun conversation-facts (state report)
  "The fact that REPORT names another conversation than the stored one, or NIL."
  (let ((conversation (report-conversation-conversation report)))
    (unless (equal conversation (stored-launch-conversation (state-stored state)))
      (list (fact :conversation-changed state :conversation conversation)))))

(defun report-outcome (state report reads)
  "The facts and the value of an accepted REPORT, whose READS are its read set."
  (etypecase report
    (report-turn
     (let ((turn (report-turn-turn report)))
       (values (append (conversation-facts state report)
                       (unless (equal turn (stored-launch-turn (state-stored state)))
                         (list (fact :turn-started state :turn turn))))
               (turn-result (request-id report)
                            (turn-reads-pending reads)
                            (turn-reads-oldest reads)))))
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
        (multiple-value-bind (facts value)
            (report-outcome state report (report-received-reads input))
          (values facts (answer-effects input value))))))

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
          ((null holders)
           (values nil (refusal-effects input :no-such-name
                                        (name-refusal :no-such-name launch holders))))
          ((rest holders)
           (values nil (refusal-effects input :ambiguous-name
                                        (name-refusal :ambiguous-name launch holders))))
          (t
           (values (launch-id-from (first holders)) nil)))))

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
with a value after each key, except that :CLAIM-SET leaves out what the claim does not change.
:CONTENT and :RESULT are JSON text, and :REFS is a list. :STATUS and :OUTCOME are string
designators, :REASON is a string or NIL, and :DELIVERIES is a list of IDs. The effects:
  (:open-socket)                   of this launch
  (:close-socket)                  of this launch, with all its connections
  (:delete-files)                  of this launch
  (:wake CONNECTION WAKE-REQUEST)  the hint that has just started
  (:answer CONNECTION ANSWER)
  (:close-connection CONNECTION)
  (:notify TITLE BODY DELIVERY)    a notification, after every other effect; DELIVERY is the full ID text"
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
               ((typep input 'wake-result-received)
                (decide-wake-result state input))
               (t
                (multiple-value-call #'with-same-memory
                  (decide-report state input)))))))))

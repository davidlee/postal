;;;; The broker: the one path for every change to a launch, and its two users: the clients'
;;;; requests and the check.
;;;;
;;;; The state lock covers the store's connection and the memory, so changes happen one after
;;;; another. Nothing under it waits for a client, opens or closes a socket, or deletes a file. Each
;;;; fact is logged under it, so that the lines keep the order of the facts.
;;;;
;;;; Once a stop has been asked for, nobody who takes the state lock starts another transaction. What
;;;; has committed by then still gets its effects, the answers included.

(defpackage #:postal-broker/broker
  (:use #:cl)
  (:import-from #:postal-broker/core/fields #:control-character-p #:short-id)
  (:import-from #:postal-broker/core/launch-id
                #:launch-id #:launch-id-text #:launch-id-name #:launch-id-from #:parse-launch-id)
  (:import-from #:postal-broker/core/process #:process-identity-pid #:conclude)
  (:import-from #:postal-broker/core/decide
                #:make-state #:make-check #:decide #:process-to-check #:names-another-process-p
                #:state-stored #:stored-launch-retired-p
                #:stored-launch-run #:stored-launch-turn #:new-run-p #:make-hook-received
                #:make-hello-received #:make-report-received #:make-mail-received
                #:make-wake-result-received #:make-connection-closed
                #:make-human-mail-received #:decide-human #:decide-rally
                #:make-cap-received #:cap-target #:make-rally-ticked #:make-referee-answered)
  (:import-from #:postal-broker/core/attachments #:connected-p)
  (:import-from #:postal-broker/core/mail
                #:make-send-reads #:make-reply-reads #:make-ack-reads #:make-status-reads
                #:make-inbox-reads #:make-list-agents-reads #:make-self-identify-reads
                #:make-open-request-reads #:make-close-request-reads #:make-stop-request-reads
                #:+inbox-limit+ #:candidate-id)
  (:import-from #:postal-broker/core/rally
                #:make-open-reads #:make-rally-reads #:rally-other-launch #:rally-live-p
                #:rally-view-id #:rally-view-asked)
  (:import-from #:postal-broker/core/views
                #:view-address-kind #:view-address #:thread-answer #:queues-answer
                #:make-queues-reads #:+queues-shown-limit+
                #:make-rally-show-reads #:rally-show-answer)
  (:import-from #:postal-broker/core/events #:fact-events #:tail-answer)
  (:import-from #:postal-broker/core/protocol
                #:read-request #:request #:request-id #:hello #:hello-run #:hello-role
                #:report-conversation
                #:report-turn #:report-notice #:wake-result
                #:send #:send-to #:send-follows #:reply #:reply-delivery #:ack #:ack-deliveries
                #:status #:status-message #:inbox #:list-agents #:list-agents-retired
                #:self-identify
                #:protocol-error #:make-protocol-error #:owner-hello-result
                #:queues #:queues-name #:queues-project #:queues-stranded
                #:thread #:thread-address #:thread-limit #:tail #:tail-history #:tail-full
                #:cap #:cap-launch #:message-line
                #:rally-open #:rally-open-with #:rally-close #:rally-close-rally #:rally-close-text
                #:rally-show #:rally-show-rally #:stop-check #:stop-check-attempt #:report-interrupt #:rally-stop
                #:rally-stop-rally)
  (:import-from #:postal-broker/condition-text #:condition-text)
  (:import-from #:postal-broker/notifier #:notify #:stop-notifier #:+join-limit+)
  (:import-from #:postal-broker/referee #:start-referee-run)
  (:import-from #:postal-broker/store
                #:with-store-transaction #:live-launches #:read-launch #:store-fact #:usable-p
                #:new-id #:read-request-record #:read-standing #:read-name-holder
                #:message-known-p #:read-original #:read-deliveries #:read-sender
                #:read-status-deliveries #:read-inbox
                #:read-turn-reads #:read-agent
                #:read-name-holders #:read-delivery-prefixes #:read-message-prefixes
                #:read-project-agents #:read-human-agents #:read-undelivered #:read-open-wakes
                #:read-wake-reads #:read-thread #:read-queue-lines #:read-pending-rows
                #:read-strandings #:read-event-context #:read-history
                #:read-rally-view #:read-referee-run #:read-live-rally-views #:read-live-rally-ids #:read-rally-prefixes #:read-launch-rally #:read-rally-reads #:read-hook-reads
                #:read-open-launch)
  (:import-from #:postal-broker/runtime-files
                #:registered-launches #:read-registration #:reject-registration
                #:bad-file-path #:bad-file-inode #:bad-file-modified #:bad-file-reason
                #:delete-launch-files)
  (:import-from #:postal-broker/processes #:observe)
  (:import-from #:postal-broker/socket-server
                #:make-socket-server #:socket-open-p #:open-launch-socket #:close-launch-socket
                #:listener-owners #:owner-text #:socket-server-answer-limit
                #:next-line #:answer #:post #:end-connection #:cut-off #:connection-role)
  (:export #:make-broker #:log-line #:fact-line #:change-launch #:check-launches #:check-rallies
           #:request-stop #:stopping-p #:stop-broker #:broker-notifier
           #:broker-referees #:broker-referee-limit))

(in-package #:postal-broker/broker)

(defun make-table ()
  (make-hash-table :test #'equal))

(defstruct (subscriber (:predicate nil) (:copier nil))
  "A tail connection and whether it receives whole message bodies."
  (connection (error "CONNECTION is required.") :read-only t)
  (full nil :type boolean :read-only t))

(defstruct (broker (:constructor %make-broker
                       (store directory log referees referee-limit start-thread fresh))
                   (:predicate nil) (:copier nil))
  "MEMORY maps the text of a launch ID to the launch's attachments, if it has any. PROBLEMS holds
the keys of what the last check found wrong; only the check uses it. UNDETACHED lists the launch ID
and the connection of each detach that failed. SUBSCRIBERS lists the tail connections, guarded by
the state lock. UNFINISHED counts the changes that have committed and still have effects to carry
out. REFEREES is the registry, a list of (name . path), and REFEREE-LIMIT the seconds that a
referee may run, and START-THREAD makes the thread of each run (START-REFEREE-RUN). CLAIMS maps a
rally ID to the generation whose run has been started or is about to be, RUNS lists the threads of
the runs that may still be running, and FRESH holds the IDs of the rallies that were live when the
broker was made and that no tick has changed since (design section 4, The tick); all three are
guarded by the state lock."
  (store nil :read-only t)
  (directory nil :type string :read-only t)
  (log nil :type function :read-only t)
  (notifier nil)
  (referees '() :type list :read-only t)
  (referee-limit 10 :read-only t)
  (start-thread nil :type function :read-only t)
  (server nil)
  (lock (sb-thread:make-mutex :name "postal state") :read-only t)
  (log-lock (sb-thread:make-mutex :name "postal log") :read-only t)
  (memory (make-table) :type hash-table :read-only t)
  (claims (make-table) :type hash-table :read-only t)
  (fresh (make-table) :type hash-table :read-only t)
  (runs '() :type list)
  (problems (make-table) :type hash-table)
  (subscribers '() :type list)
  (undetached '() :type list)
  (stopping nil :type boolean)
  (unfinished 0 :type sb-ext:word))

(defmacro with-state-lock ((broker) &body body)
  `(sb-thread:with-mutex ((broker-lock ,broker)) ,@body))

;;; The log

(defun log-line (broker text)
  "Log TEXT as one line. A log that fails changes nothing: there is nobody left to tell."
  (sb-thread:with-mutex ((broker-log-lock broker))
    (ignore-errors
     (funcall (broker-log broker) (substitute-if #\Space #'control-character-p text)))))

(defun log-value (value)
  (typecase value
    (null "null")
    (string (format nil "~S" value))
    (cons (format nil "(~{~A~^ ~})" (mapcar #'log-value value)))
    (t (format nil "~(~A~)" value))))

(defun fact-value (key value)
  "VALUE as the log shows it. The log keeps no mail: what may hold some shows only its size."
  (if (and (member key '(:text :content :result)) (stringp value))
      (format nil "<~D bytes>"
              (length (sb-ext:string-to-octets value :external-format :utf-8)))
      (log-value value)))

(defun fact-line (fact)
  "The fact's name, its launch, and key=value for each other value that it carries."
  (destructuring-bind (name &key launch &allow-other-keys) fact
    (format nil "~(~A~) ~A~{ ~(~A~)=~A~}" name launch
            (loop for (key value) on (rest fact) by #'cddr
                  unless (eq key :launch)
                    collect key and collect (fact-value key value)))))

(defun without-keys (keys plist)
  "PLIST without the entries for KEYS."
  (loop for (key value) on plist by #'cddr
        unless (member key keys)
          collect key and collect value))

(defun make-named-thread (function name)
  "A new thread named NAME that calls FUNCTION: the thread starter of a broker unless it is given
another."
  (sb-thread:make-thread function :name name))

(defun live-rally-set (store)
  "A set of the IDs of the rallies in STORE that have not ended."
  (let ((set (make-table)))
    (dolist (rally (with-store-transaction (store) (read-live-rally-ids)) set)
      (setf (gethash rally set) t))))

(defun make-broker (store directory log &rest limits &key referees (referee-limit 10)
                                                          (start-thread #'make-named-thread)
                    &allow-other-keys)
  "A broker on STORE and the runtime directory DIRECTORY, without any open socket. LOG is called
with one line of text, from any thread, but never twice at once. A change that logs a fact calls
it with the state lock held, so it should not wait. REFEREES is the registry, a list of
(name . path), and REFEREE-LIMIT the seconds that a referee may run. START-THREAD, the thread
starter, is called with a function and a name, and returns a thread that calls it, or signals when
there can be none. The rallies live in STORE now are fresh: the first tick of each asks it. The
other keys, LIMITS, are those of MAKE-SOCKET-SERVER."
  (let ((broker (%make-broker store directory log referees referee-limit start-thread
                              (live-rally-set store)))
        (limits (without-keys '(:referees :referee-limit :start-thread) limits)))
    (setf (broker-server broker)
          (apply #'make-socket-server directory
                 (lambda (owner connection)
                   (serve-requests broker owner connection))
                 (lambda (owner text)
                   (log-line broker (format nil "~A: ~A" (owner-text owner) text)))
                 limits))
    broker))

;;; The path

(defmacro with-turn ((broker) &body body)
  "Evaluate BODY, which may use the store, with the state lock held. Once a stop has been asked for,
return NIL instead."
  `(with-state-lock (,broker)
     (unless (stopping-p ,broker)
       ,@body)))

(defun attachments (broker launch-id)
  (values (gethash (launch-id-text launch-id) (broker-memory broker))))

(defun (setf attachments) (attachments broker launch-id)
  (if attachments
      (setf (gethash (launch-id-text launch-id) (broker-memory broker)) attachments)
      (remhash (launch-id-text launch-id) (broker-memory broker))))

(defun take-claims (broker effects)
  "EFFECTS, less each (:ask-referee rally generation) whose generation is claimed already; claim
the others. The caller holds the state lock (design section 4, Run claims)."
  (let ((claims (broker-claims broker)))
    (remove-if-not (lambda (effect)
                     (or (not (eq (first effect) :ask-referee))
                         (destructuring-bind (rally generation) (rest effect)
                           (unless (eql generation (gethash rally claims))
                             (setf (gethash rally claims) generation)))))
                   effects)))

(defun drop-claim (broker rally generation)
  "Drop the claim of RALLY if it is still that of GENERATION."
  (with-state-lock (broker)
    (when (eql generation (gethash rally (broker-claims broker)))
      (remhash rally (broker-claims broker)))))

(defun claimed-p (broker view)
  "Whether the outstanding generation of the rally VIEW is claimed. The caller holds the state lock."
  (eql (rally-view-asked view) (gethash (rally-view-id view) (broker-claims broker))))

(defun event-context-or-failure (facts)
  "The event context of FACTS, read inside a savepoint. On error the savepoint is rolled back
and the transaction stays usable: return NIL and the condition."
  (handler-case
      (values (pomo:with-savepoint event-context
                (read-event-context facts))
              nil)
    (error (condition)
      (values nil condition))))

(defun following-p (broker connection)
  "Whether CONNECTION already follows BROKER's event stream."
  (and (find connection (broker-subscribers broker)
             :key #'subscriber-connection)
       t))

(defun remove-subscriber (broker connection)
  "Remove CONNECTION from BROKER's subscribers. The caller holds the state lock."
  (setf (broker-subscribers broker)
        (remove connection (broker-subscribers broker)
                :key #'subscriber-connection)))

(defun cut-off-all-subscribers (broker)
  "Cut off and remove every subscriber. The caller holds the state lock. Return how many there
were."
  (let ((subscribers (shiftf (broker-subscribers broker) '())))
    (dolist (subscriber subscribers)
      (ignore-errors
        (cut-off (broker-server broker) :human (subscriber-connection subscriber))))
    (length subscribers)))

(defun log-tail-drop (broker problem condition dropped)
  "Log one line about dropped subscribers, with CONDITION when given."
  (log-line broker
            (format nil "tail: ~A~@[: ~A~]; dropped ~D subscriber~:P"
                    problem (and condition (condition-text condition)) dropped)))

(defun encoded-events (facts context subscribers)
  "The lines of FACT-EVENTS for FACTS, once for each FULL value among SUBSCRIBERS."
  (loop for full in (remove-duplicates (mapcar #'subscriber-full subscribers) :test #'eq)
        collect (cons full
                      (mapcar #'message-line
                              (fact-events facts context :full full)))))

(defun publish-events (broker facts context)
  "Post the events of FACTS to each current subscriber, in commit order."
  (let* ((subscribers (broker-subscribers broker))
         (encoded (encoded-events facts context subscribers)))
    (dolist (subscriber subscribers)
      (let ((lines (cdr (assoc (subscriber-full subscriber) encoded :test #'eq))))
        (loop for line in lines
              for result = (post (broker-server broker) :human
                                 (subscriber-connection subscriber) line :bounded t)
              do (cond ((eq result :overflowed)
                        (remove-subscriber broker (subscriber-connection subscriber))
                        (log-tail-drop broker "subscriber overflowed" nil 1)
                        (return))
                       (result
                        (remove-subscriber broker (subscriber-connection subscriber))
                        (return))))))))

(defun publish (broker facts context failure)
  "Publish the committed FACTS to BROKER's subscribers under the state lock. A context or
publication failure logs once and drops every subscriber; publication changes nothing else."
  (when (broker-subscribers broker)
    (handler-case
        (progn
          (when failure
            (error failure))
          (publish-events broker facts context))
      (serious-condition (condition)
        (let ((dropped 0))
          (ignore-errors
            (setf dropped (cut-off-all-subscribers broker)))
          (ignore-errors
            (log-tail-drop broker "publication failed" condition dropped)))))))

(defun commit-change (broker memory-key decide-in-transaction)
  "The one way to change anything. DECIDE-IN-TRANSACTION is called with no arguments, under the
state lock and inside the transaction, and returns the values of DECIDE: facts, memory and
effects. What it reads there can not be older than what another thread has applied. An error
before the commit leaves this function, and then nothing has changed, unless the store is lost
(see STORE-USABLE-P). After the commit every effect is carried out, whatever the others do.
MEMORY-KEY is a launch ID, or NIL when there is no memory to set; the effects are carried out
for it as their owner. Each :ask-referee claims its generation under the lock, and one whose
generation is claimed already is not carried out. Return a list of (name . reason)
for the effects that failed, and true. When the broker is stopping, do nothing and return two
times NIL."
  (let* ((effects '())
         (changed-p (with-turn (broker)
                      (multiple-value-bind (facts memory new-effects context failure)
                          (with-store-transaction ((broker-store broker))
                            (multiple-value-bind (facts memory effects)
                                (funcall decide-in-transaction)
                              (mapc #'store-fact facts)
                              (if (broker-subscribers broker)
                                  (multiple-value-bind (context failure)
                                      (event-context-or-failure facts)
                                    (values facts memory effects context failure))
                                  (values facts memory effects nil nil))))
                        (when memory-key
                          (setf (attachments broker memory-key) memory))
                        (dolist (fact facts)
                          (log-line broker (fact-line fact)))
                        (setf effects (take-claims broker new-effects))
                        (sb-ext:atomic-incf (broker-unfinished broker))
                        (publish broker facts context failure)
                        t))))
    (unwind-protect
         (values (loop for effect in effects
                       for reason = (carry-out broker memory-key effect)
                       when reason
                         collect (cons (first effect) reason))
                 changed-p)
      (when changed-p
        (sb-ext:atomic-decf (broker-unfinished broker))))))

(defun read-under-lock (broker read)
  "Run READ with no arguments under the state lock, in one read-only store transaction.
A view changes nothing (§8): there is no DECIDE, no fact, no effect and no COMMIT-CHANGE.
Return READ's value, or NIL when the broker is stopping."
  (with-turn (broker)
    (with-store-transaction ((broker-store broker))
      (pomo:execute "set transaction read only")
      (funcall read))))

(defun carry-out (broker owner effect)
  "NIL, or the reason that EFFECT failed."
  (handler-case
      (ecase (first effect)
        (:open-socket (open-launch-socket (broker-server broker) owner))
        (:close-socket (close-launch-socket (broker-server broker) owner))
        (:delete-files (delete-launch-files (broker-directory broker) owner))
        (:wake (post (broker-server broker) owner (second effect) (third effect)))
        (:answer (answer (second effect) (third effect)) nil)
        (:close-connection (end-connection (second effect)) nil)
        (:ask-referee (start-run broker (second effect) (third effect)))
        ;; Nothing without a notifier, so mail never fails for want of one (§6).
        (:notify
         (let ((notifier (broker-notifier broker)))
           (when notifier
             (notify notifier (second effect) (third effect) (fourth effect))))
         nil))
    (error (condition) (condition-text condition))))

(defun store-usable-p (broker)
  "Whether the store still works, once a change has failed. If not, the change may have been
committed all the same: the connection can end before the reply to a COMMIT arrives."
  (with-state-lock (broker)
    (usable-p (broker-store broker))))

(defun launch-state (broker launch-id)
  "The state of LAUNCH-ID in BROKER, now."
  (make-state :launch-id launch-id
              :stored (read-launch launch-id)
              :attachments (attachments broker launch-id)
              :socket-open-p (socket-open-p (broker-server broker) launch-id)))

(defun change-launch (broker launch-id make-input)
  "A change of LAUNCH-ID, with the same result as COMMIT-CHANGE."
  (commit-change broker launch-id
                 (lambda ()
                   (let ((state (launch-state broker launch-id)))
                     (decide state (funcall make-input state))))))

;;; Problems. NOTE is a function of a key and a text: the key tells the check whether the problem
;;; is the same as before.

(defun log-note (broker)
  "The NOTE of a connection, which logs every problem."
  (lambda (key text)
    (declare (ignore key))
    (log-line broker text)))

(defun note-launch (note kind launch reason)
  "LAUNCH is the text of its ID."
  (funcall note (list kind launch) (format nil "~A: ~(~A~) failed: ~A" launch kind reason)))

;;; The requests. RUN is the run that the connection's own hello named, or NIL before one has gone
;;; along the path. A hello that the path refuses, because the launch has retired, ends the
;;; connection.

(defun send-reads-to (launch record to follows &key rally rally-reads)
  "The reads of a message from LAUNCH to TO, a launch ID or :human, that follows FOLLOWS, when RECORD
is the stored request. RALLY is the live rally of LAUNCH, and RALLY-READS those of a pass."
  (let ((launch-p (not (eq to :human))))
    (make-send-reads :record record
                     :recipient (if launch-p (read-standing to) (read-standing "human"))
                     :name-holder (and launch-p (read-name-holder (launch-id-name to)))
                     :follows-known-p (and follows (message-known-p launch follows))
                     :message (new-id)
                     :delivery (new-id)
                     :rally rally
                     :rally-reads (or rally-reads (make-rally-reads)))))

(defun send-reads (launch request)
  (let ((rally (read-launch-rally launch)))
    (send-reads-to launch (read-request-record launch (request-id request))
                   (send-to request) (send-follows request)
                   :rally rally :rally-reads (read-rally-reads rally))))

(defun open-reads (broker launch request)
  "What a rally-open of LAUNCH reads: both launches, the registered referees and the new rally's ID."
  (make-open-reads :caller (read-open-launch launch)
                   :other (read-open-launch (launch-id-text (rally-open-with request)))
                   :referees (mapcar #'car (broker-referees broker))
                   :rally (new-id)))

(defun close-reads (launch request record)
  "What a rally-close of LAUNCH reads: the named rally, live or not, what its end reads, and, when
the close has a text for the other party, the reads of that message."
  (let* ((view (read-rally-view (rally-close-rally request)))
         (other (and (rally-close-text request) (rally-other-launch view launch))))
    (make-close-request-reads
     :record record :rally view :rally-reads (read-rally-reads view)
     :send-reads (and other (send-reads-to launch nil (launch-id-from other) nil)))))

(defun launch-rally-with-reads (launch)
  "The live rally of LAUNCH, an ID text, or NIL, and what its end reads, as two values."
  (let ((rally (read-launch-rally launch)))
    (values rally (read-rally-reads rally))))

(defun inbox-reads (address)
  (make-inbox-reads (read-inbox address (1+ +inbox-limit+)) ; one more than is shown
                    (read-open-wakes address)))

(defun attached-p-in (broker)
  "A function of a launch's text: whether it has an attached connection."
  (lambda (text)
    (connected-p (gethash text (broker-memory broker)))))

(defun mail-reads (broker launch-id run request)
  "What the rules for REQUEST have to know, the IDs of new rows included."
  (let ((launch (launch-id-text launch-id))
        (attached-p (attached-p-in broker)))
    (flet ((record ()
             (read-request-record launch (request-id request))))
      (etypecase request
        (send (send-reads launch request))
        (rally-open (make-open-request-reads :record (record)
                                             :open (open-reads broker launch request)))
        (rally-close (close-reads launch request (record)))
        (reply (let ((rally (read-launch-rally launch)))
                 (make-reply-reads :record (record)
                                   :original (read-original (reply-delivery request))
                                   :open-wakes (read-open-wakes launch)
                                   :message (new-id)
                                   :delivery (new-id)
                                   :rally rally
                                   :rally-reads (read-rally-reads rally))))
        (ack (make-ack-reads :record (record)
                             :deliveries (read-deliveries (ack-deliveries request))
                             :open-wakes (read-open-wakes launch)
                             :rally (read-launch-rally launch)))
        (status (let ((message (status-message request)))
                  (make-status-reads :sender (read-sender message)
                                     :deliveries (read-status-deliveries message))))
        (inbox (inbox-reads launch))
        (list-agents (make-list-agents-reads (read-project-agents launch attached-p)))
        (self-identify (make-self-identify-reads :record (record)
                                                 :run run
                                                 :agent (read-agent launch attached-p)))))))

;;; The human's reads, in the address "human". A prefix or a name is read here and resolved by the
;;; rules.

(defun human-send-reads (request)
  (let* ((to (send-to request))
         (follows (send-follows request))
         (follows-candidates (and follows
                                  (read-message-prefixes "human" follows :sent-or-received)))
         (record (read-request-record "human" (request-id request))))
    (flet ((reads (&rest fields)
             (apply #'make-send-reads :record record
                    :follows-candidates follows-candidates
                    :follows-known-p (and follows (null (rest follows-candidates)) t)
                    :message (new-id) :delivery (new-id)
                    fields)))
      (if (typep to 'launch-id)
          (reads :recipient (read-standing to)
                 :name-holder (read-name-holder (launch-id-name to)))
          (let ((holders (and (stringp to) (read-name-holders to))))
            (reads :recipient (and holders (null (rest holders))
                                   (read-standing (launch-id-from (first holders))))
                   :name-holder nil
                   :holders holders))))))

(defun only-candidate-id (candidates)
  "The ID of the one candidate, or NIL when there are none or several."
  (and candidates (null (rest candidates)) (candidate-id (first candidates))))

(defun human-mail-reads (broker request)
  "What the rules for the human's REQUEST have to know, the IDs of new rows included."
  (flet ((record ()
           (read-request-record "human" (request-id request))))
    (etypecase request
      (send (human-send-reads request))
      (reply (let* ((candidates (first (read-delivery-prefixes
                                        "human" (list (reply-delivery request)))))
                    (id (only-candidate-id candidates)))
               (make-reply-reads :record (record)
                                 :candidates candidates
                                 :original (and id (read-original id))
                                 :open-wakes (read-open-wakes "human")
                                 :message (new-id)
                                 :delivery (new-id))))
      (ack (let* ((candidates (read-delivery-prefixes "human" (ack-deliveries request)))
                  (ids (remove nil (mapcar #'only-candidate-id candidates))))
             (make-ack-reads :record (record)
                             :candidates candidates
                             :deliveries (read-deliveries ids)
                             :open-wakes (read-open-wakes "human"))))
      (status (let* ((candidates (read-message-prefixes "human" (status-message request) :sent))
                     (id (only-candidate-id candidates)))
                (make-status-reads :candidates candidates
                                   :sender (and id (read-sender id))
                                   :deliveries (and id (read-status-deliveries id)))))
      (rally-stop (let* ((candidates (read-rally-prefixes (rally-stop-rally request)))
                         (id (only-candidate-id candidates))
                         (view (and id (read-rally-view id))))
                    (make-stop-request-reads :record (record) :candidates candidates :rally view
                                             :rally-reads (read-rally-reads view))))
      (inbox (inbox-reads "human"))
      (list-agents (make-list-agents-reads
                    (read-human-agents (list-agents-retired request) (attached-p-in broker)))))))

(defun ending-rally (launch-id state registration)
  "The live rally of the launch, and what its end reads, as two values, when the launch of STATE
starts the run that REGISTRATION names: the rally that the new run ends. Else NIL."
  (when (and (state-stored state) (new-run-p state registration))
    (launch-rally-with-reads (launch-id-text launch-id))))

(defun request-input (broker launch-id connection run request)
  "A function for CHANGE-LAUNCH. Each hello reads the launch's file, and no other request does."
  (lambda (state)
    (etypecase request
      (hello
       (let ((registration (values (read-registration (broker-directory broker) launch-id))))
         (multiple-value-bind (rally rally-reads) (ending-rally launch-id state registration)
           (if rally
               (make-hello-received connection request registration rally rally-reads)
               (make-hello-received connection request registration)))))
      (report-turn
       (make-report-received connection run request
                             (read-turn-reads (launch-id-text launch-id))))
      (report-notice
       (make-report-received connection run request
                             (read-open-wakes (launch-id-text launch-id))))
      (report-conversation
       (make-report-received connection run request))
      (wake-result
       (make-wake-result-received connection request
                                  (read-wake-reads (launch-id-text launch-id))))
      ((or stop-check report-interrupt)
       (let* ((launch (launch-id-text launch-id))
              (stored (state-stored state))
              (rally (read-launch-rally launch)))
         (make-hook-received connection request rally
                             (read-hook-reads launch
                                              (and (typep request 'stop-check)
                                                   (stop-check-attempt request))
                                              (equal run (stored-launch-run stored))
                                              (stored-launch-turn stored))
                             (read-rally-reads rally))))
      (request
       (make-mail-received connection request (mail-reads broker launch-id run request))))))

(defun log-failed-request (broker owner condition)
  (log-line broker (format nil "~A: a request failed: ~A"
                           (owner-text owner) (condition-text condition))))

(defun internal-error (&optional request)
  "The error that answers REQUEST, or a line that gave none. Only the log has the details."
  (make-protocol-error :internal "the broker failed to do this"
                       (and request (request-id request))))

(defun failed-request (broker owner connection request condition)
  "Log CONDITION, which ended REQUEST. Return the internal error to send if the store still works,
else end the connection and return NIL."
  (log-failed-request broker owner condition)
  (cond ((store-usable-p broker) (internal-error request))
        (t (end-connection connection) nil)))

(defun view-target (request text)
  "The address that TEXT of the view REQUEST names, or NIL and the error that refuses it."
  (let ((kind (view-address-kind text)))
    (view-address request text
                  (and (eq kind :launch-id) (read-standing (launch-id-from text)))
                  (and (eq kind :name) (read-name-holders text)))))

(defun thread-reads (request)
  "The rows of the thread REQUEST, or the error that refuses it."
  (multiple-value-bind (address refusal) (view-target request (thread-address request))
    (or refusal (read-thread address (1+ (thread-limit request))))))

(defun queues-view-reads (request)
  "The QUEUES-READS of REQUEST, or the error that refuses its name."
  (let ((name (queues-name request))
        (project (queues-project request)))
    (multiple-value-bind (address refusal) (if name (view-target request name) (values nil nil))
      (or refusal
          (multiple-value-bind (strandings count)
              (read-strandings project (if (queues-stranded request) (1+ +queues-shown-limit+) 0))
            (make-queues-reads
             :lines (if name '() (read-queue-lines project))
             :deliveries (and name (read-pending-rows address project (1+ +queues-shown-limit+)))
             :strandings strandings
             :stranded count))))))

(defun rally-show-view-reads (owner request)
  "The RALLY-SHOW-READS of the rally-show REQUEST of OWNER, the human or a launch: the rally that its
prefix names, the human's live rallies, or the live rally of the launch."
  (let ((prefix (rally-show-rally request))
        (launch (and (typep owner 'launch-id) (launch-id-text owner))))
    (cond (prefix
           (let* ((candidates (read-rally-prefixes prefix))
                  (id (only-candidate-id candidates)))
             (make-rally-show-reads :candidates candidates
                                    :views (remove nil (list (and id (read-rally-view id)))))))
          (launch
           (make-rally-show-reads :views (let ((view (read-launch-rally launch)))
                                           (and view (list view)))))
          (t
           (make-rally-show-reads :views (read-live-rally-views))))))

(defun view-answer (owner request reads)
  "The answer to the view REQUEST of OWNER from its READS, which may be the refusal."
  (cond ((typep reads 'protocol-error) reads)
        ((typep request 'thread) (thread-answer request reads))
        ((typep request 'rally-show) (rally-show-answer request (owner-text owner) reads))
        (t (queues-answer request reads))))

(defun answer-view (broker owner connection request)
  "Answer the view REQUEST. The reads hold the lock; shaping the answer does not. Return NIL, or
the error that is still to be sent."
  (handler-case
      (let ((reads (read-under-lock broker
                                    (lambda ()
                                      (list (etypecase request
                                              (thread (thread-reads request))
                                              (queues (queues-view-reads request))
                                              (rally-show (rally-show-view-reads owner request))))))))
        (if reads
            (answer connection (view-answer owner request (first reads)))
            (end-connection connection))
        nil)
    (error (condition)
      (failed-request broker owner connection request condition))))

(defun answer-tail (broker owner connection request)
  "Answer the tail REQUEST. Read the history and subscribe in one hold of the state lock, then
shape the answer outside it. Return NIL, or the error that is still to be sent."
  (handler-case
      (let ((reads (read-under-lock
                    broker
                    (lambda ()
                      (if (following-p broker connection)
                          (make-protocol-error
                           :bad-message "this connection already follows"
                           (request-id request))
                          (let ((history (read-history (tail-history request))))
                            (push (make-subscriber
                                   :connection connection
                                   :full (tail-full request))
                                  (broker-subscribers broker))
                            (list history)))))))
        (cond ((null reads) (end-connection connection))
              ((typep reads 'protocol-error) (answer connection reads))
              (t (answer connection (tail-answer request (first reads)))))
        nil)
    (error (condition)
      (with-state-lock (broker)
        (remove-subscriber broker connection))
      (failed-request broker owner connection request condition))))

(defun change-memoryless (broker decide make-input)
  "A change that has no memory to set (the human's, a rally's): the result of COMMIT-CHANGE.
MAKE-INPUT is called in the transaction, with no arguments, and DECIDE is called with what it makes.
When MAKE-INPUT gives NIL there is nothing to change."
  (commit-change broker nil
                 (lambda ()
                   (let ((input (funcall make-input)))
                     (if input
                         (multiple-value-bind (facts effects) (funcall decide input)
                           (values facts nil effects))
                         (values '() nil '()))))))

(defun change-as-admin (broker connection request)
  "A change for the admin, who has no memory: the result of COMMIT-CHANGE."
  (commit-change broker nil
                 (lambda ()
                   (let* ((input (make-cap-received connection request))
                          (launch-text (cap-launch request))
                          (holders (unless (launch-id-from launch-text)
                                     (read-name-holders launch-text))))
                     (multiple-value-bind (launch effects) (cap-target input holders)
                       (if launch
                           (decide (launch-state broker launch) input)
                           (values '() nil effects)))))))

(defun change-request (broker owner connection run request)
  "REQUEST of the socket of OWNER, along the path that fits it."
  (etypecase owner
    (launch-id
     (change-launch broker owner (request-input broker owner connection run request)))
    ((eql :human)
     (change-memoryless broker
                      ;; A rally-stop belongs to a rally, not to the human's mail.
                      (if (typep request 'rally-stop) #'decide-rally #'decide-human)
                      (lambda ()
                        (make-human-mail-received connection request
                                                  (human-mail-reads broker request)))))
    ((eql :admin)
     (change-as-admin broker connection request))))

(defun change-by-request (broker owner connection run request)
  "Take REQUEST along the path, which also answers it. Return NIL, or the error that is still to be
sent because the request failed and changed nothing. When only an effect fails, the change stays,
and the client sees the connection end. So it does when the store is lost, because nobody knows then
whether the request was carried out: the client has to send it again. And so it does when the broker
is stopping and has not started on the request."
  (handler-case (change-request broker owner connection run request)
    (error (condition)
      (failed-request broker owner connection request condition))
    (:no-error (failures changed-p)
      (loop for (effect . reason) in failures
            do (note-launch (log-note broker) effect (owner-text owner) reason))
      (when (or failures (not changed-p))
        (end-connection connection))
      nil)))

(defun owner-hello-p (owner request)
  "Whether REQUEST is the hello of the human or admin, which has no change to make."
  (and (typep request 'hello) (not (typep owner 'launch-id))))

(defun serve-line (broker owner connection run line)
  "Answer LINE, and return RUN as it is for the next one."
  (let* ((request (handler-case
                      (read-request line owner (connection-role connection))
                    (error (condition)
                      (log-failed-request broker owner condition)
                      (internal-error))))
         (refusal (cond ((typep request 'protocol-error) request)
                        ((owner-hello-p owner request)
                         (answer connection (owner-hello-result (request-id request) owner))
                         nil)
                        ((typep request '(or queues thread rally-show))
                         (answer-view broker owner connection request))
                        ((typep request 'tail)
                         (answer-tail broker owner connection request))
                        (t (change-by-request broker owner connection run request)))))
    (cond (refusal (answer connection refusal) run)
          ((typep request 'hello)
           (setf (connection-role connection) (hello-role request))
           (hello-run request))
          (t run))))

(defun detach-connection (broker launch-id connection note)
  "Any connection can be detached, attached or not, and more than once. When it fails, for whatever
reason, the next check does it again, so that no attachment outlives its connection for long."
  (let ((detached nil))
    (unwind-protect
         (handler-case (progn (change-launch broker launch-id
                                             (constantly (make-connection-closed connection)))
                              (setf detached t))
           (error (condition)
             (note-launch note :detach (launch-id-text launch-id) (condition-text condition))))
      (unless detached
        (with-state-lock (broker)
          (push (list launch-id connection) (broker-undetached broker)))))))

(defun detach-again (broker note)
  (loop for (launch-id connection) in (with-state-lock (broker)
                                        (shiftf (broker-undetached broker) '()))
        do (detach-connection broker launch-id connection note)))

(defun serve-requests (broker owner connection)
  "What a connection's thread does. However it ends, the connection of a launch is detached and
the human's connection leaves the subscribers."
  (unwind-protect
       (loop with run = nil
             for line = (next-line connection)
             while line
             do (setf run (serve-line broker owner connection run line)))
    (cond ((typep owner 'launch-id)
           (detach-connection broker owner connection (log-note broker)))
          ((eq owner :human)
           ;; Only this connection's own thread (in ANSWER-TAIL) adds its subscription, so an
           ;; unlocked read here in the same thread cannot miss its own; other threads only
           ;; remove it. Take the lock only when there is something to remove.
           (when (find connection (broker-subscribers broker)
                       :key #'subscriber-connection)
             (with-state-lock (broker)
               (remove-subscriber broker connection)))))))

;;; The check

(defun note-bad-file (note bad-file)
  (funcall note
           (list :file (bad-file-path bad-file)
                 (bad-file-inode bad-file) (bad-file-modified bad-file))
           (format nil "bad file ~A: ~A" (bad-file-path bad-file) (bad-file-reason bad-file))))

(defun conclusion (state registration)
  "The values of CONCLUDE, now, about the process of PROCESS-TO-CHECK and no other. The pid that is
observed is that process's own."
  (let ((process (process-to-check state registration)))
    (if process
        (conclude process (observe (process-identity-pid process)))
        :unknown)))

(defun stored-live-p (state)
  "True when the launch of STATE is stored and has not retired."
  (let ((stored (state-stored state)))
    (and stored (not (stored-launch-retired-p stored)))))

(defun undelivered (launch-id state conclusion)
  "The mail that the launch leaves when this check retires it. Any other check reads none."
  (and (eq conclusion :gone)
       (stored-live-p state)
       (read-undelivered (launch-id-text launch-id))))

(defun wake-reads (launch-id state)
  "What the wakes of a launch need that is stored and live, or NIL."
  (and (stored-live-p state)
       (read-wake-reads (launch-id-text launch-id))))

(defun read-check (directory launch-id state note)
  "The input of a check: what the launch's file and its process say now, the mail that its
retirement leaves, the wakes of a stored live launch, and the rally that its retirement or a new run
ends."
  (multiple-value-bind (registration bad-file) (read-registration directory launch-id)
    (let ((bad-file (if (names-another-process-p state registration)
                        (reject-registration directory launch-id
                                             "it names another process than the stored one")
                        bad-file)))
      (when bad-file
        (note-bad-file note bad-file)))
    (multiple-value-bind (conclusion evidence) (conclusion state registration)
      (multiple-value-bind (rally rally-reads)
          (and (stored-live-p state)
               (or (eq conclusion :gone) (new-run-p state registration))
               (launch-rally-with-reads (launch-id-text launch-id)))
        (make-check registration conclusion evidence (undelivered launch-id state conclusion)
                    (wake-reads launch-id state) rally (or rally-reads (make-rally-reads)))))))

(defun check-launch (broker launch-id note)
  "A failure of this launch alone is noted. Without the store no launch can be checked, so then the
error goes on."
  (let ((launch (launch-id-text launch-id)))
    (handler-case
        (loop for (effect . reason)
                in (change-launch broker launch-id
                                  (lambda (state)
                                    (read-check (broker-directory broker) launch-id state note)))
              do (note-launch note effect launch reason))
      (error (condition)
        (unless (store-usable-p broker)
          (error condition))
        (note-launch note :check launch (condition-text condition))))))

(defun live-launch-ids (broker note)
  (loop for text in (with-turn (broker)
                      (with-store-transaction ((broker-store broker))
                        (live-launches)))
        for (launch-id reason) = (multiple-value-list
                                  (parse-launch-id text (broker-directory broker)))
        if launch-id
          collect launch-id
        else
          do (note-launch note :check text reason)))

(defun registered-launch-ids (broker note)
  "None when the directory cannot be read. That says nothing about any launch."
  (handler-case (registered-launches (broker-directory broker))
    (error (condition)
      (funcall note '(:registrations)
               (format nil "the registrations cannot be listed: ~A" (condition-text condition)))
      '())
    (:no-error (launch-ids bad-files)
      (dolist (bad-file bad-files)
        (note-bad-file note bad-file))
      launch-ids)))

(defun rally-tick-input (broker rally)
  "The input of one tick of the live rally with the ID RALLY, read in the transaction, or NIL when it
has ended since the check listed it. Its claims hold RALLY when its outstanding generation is
claimed, and its fresh set when RALLY is fresh."
  (let ((view (read-rally-view rally)))
    (when (rally-live-p view)
      (make-rally-ticked view (read-rally-reads view)
                         :claims (and (claimed-p broker view) (list rally))
                         :fresh (and (gethash rally (broker-fresh broker)) (list rally))))))

(defun leave-fresh (broker rally)
  "RALLY is no longer fresh: a tick of it has committed."
  (with-state-lock (broker)
    (remhash rally (broker-fresh broker))))

(defun check-rally (broker rally note)
  "One tick of the live rally with the ID RALLY, one change. Once it has committed, the rally is no
longer fresh, whether the tick asked it, restarted its run or did neither. A failure of this rally
alone is noted, and leaves it fresh. Without the store no rally can be ticked, so then the error
goes on."
  (handler-case
      (multiple-value-bind (failures changed-p)
          (change-memoryless broker #'decide-rally (lambda () (rally-tick-input broker rally)))
        (when changed-p
          (leave-fresh broker rally))
        (loop for (effect . reason) in failures
              do (note-launch note effect rally reason)))
    (error (condition)
      (unless (store-usable-p broker)
        (error condition))
      (note-launch note :check rally (condition-text condition)))))

(defun check-rallies (broker note)
  "Tick each live rally, one change for each. A tick that changes nothing writes nothing."
  (dolist (rally (with-turn (broker)
                   (with-store-transaction ((broker-store broker))
                     (read-live-rally-ids))))
    (check-rally broker rally note)))

(defun check-launches (broker)
  "Check each launch that is live or has a registration file. Only one thread may do this, again
and again: it alone opens and closes the launches' sockets. Each detach
that failed is done again too. A problem is logged when the last check did not find it, so one that
lasts is logged once, and again after it was repaired. After the launches it ticks the live rallies
(CHECK-RALLIES). An error leaves this function when the
store can no longer be used. A check that a stop overtakes leaves the rest undone."
  (let ((problems (make-table)))
    (flet ((note (key text)
             (unless (or (gethash key problems) (gethash key (broker-problems broker)))
               (log-line broker text))
             (setf (gethash key problems) t)))
      (detach-again broker #'note)
      (dolist (owner '(:human :admin))
        (let ((reason (open-launch-socket (broker-server broker) owner)))
          (when reason
            (note-launch #'note :open-socket (owner-text owner) reason))))
      (dolist (launch-id (remove-duplicates (append (live-launch-ids broker #'note)
                                                    (registered-launch-ids broker #'note))
                                            :key #'launch-id-text :test #'string=))
        (check-launch broker launch-id #'note))
      (check-rallies broker #'note))
    (setf (broker-problems broker) problems)
    nil))

;;; The referee's runs. Each has a claim, taken with the commit that asked for it (TAKE-CLAIMS), and
;;; dropped once its answer has been committed, or once it is known that there is none.

(defun referee-answered-input (rally generation result)
  "The input of the answer RESULT, keys of MAKE-REFEREE-ANSWERED, to the run of GENERATION of the
rally with the ID RALLY, read in the transaction, or NIL when there is no such rally."
  (let ((view (read-rally-view rally)))
    (and view (apply #'make-referee-answered view generation (read-rally-reads view) result))))

(defun answer-run (broker rally generation result)
  "Commit RESULT, the answer of the run of GENERATION of RALLY, as a change of the rally, then drop
the run's claim. A run with no answer, RESULT NIL, only drops it. A failure is logged."
  (unwind-protect
       (when result
         (handler-case
             (loop for (effect . reason)
                     in (change-memoryless broker #'decide-rally
                                           (lambda ()
                                             (referee-answered-input rally generation result)))
                   do (note-launch (log-note broker) effect rally reason))
           (error (condition)
             (note-launch (log-note broker) :referee-answer rally (condition-text condition)))))
    (drop-claim broker rally generation)))

(defun remember-run (broker thread)
  "Add THREAD to the runs of BROKER, and forget those that have ended."
  (with-state-lock (broker)
    (setf (broker-runs broker)
          (cons thread (remove-if-not #'sb-thread:thread-alive-p (broker-runs broker))))))

(defun start-run-thread (broker rally name reference worktree answer)
  "The thread of a run of the referee NAME for the rally with the ID RALLY, which calls ANSWER, or
NIL when the run cannot start, which is logged: NAME is not registered, or the thread starter
signals."
  (let ((path (cdr (assoc name (broker-referees broker) :test #'string=))))
    (flet ((cannot-start (reason)
             (log-line broker (format nil "referee of rally ~A: the run cannot start: ~A"
                                      (short-id rally) reason))
             nil))
      (if (null path)
          (cannot-start (format nil "~A is not registered" name))
          (handler-case
              (start-referee-run rally path reference worktree
                                 :limit (broker-referee-limit broker)
                                 :stop-p (lambda () (stopping-p broker))
                                 :answer answer
                                 :log (lambda (text) (log-line broker text))
                                 :start-thread (broker-start-thread broker))
            (error (condition)
              (cannot-start (condition-text condition))))))))

(defun start-run (broker rally generation)
  "Start the run of GENERATION of the rally with the ID RALLY, on a thread of its own, unless the
rally has ended or the broker is stopping. A run that cannot start answers start-failed at once: the
change of that answer drops the claim (RV-042 F-21). Return NIL."
  (let ((run (read-under-lock broker (lambda () (read-referee-run rally))))
        (answer (lambda (result) (answer-run broker rally generation result))))
    (if (null run)
        (drop-claim broker rally generation)
        (destructuring-bind (name reference worktree) run
          (let ((thread (start-run-thread broker rally name reference worktree answer)))
            (if thread
                (remember-run broker thread)
                (funcall answer '(:failure :start-failed))))))
    nil))

(defun join-runs (broker)
  "Wait for the threads of the referee runs, which the stop flag ends, for at most +JOIN-LIMIT+
seconds in all. Log each that has not ended by then."
  (let ((deadline (+ (get-internal-real-time) (* +join-limit+ internal-time-units-per-second))))
    (dolist (thread (with-state-lock (broker) (broker-runs broker)))
      (let ((left (/ (max 0 (- deadline (get-internal-real-time))) internal-time-units-per-second)))
        (when (eq :timeout (nth-value 1 (sb-thread:join-thread thread :timeout left :default nil)))
          (log-line broker (format nil "~A did not stop within ~A s"
                                   (sb-thread:thread-name thread) +join-limit+)))))))

;;; The stop

(defun request-stop (broker)
  "From now on no transaction starts. This takes no lock, so a signal handler may call it, whatever
its thread was doing."
  (setf (broker-stopping broker) t))

(defun stopping-p (broker)
  (broker-stopping broker))

(defun await-effects (broker)
  "Wait until every change that has committed has its effects, at most as long as a client may take
for an answer."
  (sb-ext:wait-for (zerop (broker-unfinished broker))
                   :timeout (socket-server-answer-limit (broker-server broker))))

(defun stop-broker (broker)
  "Finish what has begun, end the referee runs and join their threads, and close the sockets. The
check must have ended, because it opens them. A killed run answers nothing. A change that waits for the database is waited for without limit, but no thread is: one may be
parsing a line. No file is deleted, and the store stays open, because only the process's end proves
that nobody uses it."
  (request-stop broker)
  (with-state-lock (broker))            ; whoever had it has committed or failed
  (await-effects broker)
  (join-runs broker)
  (let ((notifier (broker-notifier broker)))
    (when notifier
      (stop-notifier notifier)))
  (dolist (owner (listener-owners (broker-server broker)))
    (let ((reason (close-launch-socket (broker-server broker) owner)))
      (when reason
        (note-launch (log-note broker) :close-socket (owner-text owner) reason)))))

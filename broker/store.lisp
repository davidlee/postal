;;;; The store: one locked connection to a database, its migrations, its launches and their mail.
;;;; A store is a Postmodern connection that holds the database's advisory lock.

(defpackage #:postal-broker/store
  (:use #:cl)
  (:local-nicknames (#:jzon #:com.inuoe.jzon))
  (:import-from #:postal-broker/core/launch-id #:launch-id-text)
  (:import-from #:postal-broker/core/wakes #:make-wake #:make-hint #:make-wake-reads)
  (:import-from #:postal-broker/core/decide
                #:make-stored-launch #:stored-launch-retired-p #:make-turn-reads)
  (:import-from #:postal-broker/core/mail
                #:make-request-record #:make-stored-delivery #:make-status-delivery
                #:make-original
                #:make-letter #:make-notice #:make-rally-notice #:make-agent #:make-undelivered
                #:make-candidate #:wake-word #:json-object)
  (:import-from #:postal-broker/core/rally
                #:make-stop-attempt #:make-rally-party #:make-rally-view #:make-open-launch
                #:make-rally-reads #:make-hook-reads #:rally-view-id #:rally-view-state
                #:rally-view-holder)
  (:import-from #:postal-broker/core/views #:make-view-row #:make-queue-line)
  (:import-from #:postal-broker/core/events
                #:make-event-context #:make-event-launch #:make-event-delivery #:make-event-rally
                #:field-key)
  (:export #:connect #:open-store #:close-store #:usable-p #:database-in-use
           #:migrate #:newer-database
           #:with-store-transaction #:live-launches #:read-launch #:store-fact
           #:new-id #:read-request-record #:read-standing #:read-name-holder
           #:read-name-holders #:read-delivery-prefixes #:read-message-prefixes #:message-known-p
           #:read-original #:read-deliveries #:read-sender
           #:read-status-deliveries #:read-inbox #:read-turn-reads #:read-agent
           #:read-project-agents #:read-human-agents
           #:read-undelivered #:read-open-wakes #:read-wake-reads
           #:read-rally-view #:read-referee-run #:read-live-rally-views #:read-live-rally-ids #:read-rally-prefixes #:read-launch-rally #:read-rally-reads #:read-hook-reads
           #:read-open-launch
           #:read-thread #:read-queue-lines #:read-pending-rows #:read-strandings
           #:read-event-context #:read-history))

(in-package #:postal-broker/store)

;;; The connection

(defun connect (&key database user socket-directory (port 5432))
  "A Postmodern connection over the Unix socket in SOCKET-DIRECTORY, without the lock."
  (let ((cl-postgres:*unix-socket-dir*
          (namestring (uiop:ensure-directory-pathname socket-directory))))
    (pomo:connect database user "" :unix :port port)))

(defun close-store (store)
  "Close the connection, which frees the lock."
  (pomo:disconnect store))

(defmacro with-store-transaction ((store) &body body)
  "Evaluate BODY in a transaction on STORE. The reads and STORE-FACT belong inside: this
binds Postmodern's current connection, which a new thread does not have."
  `(let ((pomo:*database* ,store))
     (pomo:with-transaction () ,@body)))

(defun usable-p (store)
  "Whether STORE still answers queries. It does not when the connection is lost, or left in a
transaction that failed."
  (let ((pomo:*database* store))
    (ignore-errors (eql 1 (pomo:query "select 1" :single)))))

;;; The lock

(defconstant +lock-key+ 4242424242
  "Any fixed number. PostgreSQL keeps a separate set of advisory locks for each database.")

(define-condition database-in-use (error) ()
  (:report "Another broker uses this database."))

(defun lock-database (store)
  (let ((pomo:*database* store))
    (unless (pomo:query "select pg_try_advisory_lock($1)" +lock-key+ :single)
      (error 'database-in-use))))

;;; Migrations

(define-condition newer-database (error) ()
  (:report "The database has a newer migration than this broker."))

(defun migration-number (path)
  "The number in a file name NNNN-name.sql."
  (let ((name (pathname-name path)))
    (if (and (> (length name) 5)
             (every #'digit-char-p (subseq name 0 4))
             (char= (char name 4) #\-))
        (parse-integer name :end 4)
        (error "~A is not named NNNN-name.sql." path))))

(defun migration-files (directory)
  "A list of (number . path) for each .sql file in DIRECTORY, in order."
  (let ((files (loop for path in (uiop:directory-files (uiop:ensure-directory-pathname directory))
                     when (equal (pathname-type path) "sql")
                       collect (cons (migration-number path) path))))
    (unless (= (length files) (length (remove-duplicates files :key #'car)))
      (error "Two migrations in ~A have the same number." directory))
    (sort files #'< :key #'car)))

(defun recorded-migrations ()
  (unless (pomo:table-exists-p "schema_migrations")
    (pomo:execute "create table schema_migrations (number integer primary key)"))
  (pomo:query "select number from schema_migrations" :column))

(defun migrate (store directory)
  "Apply the migrations in DIRECTORY that the database has not recorded."
  (let* ((pomo:*database* store)
         (files (migration-files directory))
         (recorded (recorded-migrations)))
    (when (> (reduce #'max recorded :initial-value 0)
             (reduce #'max files :key #'car :initial-value 0))
      (error 'newer-database))
    (loop for (number . path) in files
          unless (member number recorded)
            do (with-store-transaction (store)
                 (dolist (statement (pomo:read-queries path))
                   (pomo:execute statement))
                 (pomo:execute "insert into schema_migrations values ($1)" number)))))

(defun open-store (connection-arguments
                   &optional (migrations (asdf:system-relative-pathname "postal-broker"
                                                                        "migrations/")))
  "Connect with the arguments of CONNECT, take the lock, and only then migrate."
  (let ((store (apply #'connect connection-arguments))
        (ready nil))
    (unwind-protect (progn (lock-database store)
                           (migrate store migrations)
                           (setf ready t)
                           store)
      (unless ready
        (close-store store)))))

;;; Launches. These functions run inside WITH-STORE-TRANSACTION. Postmodern reads null as
;;; :NULL, and sends NIL as false.

(defun known (value)
  "VALUE, or NIL when it is null (Postmodern's :NULL or jzon's NULL)."
  (if (or (eq value :null) (eq value 'null)) nil value))

(defun live-launches ()
  "The text of the ID of each launch that has not retired, in order."
  (pomo:query "select id from launches where retired_at is null order by id" :column))

(defun read-launch (launch-id)
  "The STORED-LAUNCH of LAUNCH-ID, or NIL when it has no row."
  (let ((row (pomo:query "select boot, pid_namespace, start_ticks, run, project,
                                 conversation, turn, sends, send_cap, cap_override,
                                 retired_at is not null
                          from launches where id = $1"
                         (launch-id-text launch-id) :row)))
    (when row
      (destructuring-bind (boot pid-namespace start-ticks run project conversation turn sends
                           send-cap cap-override retired-p)
          row
        (make-stored-launch :boot boot
                            :pid-namespace pid-namespace
                            :start-ticks start-ticks
                            :run run
                            :project project
                            :conversation (known conversation)
                            :turn (known turn)
                            :sends sends
                            :send-cap (known send-cap)
                            :cap-override (known cap-override)
                            :retired-p retired-p)))))

(defmacro update-one (table assignments condition object &rest values)
  "Change the single row of TABLE that CONDITION selects; OBJECT is $1 and VALUES are $2
and up. Signal an error unless exactly one row changes."
  `(unless (= 1 (pomo:execute ,(format nil "update ~A set ~A where ~A"
                                       table assignments condition)
                              ,object ,@values))
     (error "No row of ~A to update for ~A." ,table ,object)))

(defmacro update-launch (assignments launch &rest values)
  "Change the row of LAUNCH, which must exist and not have retired. ASSIGNMENTS is a
literal piece of SQL, in which VALUES are $2 and up."
  `(update-one "launches" ,assignments "id = $1 and retired_at is null" ,launch ,@values))

(defmacro update-wakes (assignments deliveries &rest values)
  "Change the wake row of each of DELIVERIES, which must all exist. ASSIGNMENTS is a piece
of SQL, in which VALUES are $2 and up. Repeated IDs count once."
  (let ((ids (gensym "DELIVERIES")) (changed (gensym "CHANGED")))
    `(let* ((,ids ,deliveries)
            (,changed (pomo:execute
                       ,(format nil "update wakes set ~A
                                     where delivery = any($1::uuid[])"
                                assignments)
                       (coerce ,ids 'simple-vector)
                       ,@values)))
       (unless (= ,changed (length (remove-duplicates ,ids :test #'equal)))
         (error "Some wake of ~A is not stored." ,ids)))))

(defun end-claims (launch)
  "Claims end with the conversation and with the run."
  (pomo:execute "delete from claims where launch = $1" launch))

;;; The read sets of the mailbox rules and the reports, inside WITH-STORE-TRANSACTION. A LAUNCH
;;; is the text of its ID. No function here locks a row: the broker's state lock keeps what they
;;; read true until the commit.

(defun new-id ()
  (pomo:query "select gen_random_uuid()" :single))

(defun read-request-record (launch id)
  "The record of the request ID of LAUNCH, or NIL."
  (let ((row (pomo:query "select type, content::text, result::text from requests
                          where address = $1 and id = $2"
                         launch id :row)))
    (when row
      (destructuring-bind (type content result) row
        (make-request-record type (jzon:parse content) (jzon:parse result))))))

(defun standing (retired-p)
  (if retired-p :retired :live))

(defun sender-standing (sender retired-p)
  "NIL for a notice, which has no sender."
  (and sender (standing retired-p)))

(defun read-standing (launch-id)
  "The standing of LAUNCH-ID, or NIL when it has no row. The human is always live."
  (if (equal launch-id "human")
      :live
      (let ((stored (read-launch launch-id)))
        (and stored (standing (stored-launch-retired-p stored))))))

(defun read-name-holder (name)
  "The live launch with NAME, or NIL."
  (pomo:query "select id from launches where retired_at is null and split_part(id, '@', 1) = $1
               order by id limit 1"
              name :single))

(defun read-name-holders (name)
  "The IDs of every live launch with NAME, in order."
  (pomo:query "select id from launches where retired_at is null and split_part(id, '@', 1) = $1
               order by id"
              name :column))

(defconstant +prefix-read-limit+ 6
  "The most IDs that a prefix read returns for one prefix.")

(defun read-delivery-prefixes (address prefixes)
  "For each of PREFIXES, in order, the candidates of the deliveries of ADDRESS whose ID begins
with it, ordered by ID, at most +PREFIX-READ-LIMIT+."
  (loop for prefix in prefixes
        collect (loop for (id at party)
                          in (pomo:query "select d.id::text,
                                                 to_char(m.sent_at at time zone 'UTC',
                                                         'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"'),
                                                 coalesce(m.sender, stranded.recipient)
                                          from deliveries d
                                          join messages m on m.id = d.message
                                          left join deliveries stranded
                                            on stranded.message = m.notice_of
                                          where d.recipient = $1
                                            and left(d.id::text, length($2)) = $2
                                          order by d.id limit $3"
                                         address prefix +prefix-read-limit+)
                      collect (make-candidate :id id :at at :direction :from :party (known party)))))

(defun read-message-prefixes (address prefix scope)
  "The candidates of the messages that ADDRESS sent, or sent or received when SCOPE is
:SENT-OR-RECEIVED, whose ID begins with PREFIX, ordered by ID, at most +PREFIX-READ-LIMIT+."
  (loop for (id at direction party)
            in (pomo:query (ecase scope
                             (:sent "select m.id::text,
                                            to_char(m.sent_at at time zone 'UTC',
                                                    'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"'),
                                            'to', d.recipient
                                     from messages m join deliveries d on d.message = m.id
                                     where m.sender = $1
                                       and left(m.id::text, length($2)) = $2
                                     order by m.id limit $3")
                             (:sent-or-received
                              "select m.id::text,
                                      to_char(m.sent_at at time zone 'UTC',
                                              'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"'),
                                      case when m.sender = $1 then 'to' else 'from' end,
                                      case when m.sender = $1
                                           then (select d.recipient from deliveries d
                                                 where d.message = m.id
                                                 order by d.id limit 1)
                                           else coalesce(m.sender, stranded.recipient)
                                      end
                               from messages m
                               left join deliveries stranded
                                 on stranded.message = m.notice_of
                               where (m.sender = $1 or exists (select 1 from deliveries d
                                                               where d.message = m.id
                                                                 and d.recipient = $1))
                                 and left(m.id::text, length($2)) = $2
                               order by m.id limit $3"))
                           address prefix +prefix-read-limit+)
        collect (make-candidate :id id :at at
                                :direction (if (string= direction "to") :to :from)
                                :party party)))

(defun message-known-p (launch message)
  "Whether LAUNCH sent or received MESSAGE."
  (pomo:query "select exists (select 1 from messages where id = $2 and sender = $1)
                   or exists (select 1 from deliveries where message = $2 and recipient = $1)"
              launch message :single))

(defparameter *delivery-columns*
  "d.id, d.recipient, exists (select 1 from acknowledgements a where a.delivery = d.id),
   exists (select 1 from strandings s where s.delivery = d.id),
   (select w.status from wakes w where w.delivery = d.id)"
  "The columns of a delivery D: its ID, its recipient, the arguments of DELIVERY-STATE, and the one of
KEYWORD-OF.")

(defun delivery-state (acknowledged-p stranded-p)
  (cond (acknowledged-p :acknowledged)
        (stranded-p :stranded)
        (t :pending)))

(defun keyword-of (text)
  "The keyword named by TEXT, a status or an outcome, or NIL when it is null."
  (let ((name (known text)))
    (and name (intern (string-upcase name) :keyword))))

(defun read-original (delivery)
  "The stored delivery with the ID DELIVERY and its message, or NIL."
  (let ((row (pomo:query (format nil "select ~A, m.id, m.kind, m.sender, l.retired_at is not null,
                                             d.reply_to is not null,
                                             exists (select 1 from deliveries r
                                                     where r.reply_to = d.id)
                                      from deliveries d
                                      join messages m on m.id = d.message
                                      left join launches l on l.id = m.sender
                                      where d.id = $1"
                                 *delivery-columns*)
                         delivery :row)))
    (when row
      (destructuring-bind (id recipient acknowledged-p stranded-p wake message kind sender
                           retired-p reply-p replied-p)
          row
        (let ((sender (known sender)))
          (make-original :id id :recipient recipient
                         :state (delivery-state acknowledged-p stranded-p)
                         :wake (keyword-of wake)
                         :message message :kind kind :sender sender
                         :sender-standing (sender-standing sender retired-p)
                         :reply-p reply-p :replied-p replied-p))))))

(defun deliveries-where (condition value)
  "The stored deliveries D that meet CONDITION, a piece of SQL in which VALUE is $1."
  (loop for (id recipient acknowledged-p stranded-p wake)
          in (pomo:query (format nil "select ~A from deliveries d where ~A order by d.id"
                                 *delivery-columns* condition)
                         value)
        collect (make-stored-delivery id recipient (delivery-state acknowledged-p stranded-p)
                                      (keyword-of wake))))

(defun read-deliveries (ids)
  "The deliveries for those of IDS that are stored."
  (deliveries-where "d.id = any($1::uuid[])" (coerce ids 'simple-vector)))

(defun read-status-deliveries (message)
  "The deliveries of MESSAGE, with each recipient's project and whether it has retired, in ID order."
  (loop for (id recipient acknowledged-p stranded-p wake recipient-project recipient-retired-p)
          in (pomo:query (format nil "select ~A, rl.project,
                                           coalesce(rl.retired_at is not null, false)
                                    from deliveries d
                                    left join launches rl on rl.id = d.recipient
                                    where d.message = $1
                                    order by d.id"
                                 *delivery-columns*)
                         message)
        collect (make-status-delivery
                 :id id :recipient recipient
                 :state (delivery-state acknowledged-p stranded-p)
                 :wake (keyword-of wake)
                 :recipient-project (known recipient-project)
                 :recipient-retired-p (and recipient-retired-p t))))

(defun read-sender (message)
  "The sender of MESSAGE, or NIL for a notice or an unknown one."
  (known (pomo:query "select sender from messages where id = $1" message :single)))

(defconstant +turn-reads-limit+ 100
  "The most deliveries that the answer to a turn report names.")

(defun read-inbox (launch limit)
  "The oldest pending letters and notices of LAUNCH, at most LIMIT: stranded notices and rally
notices, which tell what happened to a rally. Those of one instant are in the order of their
delivery IDs. A message has one delivery, so a notice names the one recipient."
  (loop for (delivery message kind sent-at sender confinement follows text about recipient
             sender-project sender-retired-p recipient-project rally)
          in (pomo:query "select d.id, m.id, m.kind,
                                 to_char(m.sent_at at time zone 'UTC',
                                         'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"'),
                                 m.sender,
                                 case when m.sender = 'human' then 'human' else l.confinement end,
                                 m.follows, m.text,
                                 m.notice_of, stranded.recipient,
                                 l.project, coalesce(l.retired_at is not null, false),
                                 retired.project, m.rally
                          from pending_deliveries d
                          join messages m on m.id = d.message
                          left join launches l on l.id = m.sender
                          left join deliveries stranded on stranded.message = m.notice_of
                          left join launches retired on retired.id = stranded.recipient
                          where d.recipient = $1
                          order by m.sent_at, d.id limit $2"
                         launch limit)
        collect (cond ((string= kind "message")
                       (make-letter :delivery delivery :message message :sent-at sent-at
                                    :sender sender :sender-confinement confinement
                                    :sender-project (known sender-project)
                                    :sender-retired-p (and sender-retired-p t)
                                    :follows (known follows) :text text))
                      ((string= kind "stranded-notice")
                       (make-notice :delivery delivery :message message :sent-at sent-at
                                    :about about :recipient recipient
                                    :recipient-project (known recipient-project)))
                      (t
                       (make-rally-notice :delivery delivery :message message :kind kind
                                          :sent-at sent-at :rally rally :text text)))))

;;;; The human's views: the reads behind thread and queues.

(defparameter *sent-at-sql*
  "to_char(~A at time zone 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"')"
  "The SQL that formats a timestamptz as the wire's sent_at.")

(defparameter *other-project-sql*
  "case m.kind when 'stranded-notice' then retired.project
               when 'message' then sl.project
               else mr.project end"
  "The SQL of a delivery's other party's project, by the rule of §4: a notice of a rally has the
rally's stored project, no launch's.")

(defun sent-at-sql (expression)
  "The SQL that formats timestamptz EXPRESSION as the wire's sent_at."
  (format nil *sent-at-sql* expression))

(defparameter *view-row-joins*
  "left join launches sl on sl.id = m.sender
   left join launches rl on rl.id = d.recipient
   left join deliveries stranded on stranded.message = m.notice_of
   left join launches retired on retired.id = stranded.recipient
   left join rallies mr on mr.id = m.rally"
  "The joins of a view row: sender, recipient and, for a notice, its retired launch or its rally.")

(defun view-row-columns (wake)
  "The columns of a view row, with WAKE as the SQL of its wake status."
  (format nil "d.id, m.id, m.kind, ~A, m.sender, sl.project,
               coalesce(sl.retired_at is not null, false), d.recipient,
               rl.project, coalesce(rl.retired_at is not null, false),
               exists (select 1 from acknowledgements a where a.delivery = d.id),
               exists (select 1 from strandings s where s.delivery = d.id),
               m.follows, m.notice_of, stranded.recipient, retired.project,
               m.text, ~A"
          (sent-at-sql "m.sent_at") wake))

(defun view-row-from (row)
  "The VIEW-ROW of ROW, the columns of VIEW-ROW-COLUMNS."
  (destructuring-bind (delivery message kind sent-at sender sender-project sender-retired-p
                       recipient recipient-project recipient-retired-p
                       acknowledged-p stranded-p follows about retired retired-project
                       text wake)
      row
    (make-view-row :delivery delivery
                   :message message
                   :kind kind
                   :sent-at sent-at
                   :sender (known sender)
                   :sender-project (known sender-project)
                   :sender-retired-p (and sender-retired-p t)
                   :recipient recipient
                   :recipient-project (known recipient-project)
                   :recipient-retired-p (and recipient-retired-p t)
                   :state (delivery-state acknowledged-p stranded-p)
                   :follows (known follows)
                   :about (known about)
                   :retired (known retired)
                   :retired-project (known retired-project)
                   :text (known text)
                   :wake (keyword-of wake))))

(defun read-thread (address limit)
  "The last LIMIT deliveries that ADDRESS sent or received, oldest first."
  (reverse
   (loop for row in (pomo:query
                     (format nil "select ~A
                                  from deliveries d
                                  join messages m on m.id = d.message
                                  ~A
                                  where d.id in (
                                    select d.id from messages m
                                    join deliveries d on d.message = m.id
                                    where m.sender = $1
                                    union
                                    select d.id from deliveries d where d.recipient = $1)
                                  order by m.sent_at desc, d.id desc
                                  limit $2"
                             (view-row-columns "null") *view-row-joins*)
                     address limit)
           collect (view-row-from row))))

(defun read-queue-lines (project)
  "One QUEUE-LINE for each recipient, and for the human each sender project, of the pending
mail that belongs to PROJECT, if given."
  (loop for (address line-project count oldest-at wake)
          in (pomo:query
              (format nil "select recipient, project, count(*), ~A,
                                  (array_agg(status order by sent_at desc, id desc)
                                     filter (where status is not null))[1]
                           from (
                             select d.id, d.recipient, m.sent_at, w.status,
                                    rl.project as recipient_project,
                                    ~A as other_project,
                                    case when d.recipient = 'human'
                                         then ~A else rl.project end as project
                             from pending_deliveries d
                             join messages m on m.id = d.message
                             ~A
                             left join wakes w on w.delivery = d.id
                           ) pending
                           where $1::text is null or $1::text = recipient_project
                             or $1::text = other_project
                           group by recipient, project"
                      (sent-at-sql "min(sent_at)")
                      *other-project-sql* *other-project-sql* *view-row-joins*)
              (or project :null))
        collect (make-queue-line :address address
                                 :project (known line-project)
                                 :count count
                                 :oldest-at oldest-at
                                 :wake (keyword-of wake))))

(defun read-pending-rows (address project limit)
  "The pending deliveries of ADDRESS that belong to PROJECT, if given, oldest first, at most
LIMIT, each with its wake."
  (loop for row in (pomo:query
                    (format nil "select ~A
                                 from pending_deliveries d
                                 join messages m on m.id = d.message
                                 ~A
                                 left join wakes w on w.delivery = d.id
                                 where d.recipient = $1
                                   and ($2::text is null or $2::text = rl.project
                                        or $2::text = ~A)
                                 order by m.sent_at, d.id
                                 limit $3"
                            (view-row-columns "w.status") *view-row-joins*
                            *other-project-sql*)
                    address (or project :null) limit)
        collect (view-row-from row)))

(defun stranding-from ()
  "The FROM and WHERE of a stranding read, with $1 its project filter."
  (format nil "from deliveries d
               join strandings s on s.delivery = d.id
               join messages m on m.id = d.message
               ~A
               where exists (select 1
                             from messages notice_message
                             join pending_deliveries notice_delivery
                               on notice_delivery.message = notice_message.id
                             where notice_message.notice_of = m.id)
                 and ($1::text is null or $1::text = sl.project
                      or $1::text = rl.project)"
          *view-row-joins*))

(defun read-strandings (project limit)
  "The stranded deliveries whose notice is still pending, oldest first, at most LIMIT, and their
count without the limit, for PROJECT when given. Returns the rows and the count."
  (let ((filter (or project :null)))
    (values
     (loop for row in (pomo:query
                       (format nil "select ~A ~A order by m.sent_at, d.id limit $2"
                               (view-row-columns "null") (stranding-from))
                       filter limit)
           collect (view-row-from row))
     (pomo:query (format nil "select count(*) ~A" (stranding-from))
                 filter :single))))

(defun read-turn-reads (launch)
  "How much mail is pending for LAUNCH, notices included, the oldest of it in the order of
READ-INBOX, and the live rally of LAUNCH."
  (let ((rows (pomo:query "select d.id, count(*) over ()
                           from pending_deliveries d
                           join messages m on m.id = d.message
                           where d.recipient = $1
                           order by m.sent_at, d.id limit $2"
                          launch +turn-reads-limit+)))
    (make-turn-reads (or (second (first rows)) 0) ; counted before the limit
                     (mapcar #'first rows)
                     (read-launch-rally launch))))

(defun agents-where (condition parameters connected-p &key (order "l.id") limit)
  "The agents whose launch L meets CONDITION, a piece of SQL in which PARAMETERS are $1 and up.
CONNECTED-P tells from a launch's text whether an adapter is connected. A clock set back makes no
negative age. ORDER is the SQL of the order, and LIMIT, when given, the most agents."
  (let ((query (format nil "select l.id, l.harness, l.worktree, l.confinement, c.role,
                                 coalesce(c.refs, '{}'), c.summary,
                                 case when c.launch is not null then
                                   greatest(0, floor(extract(epoch from
                                                             now() - c.claimed_at)))
                                 end::bigint,
                                 l.project, l.retired_at is not null
                          from launches l left join claims c on c.launch = l.id
                          where ~A order by ~A~@[ limit ~D~]"
                      condition order limit)))
    (loop for (id harness worktree confinement role refs summary claim-age project retired-p)
            in (if parameters
                   (progn
                     (cl-postgres:prepare-query pomo:*database* "" query parameters)
                     (cl-postgres:exec-prepared pomo:*database* "" parameters
                                                'cl-postgres:list-row-reader))
                   (cl-postgres:exec-query pomo:*database* query
                                           'cl-postgres:list-row-reader))
          collect (make-agent :launch id :harness harness :worktree worktree
                              :confinement confinement :connected-p (funcall connected-p id)
                              :role (known role) :refs (coerce refs 'list) :summary (known summary)
                              :claim-age (known claim-age) :project project :retired-p retired-p))))

(defun read-agent (launch connected-p)
  (first (agents-where "l.id = $1" (list launch) connected-p)))

(defun read-project-agents (launch connected-p)
  "The live launches of the project of LAUNCH, itself included."
  (agents-where "l.retired_at is null
                 and l.project = (select project from launches where id = $1)"
                (list launch) connected-p))

(defun read-human-agents (retired-p connected-p)
  "The live launches of every project, in the order of READ-PROJECT-AGENTS, then when RETIRED-P
the retired launches, newest retired_at first, at most 500."
  (let ((live (agents-where "l.retired_at is null" '() connected-p)))
    (if retired-p
        (append live
                (agents-where "l.retired_at is not null" '() connected-p
                              :order "l.retired_at desc, l.id"
                              :limit 500))
        live)))

(defun read-undelivered (launch)
  "The pending deliveries of LAUNCH, which is about to retire, with new IDs for their notices."
  (loop for (delivery message kind sender retired-p reply-p notice notice-delivery)
          in (pomo:query "select d.id, m.id, m.kind, m.sender, l.retired_at is not null,
                                 d.reply_to is not null, gen_random_uuid(), gen_random_uuid()
                          from pending_deliveries d
                          join messages m on m.id = d.message
                          left join launches l on l.id = m.sender
                          where d.recipient = $1
                          order by m.sent_at, d.id"
                         launch)
        for known-sender = (known sender)
        collect (make-undelivered :delivery delivery :message message :kind kind
                                  :sender known-sender
                                  :sender-standing (sender-standing known-sender retired-p)
                                  :reply-p reply-p
                                  :notice notice :notice-delivery notice-delivery)))

(defun read-open-wakes (launch)
  "The open wakes of LAUNCH, in the order of their delivery IDs. The condition is that of the index
open_wakes."
  (loop for (delivery status attempts seen-p)
          in (pomo:query "select w.delivery, w.status, w.attempts, w.seen_at is not null
                          from wakes w join deliveries d on d.id = w.delivery
                          where d.recipient = $1 and (w.seen_at is null or w.status = 'attempting')
                          order by d.id"
                         launch)
        collect (make-wake :delivery delivery :status (keyword-of status)
                           :attempts attempts :seen-p seen-p)))

(defun read-last-hint (launch)
  "The last hint of LAUNCH by its number, because a clock can go back, or NIL when it never had
one."
  (let ((row (pomo:query "select h.id, h.outcome,
                                 extract(epoch from
                                         (now() - coalesce(h.ended_at, h.started_at)))
                                   ::double precision,
                                 exists (select 1 from wakes w
                                         where w.hint = h.id and w.seen_at is not null)
                          from hints h
                          where h.launch = $1
                          order by h.number desc
                          limit 1"
                         launch :row)))
    (when row
      (destructuring-bind (id outcome age seen-p) row
        (make-hint :id id :outcome (keyword-of outcome) :age age :seen-p seen-p)))))

(defun read-wake-reads (launch)
  "The open wakes of LAUNCH, and if it has any, its last hint and a new hint ID."
  (let ((open (read-open-wakes launch)))
    (if open
        (make-wake-reads :open open
                         :hint (read-last-hint launch)
                         :new-hint (new-id))
        (make-wake-reads :open '() :hint nil :new-hint nil))))

;;; Rallies. Their ages are PostgreSQL's, as a hint's are: the core never reads a clock.

(defun age-sql (timestamp)
  "The SQL of the seconds since the timestamptz expression TIMESTAMP, null for a null one."
  (format nil "extract(epoch from now() - ~A)::double precision" timestamp))

(defparameter *rally-view-sql*
  (format nil "select r.id, r.state, r.referee, r.reference, r.round_limit, r.passes, r.holder,
                      r.notice, ~A,
                      exists (select 1 from wakes w where w.delivery = r.notice
                                                      and w.seen_at is not null)
                        or exists (select 1 from acknowledgements a where a.delivery = r.notice),
                      r.stop_allowed_at is not null
                        and (r.notice_at is null or r.stop_allowed_at >= r.notice_at),
                      r.refusals, r.nudges, r.asked_generation, r.answered_generation, ~A,
                      r.ask_again, r.faults, r.fault, r.end_reason, ~A,
                      p.launch, split_part(p.launch, '@', 1), p.opener, p.label, ~A, ~A,
                      s.id, s.hold, s.generation, ~A, s.outcome
               from rallies r
               join rally_parties p on p.rally = r.id
               join launches l on l.id = p.launch
               left join lateral (
                 select a.id, a.hold, a.generation, a.started_at, a.outcome
                 from stop_attempts a
                 where a.rally = r.id and a.launch = p.launch and p.launch = r.holder
                   and a.hold = r.passes
                 order by a.outcome is null desc,
                          case when a.outcome is null then a.started_at end,
                          a.started_at desc, a.id
                 limit 1) s on true
               where ~~A
               order by r.opened_at, r.id, p.opener desc, p.launch"
          (age-sql "r.notice_at") (age-sql "r.answered_at") (sent-at-sql "r.opened_at")
          (age-sql "p.last_act_at")
          (age-sql "l.turn_at") (age-sql "s.started_at"))
  "The rows of the rally views, one for each party, the oldest rally first, with $1 the argument of
the condition.")

(defun rally-view-of (rows)
  "The RALLY-VIEW that ROWS, those of one rally, hold."
  (destructuring-bind (id state referee reference round-limit passes holder notice notice-age
                       notice-seen-p stop-allowed-since-notice-p refusals nudges asked
                       answered answered-age ask-again-p faults fault end-reason opened-at
                       &rest ignored)
      (first rows)
    (declare (ignore ignored))
    (make-rally-view
     :id id :state (keyword-of state) :referee (known referee) :reference (known reference)
     :round-limit round-limit :passes passes :holder (known holder) :notice (known notice)
     :notice-age (known notice-age) :notice-seen-p (and notice-seen-p t)
     :stop-allowed-since-notice-p (and stop-allowed-since-notice-p t)
     :refusals refusals :nudges nudges :asked asked :answered answered
     :answered-age (known answered-age) :ask-again-p (and ask-again-p t) :faults faults
     :fault (known fault) :end-reason (known end-reason) :opened-at opened-at
     :parties
     (loop for row in rows
           collect (destructuring-bind (launch name opener-p label act-age turn-age
                                        attempt hold generation attempt-age outcome)
                       (nthcdr 21 row)
                     (make-rally-party
                      :launch launch :name name :opener-p opener-p :label (known label)
                      :act-age (known act-age) :turn-age (known turn-age)
                      :holder-attempt (and (known attempt)
                                           (make-stop-attempt
                                            :id attempt :hold hold
                                            :generation (known generation)
                                            :age attempt-age
                                            :outcome (keyword-of outcome)))))))))

(defun rally-views-where (condition &optional (argument nil argument-p))
  "The RALLY-VIEWs of the rallies that CONDITION, a piece of SQL in which ARGUMENT, when given, is
$1, selects, the oldest first. One query."
  (let ((sql (format nil *rally-view-sql* condition)))
    (loop with rows = (if argument-p (pomo:query sql argument) (pomo:query sql))
          while rows
          collect (let ((id (first (first rows))))
                    (rally-view-of (loop while (and rows (equal id (first (first rows))))
                                         collect (pop rows)))))))

(defun rally-view-where (condition argument)
  "The RALLY-VIEW of the rally that CONDITION, a piece of SQL in which ARGUMENT is $1, selects, or
NIL when none."
  (first (rally-views-where condition argument)))

(defun read-rally-view (rally)
  "The RALLY-VIEW of the rally with the ID RALLY, or NIL."
  (rally-view-where "r.id = $1" rally))

(defun read-referee-run (rally)
  "What a run of the referee of the live rally RALLY needs, as a list: the referee's name, the
reference and the worktree. NIL when the rally has ended or has no referee."
  (pomo:query "select referee, reference, worktree from rallies
               where id = $1 and state <> 'ended' and referee is not null"
              rally :row))

(defun read-rally-prefixes (prefix)
  "The candidates of the rallies whose ID begins with PREFIX, ordered by ID, at most
+PREFIX-READ-LIMIT+ (DEC-039)."
  (loop for (id at) in (pomo:query "select id::text,
                                          to_char(opened_at at time zone 'UTC',
                                                  'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"')
                                   from rallies where left(id::text, length($1)) = $1
                                   order by id limit $2"
                                   prefix +prefix-read-limit+)
        collect (make-candidate :id id :at at)))

(defun read-live-rally-ids ()
  "The IDs of the rallies that have not ended, in order."
  (pomo:query "select id::text from rallies where state <> 'ended' order by id" :column))

(defun read-live-rally-views ()
  "The RALLY-VIEWs of the rallies that have not ended, the oldest first."
  (rally-views-where "r.state <> 'ended'"))

(defun read-launch-rally (launch)
  "The RALLY-VIEW of the live rally that LAUNCH is a party to, or NIL."
  (rally-view-where "r.id = (select rally from rally_parties where launch = $1 and live)" launch))

(defun read-rally-reads (view)
  "The RALLY-READS of a pass or an end of the live rally VIEW: the open wakes of its holder, whether
its turn notice is unacknowledged, and the IDs of two notices, (MESSAGE . DELIVERY) each, that a bind
or an end of two parties uses (a pass uses the first). Nothing for no rally, or an ended one."
  (if (and view (not (eq (rally-view-state view) :ended)))
      (destructuring-bind (pending-p &rest ids)
          (pomo:query "select r.notice is not null
                              and not exists (select 1 from acknowledgements a
                                              where a.delivery = r.notice),
                              gen_random_uuid(), gen_random_uuid(),
                              gen_random_uuid(), gen_random_uuid()
                       from rallies r where r.id = $1"
                      (rally-view-id view) :row)
        (make-rally-reads :open-wakes (and (rally-view-holder view)
                                           (read-open-wakes (rally-view-holder view)))
                          :notice-pending-p pending-p
                          :notices (list (cons (first ids) (second ids))
                                         (cons (third ids) (fourth ids)))))
      (make-rally-reads)))

(defun read-hook-reads (launch attempt run-current-p turn)
  "The HOOK-READS of a hook request of LAUNCH: RUN-CURRENT-P and the stored TURN of the launch, and
the stop attempt that LAUNCH stored under the ID ATTEMPT, if any, with the ID of its rally."
  (let ((row (and attempt
                  (pomo:query (format nil "select a.id, a.hold, a.generation, ~A, a.outcome, a.rally
                                           from stop_attempts a
                                           where a.launch = $1 and a.id = $2"
                                      (age-sql "a.started_at"))
                              launch attempt :row))))
    (destructuring-bind (&optional id hold generation age outcome rally) row
      (make-hook-reads :run-current-p run-current-p :turn turn
                       :attempt (and id (make-stop-attempt :id id :hold hold
                                                           :generation (known generation)
                                                           :age age
                                                           :outcome (keyword-of outcome)))
                       :attempt-rally rally))))

(defun read-open-launch (launch)
  "The OPEN-LAUNCH of the launch with the ID text LAUNCH, or NIL when it has no row."
  (let ((row (pomo:query "select retired_at is not null, project, confinement, worktree,
                                 exists (select 1 from rally_parties p
                                         where p.launch = l.id and p.live)
                          from launches l where l.id = $1"
                         launch :row)))
    (when row
      (destructuring-bind (retired-p project confinement worktree busy-p) row
        (make-open-launch :address launch :standing (standing retired-p) :project project
                          :confinement confinement :worktree worktree :busy-p busy-p)))))

;;; Events. The context of a change's facts and the history before a subscription.

(defun read-event-rallies (facts)
  "The EVENT-RALLYs that FACTS name, from their stored rows: the project is the rally's own."
  (let ((rallies (remove-duplicates
                  (loop for fact in facts
                        for rally = (getf (rest fact) :rally)
                        when (stringp rally) collect rally)
                  :test #'equal)))
    (when rallies
      (loop for (id project referee reference round-limit parties)
              in (pomo:query "select r.id::text, r.project, r.referee, r.reference, r.round_limit,
                                     array_agg(p.launch order by p.opener desc, p.launch)
                              from rallies r join rally_parties p on p.rally = r.id
                              where r.id = any($1::uuid[]) group by r.id"
                             (coerce rallies 'simple-vector))
            collect (make-event-rally :id id :project (known project) :referee (known referee)
                                      :reference (known reference) :round-limit round-limit
                                      :parties (coerce parties 'list))))))

(defun read-event-context (facts)
  "The event context of FACTS: the transaction's time, every launch the facts name, every delivery
an acknowledgement or stranding fact names and every rally. One statement, with the deliveries'
parties added to the launches, and one for the rallies, when there are any."
  (let ((parties (loop for fact in facts
                       append (loop for key in '(:launch :recipient)
                                    for value = (getf (rest fact) key)
                                    when (stringp value)
                                      collect value)))
        (deliveries (loop for fact in facts
                          for value = (getf (rest fact) :delivery)
                          when (and (member (first fact)
                                            '(:delivery-acknowledged :delivery-stranded))
                                    (stringp value))
                            collect value))
        (launches '())
        (context-deliveries '())
        (at nil))
    (loop for row in (pomo:query
                      (format nil
                              "with named_deliveries as (
                                 select d.id::text as id, d.message::text as message,
                                        m.sender as sender, d.recipient as recipient,
                                        stranded.recipient as retired
                                 from deliveries d
                                 join messages m on m.id = d.message
                                 left join deliveries stranded
                                   on stranded.message = m.notice_of
                                 where d.id = any($2::uuid[])
                               ),
                               named_launches as (
                                 select id from unnest($1::text[]) as u(id)
                                 union
                                 select sender from named_deliveries where sender is not null
                                 union
                                 select recipient from named_deliveries
                                 union
                                 select retired from named_deliveries where retired is not null
                               )
                               select 'at'::text, ~A, null::text, null::text, null::text,
                                      null::text
                               union all
                               select 'launch'::text, l.id, l.project, l.harness,
                                      l.confinement, null::text
                               from launches l
                               where l.id in (select id from named_launches)
                               union all
                               select 'delivery'::text, d.id, d.message, d.sender,
                                      d.recipient, d.retired
                               from named_deliveries d"
                              (sent-at-sql "now()"))
                      (coerce (remove-duplicates parties :test #'equal) 'simple-vector)
                      (coerce (remove-duplicates deliveries :test #'equal) 'simple-vector))
          do (destructuring-bind (kind &rest values) row
               (cond ((string= kind "at")
                      (setf at (first values)))
                     ((string= kind "launch")
                      (destructuring-bind (id project harness confinement ignored) values
                        (declare (ignore ignored))
                        (push (make-event-launch
                               :id id :project (known project)
                               :harness (known harness)
                               :confinement (known confinement))
                              launches)))
                     ((string= kind "delivery")
                      (destructuring-bind (id message sender recipient retired) values
                        (push (make-event-delivery
                               :id id :message message :sender (known sender)
                               :recipient recipient :retired (known retired))
                              context-deliveries))))))
    (make-event-context :at at
                        :launches (nreverse launches)
                        :deliveries (nreverse context-deliveries)
                        :rallies (read-event-rallies facts))))

(defun history-row (json-text)
  "The plist history row that JSON-TEXT holds, ready for EVENT-FROM-ROW."
  (let ((object (jzon:parse json-text))
        (row '()))
    (maphash (lambda (key value)
               (setf (getf row (field-key key)) (known value)))
             object)
    (let ((event (getf row :event)))
      (when (equal event "wake")
        (setf (getf row :deliveries) :unknown))
      (when (getf row :parties)
        (setf (getf row :parties)
              (map 'simple-vector (lambda (party)
                                    (json-object "launch" (gethash "launch" party)
                                                 "name" (gethash "name" party)))
                   (getf row :parties))))
      (when (member event '("message" "turn-notice" "rally-notice") :test #'equal)
        (setf (getf row :wake)
              (wake-word (keyword-of (getf row :wake))))))
    row))

(defparameter *rally-history-fields*
  "'rally', r.id::text, 'project', r.project, 'referee', r.referee, 'reference', r.reference,
   'parties', (select jsonb_agg(jsonb_build_object('launch', p.launch,
                                                    'name', split_part(p.launch, '@', 1))
                                order by p.opener desc, p.launch)
               from rally_parties p where p.rally = r.id)"
  "The SQL of the fields that every rally event of the history has, of the rally row R.")

(defun read-history (n)
  "At most N history rows, oldest first: the newest N of each source, merged, then the newest
N of those. A row is a plist for EVENT-FROM-ROW."
  (when (plusp n)
    (loop for (row-text) in
          (pomo:query
           (format nil
                   "with message_history as (
                      select m.sent_at as at_ts,
                             m.kind as source,
                             d.id::text as id,
                             jsonb_build_object(
                               'event', m.kind,
                               'at', ~A,
                               'message', m.id::text,
                               'delivery', d.id::text,
                               'from', m.sender,
                               'from_project', sl.project,
                               'to', d.recipient,
                               'to_project', rl.project,
                               'rally', m.rally::text,
                               'follows', m.follows::text,
                               'reply_to', d.reply_to::text,
                               'quiet', m.quiet,
                               'wake', w.status,
                               'text', m.text,
                               'about', m.notice_of::text,
                               'retired', stranded.recipient,
                               'retired_project', retired.project
                             ) as row
                      from messages m
                      join deliveries d on d.message = m.id
                      ~A
                      left join wakes w on w.delivery = d.id
                      order by m.sent_at desc, d.id desc
                      limit $1
                    ),
                    ack_history as (
                      select a.at as at_ts, 'ack' as source, d.id::text as id,
                             jsonb_build_object(
                               'event', 'ack',
                               'at', ~A,
                               'delivery', d.id::text,
                               'message', d.message::text,
                               'from', m.sender,
                               'from_project', sl.project,
                               'to', d.recipient,
                               'to_project', rl.project,
                               'retired', stranded.recipient,
                               'retired_project', retired.project
                             ) as row
                      from acknowledgements a
                      join deliveries d on d.id = a.delivery
                      join messages m on m.id = d.message
                      ~A
                      order by a.at desc, d.id desc
                      limit $1
                    ),
                    stranding_history as (
                      select s.at as at_ts, 'stranded' as source, d.id::text as id,
                             jsonb_build_object(
                               'event', 'stranded',
                               'at', ~A,
                               'delivery', d.id::text,
                               'message', d.message::text,
                               'from', m.sender,
                               'from_project', sl.project,
                               'to', d.recipient,
                               'to_project', rl.project
                             ) as row
                      from strandings s
                      join deliveries d on d.id = s.delivery
                      join messages m on m.id = d.message
                      ~A
                      order by s.at desc, d.id desc
                      limit $1
                    ),
                    registered_history as (
                      select l.registered_at as at_ts, 'launch-registered' as source,
                             l.id as id,
                             jsonb_build_object(
                               'event', 'launch',
                               'at', ~A,
                               'launch', l.id,
                               'project', l.project,
                               'change', 'registered',
                               'harness', l.harness,
                               'confinement', l.confinement
                             ) as row
                      from launches l
                      order by l.registered_at desc, l.id desc
                      limit $1
                    ),
                    retired_history as (
                      select l.retired_at as at_ts, 'launch-retired' as source,
                             l.id as id,
                             jsonb_build_object(
                               'event', 'launch',
                               'at', ~A,
                               'launch', l.id,
                               'project', l.project,
                               'change', 'retired',
                               'harness', l.harness,
                               'confinement', l.confinement
                             ) as row
                      from launches l
                      where l.retired_at is not null
                      order by l.retired_at desc, l.id desc
                      limit $1
                    ),
                    wake_history as (
                      select h.started_at as at_ts, 'wake' as source, h.id::text as id,
                             jsonb_build_object(
                               'event', 'wake',
                               'at', ~A,
                               'launch', h.launch,
                               'project', l.project,
                               'status', 'attempting',
                               'hint', h.id::text
                             ) as row
                      from hints h
                      join launches l on l.id = h.launch
                      order by h.started_at desc, h.id desc
                      limit $1
                    ),
                    wake_result_history as (
                      select h.ended_at as at_ts, 'wake-result' as source,
                             h.id::text as id,
                             jsonb_build_object(
                               'event', 'wake-result',
                               'at', ~A,
                               'launch', h.launch,
                               'project', l.project,
                               'hint', h.id::text,
                               'outcome', h.outcome,
                               'reason', h.reason
                             ) as row
                      from hints h
                      join launches l on l.id = h.launch
                      where h.ended_at is not null
                      order by h.ended_at desc, h.id desc
                      limit $1
                    ),
                    rally_opened_history as (
                      select r.opened_at as at_ts, 'rally-opened' as source, r.id::text as id,
                             jsonb_build_object(
                               'event', 'rally-opened',
                               'at', ~A,
                               ~A
                             ) as row
                      from rallies r
                      order by r.opened_at desc, r.id desc
                      limit $1
                    ),
                    rally_ended_history as (
                      select r.ended_at as at_ts, 'rally-ended' as source, r.id::text as id,
                             jsonb_build_object(
                               'event', case when r.end_reason = 'refused' then 'rally-refused'
                                             else 'rally-ended' end,
                               'at', ~A,
                               ~A,
                               'reason', case when r.end_reason <> 'refused' then r.end_reason end
                             ) as row
                      from rallies r
                      where r.ended_at is not null
                      order by r.ended_at desc, r.id desc
                      limit $1
                    ),
                    merged as (
                      select * from message_history
                      union all select * from ack_history
                      union all select * from stranding_history
                      union all select * from registered_history
                      union all select * from retired_history
                      union all select * from wake_history
                      union all select * from wake_result_history
                      union all select * from rally_opened_history
                      union all select * from rally_ended_history
                    )
                    select newest.row::text
                    from (
                      select * from merged
                      order by at_ts desc, source desc, id desc
                      limit $1
                    ) newest
                    order by newest.at_ts, newest.source, newest.id"
                   (sent-at-sql "m.sent_at")
                   *view-row-joins*
                   (sent-at-sql "a.at")
                   *view-row-joins*
                   (sent-at-sql "s.at")
                   *view-row-joins*
                   (sent-at-sql "l.registered_at")
                   (sent-at-sql "l.retired_at")
                   (sent-at-sql "h.started_at")
                   (sent-at-sql "h.ended_at")
                   (sent-at-sql "r.opened_at") *rally-history-fields*
                   (sent-at-sql "r.ended_at") *rally-history-fields*)
           n)
          collect (history-row row-text))))

;;; Mail. These facts only insert rows, except that a claim replaces the launch's last one.

(defun insert-message (id &key kind sender text quiet follows notice-of rally)
  (pomo:execute "insert into messages (id, kind, sender, text, quiet, follows, notice_of, rally)
                 values ($1, $2, $3, $4, $5, $6, $7, $8)"
                id kind (or sender :null) (or text :null) quiet (or follows :null)
                (or notice-of :null) (or rally :null)))

(defun insert-delivery (id message recipient &optional reply-to)
  (pomo:execute "insert into deliveries (id, message, recipient, reply_to)
                 values ($1, $2, $3, $4)"
                id message recipient (or reply-to :null)))

(defun insert-wake (delivery)
  (pomo:execute "insert into wakes (delivery) values ($1)" delivery))

(defmacro update-rally (assignments rally &rest values)
  "Change the row of the rally RALLY, which must exist. ASSIGNMENTS is a literal piece of SQL, in
which VALUES are $2 and up."
  `(update-one "rallies" ,assignments "id = $1" ,rally ,@values))

(defun reset-hold (rally started-p)
  "Reset the hold of RALLY, as a turn pass does, and at the end of a rally: no notice, no drop, no
refusals or nudges. A hold that STARTED-P begins now."
  (update-rally "hold_started_at = case when $2::boolean then now() end, notice = null,
                 notice_at = null, stop_allowed_at = null, refusals = 0, nudges = 0"
                rally started-p))

(defmacro fact-case (fact &body clauses)
  "Evaluate the clause with the name of FACT. A clause is a fact's name, the keys that it may
have, and the body."
  (let ((name (gensym "NAME")) (values (gensym "VALUES")))
    `(destructuring-bind (,name &rest ,values) ,fact
       (ecase ,name
         ,@(loop for (clause-name keys . body) in clauses
                 collect `(,clause-name (destructuring-bind (&key ,@keys) ,values ,@body)))))))

(defun store-fact (fact)
  "Store one fact that DECIDE returned; its docstring lists them."
  (fact-case fact
    (:launch-registered (launch boot pid-namespace start-ticks
                         run project worktree harness confinement send-cap)
     (pomo:execute "insert into addresses (id) values ($1)" launch)
     (pomo:execute "insert into launches (id, boot, pid_namespace, start_ticks,
                                          run, project, worktree, harness, confinement, send_cap)
                    values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)"
                   launch boot pid-namespace start-ticks
                   run project worktree harness confinement (or send-cap :null)))
    (:run-started (launch run project worktree harness confinement conversation send-cap)
     (declare (ignore conversation))    ; a new run has none
     (update-launch "run = $2, project = $3, worktree = $4, harness = $5, confinement = $6,
                     conversation = null, conversation_at = null, turn = null, turn_at = null,
                     sends = 0, send_cap = $7"
                    launch run project worktree harness confinement (or send-cap :null))
     (end-claims launch))
    (:conversation-changed (launch conversation)
     (update-launch "conversation = $2, conversation_at = now()" launch conversation)
     (end-claims launch))
    (:launch-retired (launch evidence)
     (declare (ignore evidence))        ; only the log keeps it
     (update-launch "retired_at = now()" launch))
    (:message-sent (launch message kind text quiet follows delivery recipient
                    reply-to wake rally)
     (insert-message message :kind kind :sender launch :text text :quiet quiet :follows follows
                             :rally rally)
     (insert-delivery delivery message recipient reply-to)
     (when wake (insert-wake delivery)))
    (:delivery-acknowledged (launch delivery)
     (declare (ignore launch))
     (pomo:execute "insert into acknowledgements (delivery) values ($1)" delivery))
    (:claim-set (launch conversation (role nil role-p) (refs nil refs-p) (summary nil summary-p))
     ;; A key that is absent keeps the old value, and NIL clears it.
     (pomo:execute "insert into claims (launch, conversation, role, refs, summary)
                    values ($1, $2, $3, $4, $5)
                    on conflict (launch) do update
                      set conversation = excluded.conversation,
                          role = case when $6 then excluded.role else claims.role end,
                          refs = case when $7 then excluded.refs else claims.refs end,
                          summary = case when $8 then excluded.summary else claims.summary end,
                          claimed_at = excluded.claimed_at"
                   launch conversation (or role :null) (coerce refs 'simple-vector)
                   (or summary :null) role-p refs-p summary-p))
    (:delivery-stranded (launch delivery)
     (declare (ignore launch))
     (pomo:execute "insert into strandings (delivery) values ($1)" delivery))
    (:notice-sent (launch message notice-of delivery recipient wake)
     (declare (ignore launch))          ; a notice is from postal
     (insert-message message :kind "stranded-notice" :notice-of notice-of)
     (insert-delivery delivery message recipient)
     (when wake (insert-wake delivery)))
    (:request-recorded (launch request type content result)
     (pomo:execute "insert into requests (address, id, type, content, result)
                    values ($1, $2, $3, $4, $5)"
                   launch request type content result))
    (:cap-set (launch cap)
     (update-launch "cap_override = $2" launch (or cap :null)))
    (:hint-started (launch hint deliveries)
     (pomo:execute "insert into hints (id, launch) values ($1, $2)" hint launch)
     (update-wakes "status = 'attempting', attempts = attempts + 1, hint = $2"
                   deliveries hint))
    (:hint-ended (launch hint outcome reason)
     (update-one "hints" "outcome = $3, ended_at = now(), reason = $4"
                 "id = $1 and launch = $2 and outcome is null"
                 hint launch (string-downcase outcome) (or reason :null)))
    (:wakes-changed (launch status deliveries)
     (declare (ignore launch))
     (update-wakes "status = $2" deliveries (string-downcase status)))
    (:mail-seen (launch deliveries)
     (declare (ignore launch))
     (update-wakes "seen_at = coalesce(seen_at, now())" deliveries))
    (:turn-started (launch turn)
     (update-launch "turn = $2, turn_at = now(), sends = 0" launch turn))
    (:send-counted (launch sends)
     (update-launch "sends = $2" launch sends))
    (:rally-opened (rally state referee reference worktree project round-limit holder parties)
     ;; An open with a holder, one without a referee, starts its first hold at once.
     (pomo:execute "insert into rallies (id, state, referee, reference, worktree, project,
                                         round_limit, holder, hold_started_at, notice_at)
                    values ($1, $2, $3, $4, $5, $6, $7, $8,
                            case when $8::text is null then null else now() end,
                            case when $8::text is null then null else now() end)"
                   rally (string-downcase state) (or referee :null) (or reference :null)
                   (or worktree :null) project round-limit (or holder :null))
     (dolist (party parties)
       (destructuring-bind (&key launch opener label) party
         (pomo:execute "insert into rally_parties (rally, launch, opener, label)
                        values ($1, $2, $3, $4)"
                       rally launch (and opener t) (or label :null)))))
    (:rally-bound (rally holder)
     (update-rally "state = 'open', holder = $2, hold_started_at = now(), notice = null,
                    notice_at = now(), stop_allowed_at = null, refusals = 0, nudges = 0"
                   rally holder))
    (:turn-passed (rally holder passes from)
     (declare (ignore from))            ; the old holder is only for the event
     (update-rally "holder = $2, passes = $3" rally holder passes)
     (reset-hold rally t))
    (:rally-noticed (rally delivery)
     (update-rally "notice = $2, notice_at = now()" rally delivery))
    (:rally-nudged (rally nudges)
     (update-rally "nudges = $2" rally nudges))
    (:rally-state-changed (rally state)
     (update-rally "state = $2" rally (string-downcase state)))
    (:rally-ended (rally reason refusal passes)
     (update-rally "state = 'ended', ended_at = now(), end_reason = $2, refusal = $3,
                    passes = $4, holder = null"
                   rally (string-downcase reason) (if refusal (string-downcase refusal) :null)
                   passes)
     (reset-hold rally nil)
     (pomo:execute "update rally_parties set live = false where rally = $1" rally))
    (:referee-asked (rally generation)
     (update-rally "asked_generation = $2, ask_again = false" rally generation))
    (:referee-again (rally)
     (update-rally "ask_again = true" rally))
    (:referee-answered (rally generation)
     (update-rally "answered_generation = $2, answered_at = now(), faults = 0, fault = null"
                   rally generation))
    (:referee-faulted (rally generation code)
     (update-rally "answered_generation = $2, answered_at = now(), faults = faults + 1, fault = $3"
                   rally generation code))
    (:stop-attempted (rally launch attempt hold generation)
     (pomo:execute "insert into stop_attempts (id, launch, rally, hold, generation)
                    values ($1, $2, $3, $4, $5)"
                   attempt launch rally hold (or generation :null)))
    (:stop-resolved (launch attempt outcome)
     (update-one "stop_attempts" "outcome = $3" "launch = $1 and id = $2"
                 launch attempt (string-downcase outcome)))
    (:stop-refused (rally refusals)
     (update-rally "refusals = $2" rally refusals))
    (:stop-allowed (rally)
     (update-rally "stop_allowed_at = now()" rally))
    (:rally-paused (rally delivery)
     (declare (ignore delivery))        ; it names the notice that `see` settles, in other facts
     (update-rally "state = 'paused'" rally))
    (:party-acted (rally launch)
     (update-one "rally_parties" "last_act_at = now()" "rally = $1 and launch = $2" rally launch))))

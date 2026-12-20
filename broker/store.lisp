;;;; The store: one locked connection to a database, its migrations, and its launches.
;;;; A store is a Postmodern connection that holds the database's advisory lock.

(defpackage #:postal-broker/store
  (:use #:cl)
  (:import-from #:postal-broker/core/launch-id #:launch-id-text)
  (:import-from #:postal-broker/core/decide #:make-stored-launch)
  (:export #:connect #:open-store #:close-store #:usable-p #:database-in-use
           #:migrate #:newer-database
           #:with-store-transaction #:live-launches #:read-launch #:store-fact))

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
  "Evaluate BODY in a transaction on STORE. READ-LAUNCH and STORE-FACT belong inside: this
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

(defun live-launches ()
  "The text of the ID of each launch that has not retired, in order."
  (pomo:query "select id from launches where retired_at is null order by id" :column))

(defun read-launch (launch-id)
  "The STORED-LAUNCH of LAUNCH-ID, or NIL when it has no row."
  (let ((row (pomo:query "select boot, pid_namespace, start_ticks, run, conversation,
                                 retired_at is not null
                          from launches where id = $1"
                         (launch-id-text launch-id) :row)))
    (when row
      (destructuring-bind (boot pid-namespace start-ticks run conversation retired-p) row
        (make-stored-launch :boot boot
                            :pid-namespace pid-namespace
                            :start-ticks start-ticks
                            :run run
                            :conversation (if (eq conversation :null) nil conversation)
                            :retired-p retired-p)))))

(defmacro update-launch (assignments launch &rest values)
  "Change the row of LAUNCH, which must exist and not have retired. ASSIGNMENTS is a
literal piece of SQL, in which VALUES are $2 and up."
  `(unless (= 1 (pomo:execute ,(format nil "update launches set ~A
                                            where id = $1 and retired_at is null"
                                       assignments)
                              ,launch ,@values))
     (error "No live launch ~A is stored." ,launch)))

(defun end-claims (launch)
  "Claims end with the conversation and with the run."
  (pomo:execute "delete from claims where launch = $1" launch))

;;; Mail. These facts only insert rows, except that a claim replaces the launch's last one.

(defun insert-message (id &key kind sender text quiet follows notice-of)
  (pomo:execute "insert into messages (id, kind, sender, text, quiet, follows, notice_of)
                 values ($1, $2, $3, $4, $5, $6, $7)"
                id kind (or sender :null) (or text :null) quiet (or follows :null)
                (or notice-of :null)))

(defun insert-delivery (id message recipient)
  (pomo:execute "insert into deliveries (id, message, recipient) values ($1, $2, $3)"
                id message recipient))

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
                         run project worktree harness confinement)
     (pomo:execute "insert into launches (id, boot, pid_namespace, start_ticks,
                                          run, project, worktree, harness, confinement)
                    values ($1, $2, $3, $4, $5, $6, $7, $8, $9)"
                   launch boot pid-namespace start-ticks
                   run project worktree harness confinement))
    (:run-started (launch run project worktree harness confinement conversation)
     (declare (ignore conversation))    ; a new run has none
     (update-launch "run = $2, project = $3, worktree = $4, harness = $5, confinement = $6,
                     conversation = null, conversation_at = null"
                    launch run project worktree harness confinement)
     (end-claims launch))
    (:conversation-changed (launch conversation)
     (update-launch "conversation = $2, conversation_at = now()" launch conversation)
     (end-claims launch))
    (:launch-retired (launch evidence)
     (declare (ignore evidence))        ; only the log keeps it
     (update-launch "retired_at = now()" launch))
    (:message-sent (launch message kind text quiet follows delivery recipient)
     (insert-message message :kind kind :sender launch :text text :quiet quiet :follows follows)
     (insert-delivery delivery message recipient))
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
    (:notice-sent (launch message notice-of delivery recipient)
     (declare (ignore launch))          ; a notice is from postal
     (insert-message message :kind "stranded-notice" :notice-of notice-of)
     (insert-delivery delivery message recipient))
    (:request-recorded (launch request type content result)
     (pomo:execute "insert into requests (launch, id, type, content, result)
                    values ($1, $2, $3, $4, $5)"
                   launch request type content result))))

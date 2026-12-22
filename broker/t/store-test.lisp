(in-package #:postal-broker/tests)
(in-suite :broker)

;;; Facts, as DECIDE returns them.

(defparameter *launch-id* (parse-launch-id "postal.2@1707857-1797296380" "/tmp/x"))
(defparameter *other-launch-id* (parse-launch-id "postal.3@4242-1797296380" "/tmp/x"))

(defparameter *registered*
  '(:launch-registered
    :launch "postal.2@1707857-1797296380"
    :boot "c1d7e0a4-3b52-4f0e-8a86-2f4f0b7d9e11"
    :pid-namespace 4026531836
    :start-ticks 48211734
    :run "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e"
    :project "postal"
    :worktree "/home/david/dev/postal"
    :harness "claude"
    :confinement "jailed"))

(defparameter *other-registered*
  '(:launch-registered
    :launch "postal.3@4242-1797296380"
    :boot "00000000-0000-4000-8000-000000000001"
    :pid-namespace 4026531837
    :start-ticks 9223372036854775807
    :run "11111111-1111-4111-8111-111111111111"
    :project "third"
    :worktree "/tmp/third"
    :harness "pi"
    :confinement "unjailed"))

(defparameter *run-started*
  '(:run-started
    :launch "postal.2@1707857-1797296380"
    :run "22222222-2222-4222-8222-222222222222"
    :project "other"
    :worktree "/tmp/other"
    :harness "codex"
    :confinement "unjailed"
    :conversation nil))

(defparameter *conversation-changed*
  '(:conversation-changed
    :launch "postal.2@1707857-1797296380"
    :conversation "0199c1f2-4a5b-7c6d-8e9f-0a1b2c3d4e5f"))

(defparameter *conversation-changed-again*
  '(:conversation-changed
    :launch "postal.2@1707857-1797296380"
    :conversation "false, NULL, 'né' \\ \"$1\""))

(defparameter *launch-retired*
  '(:launch-retired
    :launch "postal.2@1707857-1797296380"
    :evidence :process-ended))

(defun store-facts (store &rest facts)
  "Store each of FACTS in a transaction of its own, so that their times differ."
  (dolist (fact facts)
    (with-store-transaction (store)
      (store-fact fact))))

;;; Rows, read with SQL of the tests' own

(defun row (launch-id)
  "Every column of the launch's row, as a plist. Times are text."
  (loop for (key value) on (pomo:query "select id as launch, boot, pid_namespace, start_ticks,
                                               run, project, worktree, harness, confinement,
                                               conversation, conversation_at::text,
                                               registered_at::text, retired_at::text,
                                               turn, sends, send_cap, cap_override
                                        from launches where id = $1"
                                       (launch-id-text launch-id) :plist)
          by #'cddr
        collect key
        collect (if (eq value :null) nil value)))

(defun column (launch-id name)
  (getf (row launch-id) name))

(defun shows-p (row &rest facts)
  "True when ROW has every value that FACTS, a list of plists with the latest first, carry."
  (let ((expected (apply #'append facts)))
    (loop for (key) on expected by #'cddr
          always (equal (getf expected key) (getf row key :missing)))))

(defun stored-values (launch-id)
  "What READ-LAUNCH returns, with the names of the row's columns."
  (let ((stored (read-launch launch-id)))
    (list :boot (stored-launch-boot stored)
          :pid-namespace (stored-launch-pid-namespace stored)
          :start-ticks (stored-launch-start-ticks stored)
          :run (stored-launch-run stored)
          :conversation (stored-launch-conversation stored)
          :turn (stored-launch-turn stored)
          :sends (stored-launch-sends stored)
          :send-cap (stored-launch-send-cap stored))))

;;; Migrations

(defun write-migration (directory name sql)
  (with-open-file (stream (format nil "~A/~A" directory name)
                          :direction :output :if-exists :supersede)
    (write-string sql stream)))

(defun copy-real-migrations (directory &rest names)
  "Write copies of the real migration files NAMES into DIRECTORY."
  (dolist (name names)
    (write-migration directory name
                     (uiop:read-file-string
                      (asdf:system-relative-pathname
                       "postal-broker" (format nil "migrations/~A" name))))))

(defmacro with-migrations ((directory &rest files) &body body)
  "Evaluate BODY with DIRECTORY bound to a new directory that holds FILES, each a list of
a name and SQL."
  `(with-temporary-directory (,directory)
     (loop for (name sql) in (list ,@files)
           do (write-migration ,directory name sql))
     ,@body))

(defparameter *migration-numbers* '(1 2 3 4 5 6)
  "The numbers of the broker's own migrations.")

(defun recorded-migrations ()
  "The recorded numbers, in order, or NIL when nothing was ever recorded."
  (and (pomo:table-exists-p "schema_migrations")
       (pomo:query "select number from schema_migrations order by number" :column)))

(test migrating-twice-changes-nothing
  (with-test-database (store)
    (store-facts store *registered*)
    (let ((numbers (recorded-migrations))
          (row (row *launch-id*)))
      (is (equal 1 (first numbers)))
      (migrate store (asdf:system-relative-pathname "postal-broker" "migrations/"))
      (is (equal numbers (recorded-migrations)))
      (is (equal row (row *launch-id*))))))

(test a-failed-migration-leaves-nothing
  (with-empty-database (name)
    (with-migrations (directory '("0001-first.sql" "create table first ();")
                                '("0002-second.sql" "create table second (); create nonsense;"))
      (signals cl-postgres:database-error
        (open-store (connection-arguments name) directory))
      (with-connection (name)
        (is (pomo:table-exists-p "first"))
        (is (not (pomo:table-exists-p "second")))
        (is (equal '(1) (recorded-migrations))))
      (write-migration directory "0002-second.sql" "create table second (); create table third ();")
      (with-open-store (store name directory)
        (is (pomo:table-exists-p "second"))
        (is (pomo:table-exists-p "third"))
        (is (equal '(1 2) (recorded-migrations)))))))

(test a-migration-that-cannot-be-recorded-leaves-nothing
  (with-empty-database (name)
    (with-migrations (directory '("0001-first.sql" "create table first ();
                                                    insert into schema_migrations values (1);"))
      (with-connection (name)
        (signals cl-postgres-error:unique-violation (migrate pomo:*database* directory))
        (is (not (pomo:table-exists-p "first")))
        (is (null (recorded-migrations)))))))

(test a-newer-database-is-refused
  (with-empty-database (name)
    (with-migrations (newer '("0003-third.sql" "create table third ();"))
      (with-open-store (store name newer)
        (with-migrations (older '("0001-first.sql" "create table first ();"))
          (signals newer-database (migrate store older)))
        (is (not (pomo:table-exists-p "first")))
        (is (equal '(3) (recorded-migrations)))))))

(test migration-files-have-a-number-of-their-own
  (with-empty-database (name)
    (dolist (bad '("1-bad.sql" "00002-bad.sql" "0002.sql" "0002-.sql" "bad.sql" "0001-bad.sql"))
      (with-migrations (directory '("0001-good.sql" "create table good ();")
                                  (list bad "create table bad ();"))
        (with-connection (name)
          (signals error (migrate pomo:*database* directory))
          (is (null (recorded-migrations)) "~A was applied" bad))))))

(test migrations-run-in-order
  (with-empty-database (name)
    (with-migrations (directory '("0010-c.sql" "alter table b rename to c;")
                                '("0002-b.sql" "alter table a rename to b;")
                                '("0001-a.sql" "create table a ();")
                                '("README" "no migration"))
      (with-open-store (store name directory)
        (is (equal '(1 2 10) (recorded-migrations)))
        (is (pomo:table-exists-p "c"))))))

;;; The lock

(test one-broker-for-each-database
  (with-empty-database (name)
    (with-open-store (store name)
      (signals database-in-use (open-store (connection-arguments name)))
      (with-test-database ()
        (pass "Another database has a lock of its own.")))
    (with-open-store (store name)
      (pass "Closing the first store freed the lock."))))

(test a-locked-database-is-not-migrated
  (with-empty-database (name)
    (with-migrations (none)
      (with-open-store (holder name none)
        (signals database-in-use (open-store (connection-arguments name)))
        (is (not (pomo:table-exists-p "launches")))))))

(test a-store-that-fails-to-open-frees-the-lock
  (with-empty-database (name)
    (with-migrations (directory '("0001-bad.sql" "create nonsense;"))
      (signals cl-postgres:database-error
        (open-store (connection-arguments name) directory)))
    (with-open-store (store name)
      (is (pomo:table-exists-p "launches")))))

;;; Facts

(test the-launches-table-has-its-constraints
  (with-test-database (store)
    (store-facts store *registered*)
    (dolist (bad '("confinement = 'partly'" "conversation = 'no time'" "conversation_at = now()"
                   "registered_at = null" "boot = 'no uuid'" "run = 'no uuid'"))
      (signals cl-postgres:database-error
        (pomo:execute (format nil "update launches set ~A" bad))))))

(test each-fact-is-read-back
  (with-test-database (store)
    (is (null (read-launch *launch-id*)))
    (store-facts store *registered* *other-registered*)
    (let ((other-row (row *other-launch-id*))
          (no-conversation '(:conversation nil :conversation-at nil :retired-at nil)))
      (flet ((shows (&rest facts)
               (is (apply #'shows-p (row *launch-id*) facts))
               (is (apply #'shows-p (append (stored-values *launch-id*) (row *launch-id*)) facts))
               (is (equal other-row (row *other-launch-id*)))
               (is (shows-p other-row (stored-values *other-launch-id*)))))
        (shows (rest *registered*) no-conversation)
        (is (shows-p other-row (rest *other-registered*) no-conversation))
        (store-facts store *conversation-changed*)
        (shows (rest *conversation-changed*) (rest *registered*))
        (store-facts store *run-started*)
        (shows (rest *run-started*) no-conversation (rest *registered*))
        (store-facts store *conversation-changed-again*)
        (shows (rest *conversation-changed-again*) (rest *run-started*) (rest *registered*))
        (is (not (stored-launch-retired-p (read-launch *launch-id*))))
        (store-facts store *launch-retired*)
        (shows (rest *conversation-changed-again*) (rest *run-started*) (rest *registered*))
        (is (stored-launch-retired-p (read-launch *launch-id*)))
        (is (not (stored-launch-retired-p (read-launch *other-launch-id*))))))))

(test a-new-run-keeps-the-first-registration-time
  (with-test-database (store)
    (store-facts store *registered* *conversation-changed*)
    (let ((registered-at (column *launch-id* :registered-at)))
      (is (stringp registered-at))
      (store-facts store *run-started*)
      (is (equal registered-at (column *launch-id* :registered-at)))
      (is (null (column *launch-id* :conversation)))
      (is (null (column *launch-id* :conversation-at))))))

(test conversation-at-is-the-time-of-the-last-change
  (with-test-database (store)
    (store-facts store *registered* *conversation-changed*)
    (let ((first-change (column *launch-id* :conversation-at)))
      (is (stringp first-change))
      (store-facts store *conversation-changed-again*)
      (is (string/= first-change (column *launch-id* :conversation-at))))))

(test a-retired-launch-keeps-its-row
  (with-test-database (store)
    (store-facts store *registered* *conversation-changed*)
    (let ((before (row *launch-id*)))
      (store-facts store *launch-retired*)
      (let ((retired (row *launch-id*)))
        (is (stringp (getf retired :retired-at)))
        (is (shows-p retired (list :retired-at (getf retired :retired-at)) before))
        (dolist (fact (list *registered* *run-started* *conversation-changed-again*
                            *launch-retired*
                            '(:turn-started :launch "postal.2@1707857-1797296380" :turn "t")
                            '(:send-counted :launch "postal.2@1707857-1797296380" :sends 3)))
          (signals error (store-facts store fact))
          (is (equal retired (row *launch-id*))))))))

(test a-fact-needs-its-launch
  (with-test-database (store)
    (dolist (fact (list *run-started* *conversation-changed* *launch-retired*
                        '(:turn-started :launch "postal.2@1707857-1797296380" :turn "t")
                        '(:send-counted :launch "postal.2@1707857-1797296380" :sends 3)
                        '(:no-such-fact)))
      (signals error (store-facts store fact)))))

;;; Transactions

(test another-thread-can-use-the-store
  (with-test-database (store)
    (is (equal (getf (rest *registered*) :run)
               (sb-thread:join-thread
                (sb-thread:make-thread
                 (lambda ()
                   (handler-case
                       (with-store-transaction (store)
                         (store-fact *registered*)
                         (stored-launch-run (read-launch *launch-id*)))
                     (error (condition) condition)))))))))

(test an-error-rolls-the-transaction-back
  (with-test-database (store)
    (signals simple-error
      (with-store-transaction (store)
        (store-fact *registered*)
        (is (stored-launch-run (read-launch *launch-id*)))
        (error "The broker failed before the commit.")))
    (is (null (read-launch *launch-id*)))))

(test live-launches-have-not-retired
  (with-test-database (store)
    (is (null (live-launches)))
    (store-facts store *other-registered* *registered*)
    (is (equal (mapcar #'launch-id-text (list *launch-id* *other-launch-id*)) (live-launches)))
    (store-facts store *launch-retired*)
    (is (equal (list (launch-id-text *other-launch-id*)) (live-launches)))))

(defun backend ()
  "The number of the server's process for the current connection."
  (pomo:query "select pg_backend_pid()" :single))

(defun end-backend (backend)
  "End that process from another connection, and wait until it has gone. Any thread may do it."
  (with-admin-connection ()
    (unless (pomo:query "select pg_terminate_backend($1, 5000)" backend :single)
      (error "The server's process ~D has not ended." backend))))

(test a-store-knows-whether-it-is-usable
  (with-test-database (store)
    (let ((pomo:*database* nil))
      (is (usable-p store)))
    (pomo:execute "begin")
    (signals cl-postgres:database-error (pomo:execute "nonsense"))
    (is (not (usable-p store)) "in a failed transaction")
    (pomo:execute "rollback")
    (is (usable-p store))
    (end-backend (backend))
    (is (not (usable-p store)) "lost")))

;;; The mailbox: migration 0002

(defparameter *launch-text* (launch-id-text *launch-id*))
(defparameter *other-launch-text* (launch-id-text *other-launch-id*))

(defparameter *awkward-string*
  (format nil "né ~C \"double\" 'single' \\ back~%slash, comma {brace} NULL~C~C~C~C"
          (code-char #x1F600) (code-char 1) (code-char 13) (code-char 27) #\Tab)
  "Multibyte, quotes, a backslash, a newline, control characters, a comma, braces and NULL.")

(defparameter *mailbox-tables*
  '("messages" "deliveries" "acknowledgements" "strandings" "claims" "requests"))

(defun test-uuid (number)
  "A UUID, as text, that only NUMBER tells from the others."
  (format nil "00000000-0000-4000-8000-~12,'0D" number))

(defun insert-message (id &key (kind "message") (sender *launch-text*) (text "hello")
                            (follows :null) (notice-of :null) (quiet nil) (rally :null))
  "Insert a row of messages with SQL of the test's own. The defaults make a valid message;
:null leaves a column empty. RALLY needs the schema of 0006."
  (if (eq rally :null)
      (pomo:execute "insert into messages (id, kind, sender, text, follows, notice_of, quiet)
                     values ($1, $2, $3, $4, $5, $6, $7)"
                    id kind sender text follows notice-of quiet)
      (pomo:execute "insert into messages (id, kind, sender, text, follows, notice_of, quiet, rally)
                     values ($1, $2, $3, $4, $5, $6, $7, $8)"
                    id kind sender text follows notice-of quiet rally)))

(defun insert-notice (id notice-of &key (sender :null) (text :null))
  "Insert a valid notice of the message NOTICE-OF, unless a key makes it another kind of row."
  (insert-message id :kind "stranded-notice" :sender sender :text text :notice-of notice-of))

(defun insert-delivery (id message recipient)
  (pomo:execute "insert into deliveries (id, message, recipient) values ($1, $2, $3)"
                id message recipient))

(defun insert-launch-before-0003 (registered)
  "Insert the launch of the fact REGISTERED with SQL of the test's own, without the columns of 0003."
  (destructuring-bind (&key launch boot pid-namespace start-ticks
                         run project worktree harness confinement)
      (rest registered)
    (pomo:execute "insert into launches (id, boot, pid_namespace, start_ticks,
                                         run, project, worktree, harness, confinement)
                   values ($1, $2, $3, $4, $5, $6, $7, $8, $9)"
                  launch boot pid-namespace start-ticks run project worktree harness confinement)))

(defun insert-request (launch id &key (type "send") (content "{}") (result "{}")
                                        (column "address"))
  "Insert a row of requests. CONTENT and RESULT are JSON text, or :null. COLUMN is ADDRESS on
the current schema, and LAUNCH on an old one."
  (pomo:execute (format nil "insert into requests (~A, id, type, content, result)
                           values ($1, $2, $3, $4::text::jsonb, $5::text::jsonb)"
                        column)
                launch id type content result))

(defmacro each-rejected (condition &body forms)
  "Check that each of FORMS signals CONDITION, so that a failure shows which one did not."
  `(progn ,@(loop for form in forms collect `(signals ,condition ,form))))

(defun pending-delivery-ids ()
  "The IDs of the deliveries that the view shows, in order."
  (pomo:query "select id::text from pending_deliveries order by id" :column))

(defun mailbox-counts ()
  "The number of rows in each of *MAILBOX-TABLES*."
  (loop for table in *mailbox-tables*
        collect (pomo:query (format nil "select count(*) from ~A" table) :single)))

(defmacro query-row (sql &rest parameters)
  "The first row of SQL as a plist, with NIL for null, or NIL for no row."
  `(loop for (key value) on (pomo:query ,sql ,@parameters :plist) by #'cddr
         collect key
         collect (if (eq value :null) nil value)))

(defun recent-p (table column key-column key)
  "Whether the time in COLUMN of the row of TABLE with KEY is of the last minute: set by the
database, not by the broker."
  (pomo:query (format nil "select ~A > now() - interval '1 minute' and ~A <= now()
                           from ~A where ~A = $1"
                      column column table key-column)
              key :single))

(defun launch-row-before-0003 (launch)
  "Every column of the launch's row before migration 0003, as a plist. Times are text."
  (query-row "select id as launch, boot, pid_namespace, start_ticks, run, project,
                     worktree, harness, confinement, conversation,
                     conversation_at::text, registered_at::text, retired_at::text
              from launches where id = $1"
             launch))

(defun delivery-reply-to (delivery)
  "The reply_to of the delivery, as text, or NIL."
  (getf (query-row "select reply_to::text from deliveries where id = $1" delivery)
        :reply-to))

(defun wake-row (delivery)
  "Every column of the wake's row, as a plist. Times are text."
  (query-row "select delivery::text, status, attempts, hint::text, seen_at::text
              from wakes where delivery = $1"
             delivery))

(defun wake-rows ()
  "All wake rows, in delivery order."
  (pomo:query "select delivery::text, status, attempts, hint::text, seen_at::text
               from wakes order by delivery"))

(defun hint-row (id)
  "Every column of the hint's row, as a plist. Times are text."
  (query-row "select id::text, number, launch, started_at::text, outcome,
                     ended_at::text, reason
              from hints where id = $1"
             id))

(defun hint-rows ()
  "All hint rows, in number order."
  (pomo:query "select id::text, number, launch, started_at::text, outcome,
                      ended_at::text, reason
               from hints order by number"))

(test the-mailbox-migration-creates-its-tables-view-and-index
  (with-test-database (store)
    (is (equal *migration-numbers* (recorded-migrations)))
    (dolist (table *mailbox-tables*)
      (is (pomo:table-exists-p table) "~A is missing" table))
    (is (equal '("pending_deliveries")
               (pomo:query "select viewname from pg_views where schemaname = 'public'" :column)))
    (is (= 1 (pomo:query "select count(*) from pg_indexes
                          where tablename = 'deliveries' and indexdef like '%(recipient)%'"
                         :single)))))

;; The planner scans a table this small, index or not, so scans are priced out.
(test deliveries-are-looked-up-by-message-through-an-index
  (with-test-database (store)
    (with-store-transaction (store)
      (pomo:execute "set local enable_seqscan = off")
      (let ((plan (pomo:query (format nil "explain select recipient from deliveries
                                           where message = '~A'"
                                      (test-uuid 1))
                              :column)))
        (is (search "deliveries_by_message" (format nil "~{~A~%~}" plan))
            "the plan is ~{~A~%~}" plan)))))

(test the-pending-view-shows-a-delivery-until-it-is-acknowledged-or-stranded
  (with-test-database (store)
    (store-facts store *registered* *other-registered*)
    (insert-message (test-uuid 1))
    (insert-message (test-uuid 2))
    (insert-delivery (test-uuid 11) (test-uuid 1) *other-launch-text*)
    (insert-delivery (test-uuid 12) (test-uuid 1) *other-launch-text*)
    (insert-delivery (test-uuid 13) (test-uuid 1) *launch-text*)
    (insert-delivery (test-uuid 14) (test-uuid 2) *other-launch-text*)
    (flet ((pending (&rest numbers)
             (is (equal (mapcar #'test-uuid numbers) (pending-delivery-ids)))))
      (pending 11 12 13 14)
      (is (equal (list (test-uuid 1) *launch-text*)
                 (pomo:query "select message::text, recipient from pending_deliveries
                              where id = $1"
                             (test-uuid 13) :row)))
      (pomo:execute "insert into acknowledgements (delivery) values ($1)" (test-uuid 11))
      (pending 12 13 14)
      (pomo:execute "insert into strandings (delivery) values ($1)" (test-uuid 12))
      (pending 13 14))))

(test the-mailbox-tables-accept-valid-rows-and-refuse-each-broken-one
  (with-test-database (store)
    (store-facts store *registered* *other-registered*)
    (let ((missing-launch "postal.9@1-1"))
      ;; Valid rows of both kinds, and one of every other table
      (insert-message (test-uuid 1))
      (insert-message (test-uuid 2) :follows (test-uuid 1) :quiet t)
      (insert-notice (test-uuid 3) (test-uuid 1))
      (dolist (number '(11 12 13))
        (insert-delivery (test-uuid number) (test-uuid 1) *other-launch-text*))
      (pomo:execute "insert into acknowledgements (delivery) values ($1)" (test-uuid 11))
      (pomo:execute "insert into strandings (delivery) values ($1)" (test-uuid 12))
      (pomo:execute "insert into claims (launch, conversation) values ($1, 'c')" *launch-text*)
      (insert-request *launch-text* (test-uuid 21))
      (insert-request *other-launch-text* (test-uuid 21))
      (is (equal '(3 3 1 1 1 2) (mailbox-counts)))
      ;; The kind alone cannot be broken: the check of both kinds refuses it too.
      (each-rejected cl-postgres-error:check-violation
        (insert-message (test-uuid 9) :kind "reminder"))
      ;; Each clause of the check on messages
      (each-rejected cl-postgres-error:check-violation
        (insert-message (test-uuid 9) :sender :null)
        (insert-message (test-uuid 9) :text :null)
        (insert-message (test-uuid 9) :notice-of (test-uuid 1))
        (insert-notice (test-uuid 9) (test-uuid 1) :sender *launch-text*)
        (insert-notice (test-uuid 9) (test-uuid 1) :text "words")
        (insert-message (test-uuid 9) :kind "stranded-notice" :sender :null :text :null))
      (each-rejected cl-postgres-error:foreign-key-violation
        (insert-message (test-uuid 9) :sender missing-launch)
        (insert-message (test-uuid 9) :follows (test-uuid 99))
        (insert-notice (test-uuid 9) (test-uuid 99))
        (insert-delivery (test-uuid 19) (test-uuid 99) *other-launch-text*)
        (insert-delivery (test-uuid 19) (test-uuid 1) missing-launch)
        (pomo:execute "insert into acknowledgements (delivery) values ($1)" (test-uuid 99))
        (pomo:execute "insert into strandings (delivery) values ($1)" (test-uuid 99))
        (pomo:execute "insert into claims (launch, conversation) values ($1, 'c')" missing-launch)
        (insert-request missing-launch (test-uuid 22)))
      (each-rejected cl-postgres-error:unique-violation
        (insert-message (test-uuid 1))
        (insert-delivery (test-uuid 11) (test-uuid 1) *other-launch-text*)
        (pomo:execute "insert into acknowledgements (delivery) values ($1)" (test-uuid 11))
        (pomo:execute "insert into strandings (delivery) values ($1)" (test-uuid 12))
        (pomo:execute "insert into claims (launch, conversation) values ($1, 'd')" *launch-text*)
        (insert-request *launch-text* (test-uuid 21)))
      (each-rejected cl-postgres-error:not-null-violation
        (insert-message :null)
        (insert-message (test-uuid 9) :kind :null)
        (insert-message (test-uuid 9) :quiet :null)
        (pomo:execute "insert into messages (id, kind, sender, text, sent_at)
                       values ($1, 'message', $2, 'hello', null)"
                      (test-uuid 9) *launch-text*)
        (insert-delivery (test-uuid 19) :null *other-launch-text*)
        (insert-delivery (test-uuid 19) (test-uuid 1) :null)
        (pomo:execute "insert into acknowledgements (delivery, at) values ($1, null)"
                      (test-uuid 13))
        (pomo:execute "insert into strandings (delivery, at) values ($1, null)" (test-uuid 13))
        (pomo:execute "insert into claims (launch, conversation) values ($1, null)"
                      *other-launch-text*)
        (pomo:execute "insert into claims (launch, conversation, refs) values ($1, 'c', null)"
                      *other-launch-text*)
        (insert-request *other-launch-text* (test-uuid 22) :type :null)
        (insert-request *other-launch-text* (test-uuid 22) :content :null)
        (insert-request *other-launch-text* (test-uuid 22) :result :null))
      (is (equal '(3 3 1 1 1 2) (mailbox-counts)) "a refused row was kept"))))

(test a-database-at-0001-gains-the-mailbox-and-an-older-broker-refuses-it
  (with-empty-database (name)
    (with-temporary-directory (first-only)
      (copy-real-migrations first-only "0001-launches.sql")
      (let (before)
        (with-open-store (store name first-only)
          (insert-launch-before-0003 *registered*)
          (setf before (launch-row-before-0003 *launch-text*))
          (is (not (pomo:table-exists-p "messages"))))
        (with-open-store (store name)
          (is (equal *migration-numbers* (recorded-migrations)))
          (is (equal (append before (list :turn nil :sends 0 :send-cap nil :cap-override nil))
                     (row *launch-id*)))
          (dolist (table *mailbox-tables*)
            (is (pomo:table-exists-p table) "~A is missing" table))))
      (signals newer-database (open-store (connection-arguments name) first-only)))))

(test a-database-at-0002-gains-wakes-and-keeps-its-mail
  (with-empty-database (name)
    (with-temporary-directory (at-0002)
      (copy-real-migrations at-0002 "0001-launches.sql" "0002-mailbox.sql")
      (let (pending-before launches-before)
        (with-open-store (store name at-0002)
          (with-store-transaction (store)
            (mapc #'insert-launch-before-0003 (list *registered* *other-registered*))
            (insert-message (test-uuid 1))
            (insert-delivery (test-uuid 11) (test-uuid 1) *other-launch-text*)
            (insert-message (test-uuid 2) :sender *other-launch-text* :text "reply")
            (insert-delivery (test-uuid 12) (test-uuid 2) *launch-text*)
            (insert-request *other-launch-text* (test-uuid 22) :type "reply"
                            :content (format nil "{\"delivery\":\"~A\"}" (test-uuid 11))
                            :result (format nil "{\"message\":\"~A\"}" (test-uuid 2))
                            :column "launch")
            (insert-message (test-uuid 3) :sender *other-launch-text* :text "reply again")
            (insert-delivery (test-uuid 13) (test-uuid 3) *launch-text*)
            (insert-request *other-launch-text* (test-uuid 23) :type "reply"
                            :content (format nil "{\"delivery\":\"~A\"}" (test-uuid 11))
                            :result (format nil "{\"message\":\"~A\"}" (test-uuid 3))
                            :column "launch")
            (pomo:execute "insert into acknowledgements (delivery) values ($1)"
                          (test-uuid 13))
            (insert-message (test-uuid 4) :text "sent")
            (insert-delivery (test-uuid 14) (test-uuid 4) *other-launch-text*)
            (insert-request *launch-text* (test-uuid 24) :type "send"
                            :content (format nil "{\"to\":\"~A\"}" *other-launch-text*)
                            :result (format nil "{\"message\":\"~A\",\"delivery\":\"~A\"}"
                                            (test-uuid 4) (test-uuid 14))
                            :column "launch")
            (pomo:execute "insert into strandings (delivery) values ($1)" (test-uuid 14)))
          (setf pending-before
                (pomo:query "select id::text, message::text, recipient
                             from pending_deliveries order by id"))
          (setf launches-before
                (mapcar #'launch-row-before-0003
                        (list *launch-text* *other-launch-text*))))
        (with-open-store (store name)
          (is (equal *migration-numbers* (recorded-migrations)))
          (is (zerop (pomo:query "select count(*) from wakes" :single)))
          (is (zerop (pomo:query "select count(*) from hints" :single)))
          (is (null (delivery-reply-to (test-uuid 11))))
          (is (equal (test-uuid 11) (delivery-reply-to (test-uuid 12))))
          (is (equal (test-uuid 11) (delivery-reply-to (test-uuid 13))))
          (is (null (delivery-reply-to (test-uuid 14))))
          (is (equal pending-before
                     (pomo:query "select id::text, message::text, recipient
                                  from pending_deliveries order by id")))
          (is (member "reply_to"
                      (pomo:query "select column_name from information_schema.columns
                                   where table_name = 'pending_deliveries'"
                                  :column)
                      :test #'equal))
          (is (equal (test-uuid 11)
                     (getf (query-row "select reply_to::text from pending_deliveries
                                       where id = $1"
                                      (test-uuid 12))
                           :reply-to)))
          (loop for before in launches-before
                for id in (list *launch-id* *other-launch-id*)
                do (is (equal (append before (list :turn nil :sends 0 :send-cap nil :cap-override nil))
                              (row id)))))
        (signals newer-database (open-store (connection-arguments name) at-0002))))))

(test the-wake-tables-refuse-broken-rows-and-allow-only-one-open-hint
  (with-test-database (store)
    (store-facts store *registered* *other-registered*)
    (each-rejected cl-postgres-error:check-violation
      (pomo:execute "update launches set send_cap = 0 where id = $1" *launch-text*)
      (pomo:execute "update launches set send_cap = 1001 where id = $1" *launch-text*))
    (dolist (cap '(1 1000))
      (pomo:execute "update launches set send_cap = $1 where id = $2" cap *launch-text*)
      (is (= cap (column *launch-id* :send-cap))))
    (insert-message (test-uuid 1))
    (insert-message (test-uuid 2))
    (insert-delivery (test-uuid 11) (test-uuid 1) *other-launch-text*)
    (insert-delivery (test-uuid 12) (test-uuid 2) *other-launch-text*)
    (each-rejected cl-postgres-error:check-violation
      (pomo:execute "insert into hints (id, launch, outcome, ended_at)
                     values ($1, $2, 'done', now())" (test-uuid 31) *launch-text*)
      (pomo:execute "insert into hints (id, launch, outcome)
                     values ($1, $2, 'requested')" (test-uuid 31) *launch-text*)
      (pomo:execute "insert into hints (id, launch, ended_at)
                     values ($1, $2, now())" (test-uuid 31) *launch-text*)
      (pomo:execute "insert into wakes (delivery, status)
                     values ($1, 'done')" (test-uuid 11)))
    (each-rejected cl-postgres-error:foreign-key-violation
      (pomo:execute "insert into hints (id, launch) values ($1, $2)"
                    (test-uuid 32) "postal.9@1-1")
      (pomo:execute "insert into wakes (delivery) values ($1)" (test-uuid 99))
      (pomo:execute "insert into wakes (delivery, hint) values ($1, $2)"
                    (test-uuid 12) (test-uuid 99)))
    (pomo:execute "insert into wakes (delivery) values ($1)" (test-uuid 11))
    (is (shows-p (wake-row (test-uuid 11))
                 (list :status "waiting" :attempts 0 :hint nil :seen-at nil)))
    (let ((first (test-uuid 31)) (other (test-uuid 33)) (later (test-uuid 35)))
      (pomo:execute "insert into hints (id, launch) values ($1, $2)"
                    first *launch-text*)
      (let ((message nil))
        (handler-case
            (pomo:execute "insert into hints (id, launch) values ($1, $2)"
                          (test-uuid 34) *launch-text*)
          (cl-postgres-error:unique-violation (condition)
            (setf message (cl-postgres:database-error-message condition))))
        (is (search "one_attempt_per_launch" message)))
      (pomo:execute "insert into hints (id, launch) values ($1, $2)"
                    other *other-launch-text*)
      (pomo:execute "update hints set outcome = 'requested', ended_at = now()
                     where id = $1" first)
      (pomo:execute "insert into hints (id, launch) values ($1, $2)"
                    later *launch-text*)
      (is (< (getf (hint-row first) :number)
             (getf (hint-row later) :number))))
    (dolist (name '("deliveries_by_reply_to" "one_attempt_per_launch" "hints_by_launch"
                    "wakes_by_hint" "open_wakes"))
      (is (= 1 (pomo:query "select count(*) from pg_indexes
                            where schemaname = 'public' and indexname = $1"
                           name :single))
          "~A is missing" name))))

;;; The mailbox: facts

(defun message-sent (message delivery &key (launch *launch-text*)
                                        (recipient *other-launch-text*)
                                        (text "hello") quiet follows
                                        (reply-to nil reply-to-p)
                                        (wake nil wake-p))
  "A :message-sent fact, as DECIDE returns it, of a message from LAUNCH to RECIPIENT."
  (append (list :message-sent :launch launch :message message :kind "message" :text text
                :quiet quiet :follows follows :delivery delivery :recipient recipient)
          (when reply-to-p (list :reply-to reply-to))
          (when wake-p (list :wake wake))))

(defun message-row (id)
  "Every column of the message's row, as a plist. Times are text."
  (query-row "select id::text, kind, sender, text, quiet, follows::text, notice_of::text,
                     sent_at::text
              from messages where id = $1"
             id))

(defun delivery-row (id)
  (query-row "select id::text, message::text, recipient from deliveries where id = $1" id))

(defun claim-row (launch)
  "Every column of the launch's claims, as a plist: refs as a list, and the time as text."
  (let ((row (query-row "select launch, role, refs, summary, conversation, claimed_at::text
                         from claims where launch = $1"
                        launch)))
    (when row
      (setf (getf row :refs) (coerce (getf row :refs) 'list))
      row)))

(defun request-recorded-p (launch id content result)
  "Whether the request's row holds CONTENT and RESULT as JSON, however they are laid out."
  (equal '(t t)
         (pomo:query "select content = $3::text::jsonb, result = $4::text::jsonb
                      from requests where address = $1 and id = $2"
                     launch id content result :row)))

(test message-facts-are-stored-as-a-message-row-and-a-delivery-row
  (with-test-database (store)
    (store-facts store *registered* *other-registered*)
    (let ((launches (list (row *launch-id*) (row *other-launch-id*)))
          (first (test-uuid 1)) (second (test-uuid 2)) (notice (test-uuid 3)))
      (is (equal '(0 0 0 0 0 0) (mailbox-counts)))
      (store-facts store (message-sent first (test-uuid 11) :text *awkward-string*))
      (is (shows-p (message-row first)
                   (list :id first :kind "message" :sender *launch-text* :text *awkward-string*
                         :quiet nil :follows nil :notice-of nil)))
      (is (recent-p "messages" "sent_at" "id" first))
      (is (equal (list :id (test-uuid 11) :message first :recipient *other-launch-text*)
                 (delivery-row (test-uuid 11))))
      (is (equal '(1 1 0 0 0 0) (mailbox-counts)))
      ;; The other direction, quiet, and following the first
      (store-facts store (message-sent second (test-uuid 12) :launch *other-launch-text*
                                                              :recipient *launch-text*
                                                              :text "re: hello"
                                                              :quiet t :follows first))
      (is (shows-p (message-row second)
                   (list :id second :kind "message" :sender *other-launch-text*
                         :text "re: hello" :quiet t :follows first :notice-of nil)))
      (is (equal (list :id (test-uuid 12) :message second :recipient *launch-text*)
                 (delivery-row (test-uuid 12))))
      ;; The notice that the retiring launch's stranded message sends to its sender
      (store-facts store (list :notice-sent :launch *launch-text* :message notice
                                            :notice-of second :delivery (test-uuid 13)
                                            :recipient *other-launch-text*))
      (is (shows-p (message-row notice)
                   (list :id notice :kind "stranded-notice" :sender nil :text nil :quiet nil
                         :follows nil :notice-of second)))
      (is (recent-p "messages" "sent_at" "id" notice))
      (is (equal (list :id (test-uuid 13) :message notice :recipient *other-launch-text*)
                 (delivery-row (test-uuid 13))))
      (is (equal '(3 3 0 0 0 0) (mailbox-counts)))
      (is (equal launches (list (row *launch-id*) (row *other-launch-id*)))))))

(test an-acknowledgement-and-a-stranding-are-one-row-each
  (with-test-database (store)
    (store-facts store *registered* *other-registered*
                 (message-sent (test-uuid 1) (test-uuid 11))
                 (message-sent (test-uuid 2) (test-uuid 12))
                 (message-sent (test-uuid 3) (test-uuid 13)))
    (let ((launches (list (row *launch-id*) (row *other-launch-id*)))
          (deliveries (mapcar (lambda (number) (delivery-row (test-uuid number))) '(11 12 13))))
      (is (equal (mapcar #'test-uuid '(11 12 13)) (pending-delivery-ids)))
      (store-facts store (list :delivery-acknowledged :launch *other-launch-text*
                                                      :delivery (test-uuid 11)))
      (is (equal (list (test-uuid 11)) (pomo:query "select delivery::text from acknowledgements"
                                                   :column)))
      (is (recent-p "acknowledgements" "at" "delivery" (test-uuid 11)))
      (is (equal '(3 3 1 0 0 0) (mailbox-counts)))
      (is (equal (mapcar #'test-uuid '(12 13)) (pending-delivery-ids)))
      (store-facts store (list :delivery-stranded :launch *other-launch-text*
                                                  :delivery (test-uuid 12)))
      (is (equal (list (test-uuid 12)) (pomo:query "select delivery::text from strandings"
                                                   :column)))
      (is (recent-p "strandings" "at" "delivery" (test-uuid 12)))
      (is (equal '(3 3 1 1 0 0) (mailbox-counts)))
      (is (equal (list (test-uuid 13)) (pending-delivery-ids)))
      (is (equal deliveries (mapcar (lambda (number) (delivery-row (test-uuid number)))
                                    '(11 12 13))))
      (is (equal launches (list (row *launch-id*) (row *other-launch-id*)))))))

(test a-claim-keeps-what-it-leaves-out-and-clears-what-it-sets-to-nil
  (with-test-database (store)
    (store-facts store *registered* *other-registered*)
    (let ((refs (list "NULL" *awkward-string* "a,b" "{c}" "" "\""))
          (expected nil)
          (claimed-at nil)
          (other-claim nil)
          (before (list (row *launch-id*) (row *other-launch-id*))))
      (flet ((claim (launch &rest keys)
               (store-facts store (list* :claim-set :launch launch keys)))
             (steps (&rest keys)
               "Claim for the first launch with KEYS, then show what the row holds."
               (store-facts store (list* :claim-set :launch *launch-text* keys))
               (setf expected (append keys expected))
               (let ((row (claim-row *launch-text*)))
                 (is (shows-p row expected))
                 (is (stringp (getf row :claimed-at)))
                 (is (string/= claimed-at (getf row :claimed-at)) "claimed_at was not renewed")
                 (setf claimed-at (getf row :claimed-at)))
               (is (equal other-claim (claim-row *other-launch-text*)))))
        ;; Nothing is claimed yet: the first claim of the other launch leaves out all but one
        (is (null (claim-row *launch-text*)))
        (claim *other-launch-text* :conversation "conversation-b")
        (setf other-claim (claim-row *other-launch-text*))
        (is (shows-p other-claim (list :launch *other-launch-text* :role nil :refs nil
                                       :summary nil :conversation "conversation-b")))
        (is (stringp (getf other-claim :claimed-at)))
        (is (recent-p "claims" "claimed_at" "launch" *other-launch-text*))
        (setf claimed-at "")
        (steps :role *awkward-string* :refs refs :summary (reverse *awkward-string*)
               :conversation "conversation-a")
        (is (equal refs (getf (claim-row *launch-text*) :refs)))
        (steps :role "other role" :conversation "conversation-a")
        (steps :refs '("only") :conversation "conversation-a")
        (steps :summary "short" :conversation "conversation-a")
        (steps :conversation "conversation-c")
        (steps :role nil :conversation "conversation-c")
        (steps :summary nil :conversation "conversation-c")
        (steps :refs nil :conversation "conversation-c")
        (is (shows-p (claim-row *launch-text*)
                     (list :role nil :refs nil :summary nil :conversation "conversation-c")))
        (is (equal '(0 0 0 0 2 0) (mailbox-counts)))
        (is (equal before (list (row *launch-id*) (row *other-launch-id*))))))))

(test a-new-run-or-conversation-deletes-the-claims-of-its-launch-and-nothing-else
  (with-test-database (store)
    (store-facts store *registered* *other-registered*
                 (message-sent (test-uuid 1) (test-uuid 11))
                 (list :request-recorded :launch *launch-text* :request (test-uuid 21)
                                         :type "send" :content "{}" :result "{}"))
    (flet ((claim (launch)
             (store-facts store (list :claim-set :launch launch :conversation "conversation"
                                                 :role "role" :refs '("ref") :summary "summary"))))
      (claim *launch-text*)
      (claim *other-launch-text*)
      (let ((other-claim (claim-row *other-launch-text*)))
        (is (equal '(1 1 0 0 2 1) (mailbox-counts)))
        (store-facts store *conversation-changed*)
        (is (null (claim-row *launch-text*)))
        (is (equal other-claim (claim-row *other-launch-text*)))
        (is (shows-p (row *launch-id*) (rest *conversation-changed*)))
        (is (equal '(1 1 0 0 1 1) (mailbox-counts)))
        (claim *launch-text*)
        (store-facts store *run-started*)
        (is (null (claim-row *launch-text*)))
        (is (equal other-claim (claim-row *other-launch-text*)))
        (is (shows-p (row *launch-id*) (rest *run-started*)))
        (is (equal '(1 1 0 0 1 1) (mailbox-counts)))
        ;; With no claims row, each fact still does its own work
        (store-facts store *conversation-changed-again*)
        (is (shows-p (row *launch-id*) (rest *conversation-changed-again*)))
        (store-facts store *run-started*)
        (is (shows-p (row *launch-id*) (rest *run-started*)))
        (is (equal other-claim (claim-row *other-launch-text*)))
        (is (equal '(1 1 0 0 1 1) (mailbox-counts)))))))

(test a-recorded-request-keeps-its-json-and-its-id-is-used-once-for-each-launch
  (with-test-database (store)
    (store-facts store *registered* *other-registered*)
    (let ((content "{\"to\": \"postal.3@4242-1797296380\", \"nested\": {\"note\": \"héllo ✓ 😀\"}}")
          (result "{\"status\":\"sent\",\"delivery\":[1,2],\"note\":\"日本語\"}")
          (launches (list (row *launch-id*) (row *other-launch-id*)))
          (id (test-uuid 21)))
      (flet ((record (launch content result)
               (store-facts store (list :request-recorded :launch launch :request id
                                                          :type "send" :content content
                                                          :result result))))
        (record *launch-text* content result)
        (is (equal '(0 0 0 0 0 1) (mailbox-counts)))
        (is (equal "send" (pomo:query "select type from requests where address = $1 and id = $2"
                                      *launch-text* id :single)))
        (is (request-recorded-p
             *launch-text* id
             "{\"nested\":{\"note\":\"héllo ✓ 😀\"},\"to\":\"postal.3@4242-1797296380\"}"
             "{ \"note\": \"日本語\", \"delivery\": [1, 2], \"status\": \"sent\" }"))
        (is (equal "héllo ✓ 😀"
                   (pomo:query "select content #>> '{nested,note}' from requests
                                where address = $1 and id = $2"
                               *launch-text* id :single)))
        (is (not (request-recorded-p *launch-text* id "{}" result)))
        (is (not (request-recorded-p *launch-text* id content "{}")))
        (signals error (record *launch-text* "{}" "{}"))
        (is (equal '(0 0 0 0 0 1) (mailbox-counts)))
        (is (request-recorded-p *launch-text* id content result))
        (record *other-launch-text* "{}" "{}")
        (is (equal '(0 0 0 0 0 2) (mailbox-counts)))
        (is (request-recorded-p *launch-text* id content result))
        (is (equal launches (list (row *launch-id*) (row *other-launch-id*))))))))

;;; Wakes, hints and turns

(test messages-and-notices-create-wakes-only-when-asked
  (with-test-database (store)
    (store-facts store *registered* *other-registered*)
    (store-facts store (message-sent (test-uuid 1) (test-uuid 11)))
    (is (null (wake-row (test-uuid 11))))
    (is (null (delivery-reply-to (test-uuid 11))))
    (store-facts store (message-sent (test-uuid 2) (test-uuid 12)
                                     :reply-to (test-uuid 11) :wake t))
    (is (equal (test-uuid 11) (delivery-reply-to (test-uuid 12))))
    (is (shows-p (wake-row (test-uuid 12))
                 (list :status "waiting" :attempts 0 :hint nil :seen-at nil)))
    (store-facts store (message-sent (test-uuid 3) (test-uuid 13) :wake nil))
    (is (null (delivery-reply-to (test-uuid 13))))
    (is (null (wake-row (test-uuid 13))))
    (store-facts store (list :notice-sent :launch *launch-text*
                                         :message (test-uuid 4)
                                         :notice-of (test-uuid 1)
                                         :delivery (test-uuid 14)
                                         :recipient *other-launch-text* :wake t))
    (is (shows-p (wake-row (test-uuid 14))
                 (list :status "waiting" :attempts 0 :hint nil :seen-at nil)))
    (is (null (delivery-reply-to (test-uuid 14))))
    (store-facts store (list :notice-sent :launch *launch-text*
                                         :message (test-uuid 5)
                                         :notice-of (test-uuid 1)
                                         :delivery (test-uuid 15)
                                         :recipient *other-launch-text*))
    (is (null (wake-row (test-uuid 15))))
    (is (null (delivery-reply-to (test-uuid 15))))
    (is (equal (list (test-uuid 12) (test-uuid 14))
               (pomo:query "select delivery::text from wakes order by delivery"
                           :column)))))

(test the-open-wakes-of-a-launch-are-the-unseen-and-the-attempting
  (with-test-database (store)
    (store-facts store *registered* *other-registered*)
    (loop for (number status attempts seen-p recipient)
            in `((18 "waiting" 0 nil ,*launch-text*) (11 "waiting" 2 nil ,*launch-text*)
                 (12 "attempting" 1 nil ,*launch-text*) (13 "attempting" 3 t ,*launch-text*)
                 (14 "requested" 1 nil ,*launch-text*) (15 "requested" 1 t ,*launch-text*)
                 (16 "unneeded" 0 t ,*launch-text*) (17 "waiting" 0 nil ,*other-launch-text*))
          do (store-facts store (message-sent (test-uuid (+ 100 number)) (test-uuid number)
                                              :recipient recipient :wake t))
             (pomo:execute "update wakes set status = $2, attempts = $3,
                                             seen_at = case when $4 then now() end
                            where delivery = $1"
                           (test-uuid number) status attempts seen-p))
    (store-facts store (message-sent (test-uuid 119) (test-uuid 19) :recipient *launch-text*))
    (is (equalp (loop for (number status attempts seen-p)
                        in '((11 :waiting 2 nil) (12 :attempting 1 nil) (13 :attempting 3 t)
                             (14 :requested 1 nil) (18 :waiting 0 nil))
                      collect (make-wake :delivery (test-uuid number) :status status
                                         :attempts attempts :seen-p seen-p))
                (with-store-transaction (store)
                  (read-open-wakes *launch-text*))))))

(test the-wake-reads-of-a-launch
  (with-test-database (store)
    (labels ((read-of (launch)
               (with-store-transaction (store) (read-wake-reads launch)))
             (open-of (reads) (postal-broker/core/wakes::wake-reads-open reads))
             (hint-of (reads) (postal-broker/core/wakes:wake-reads-hint reads))
             (new-hint-of (reads)
               (postal-broker/core/wakes::wake-reads-new-hint reads))
             (hint-id-of (hint) (postal-broker/core/wakes:hint-id hint))
             (outcome-of (hint) (postal-broker/core/wakes::hint-outcome hint))
             (age-of (hint) (postal-broker/core/wakes::hint-age hint))
             (seen-p-of (hint) (postal-broker/core/wakes::hint-seen-p hint))
             (near (actual expected) (< (abs (- actual expected)) 0.001)))
      (store-facts store *registered* *other-registered*)
      ;; No open wake: even with a requested hint whose mail is seen, reads are empty.
      (store-facts store
                   (message-sent (test-uuid 1) (test-uuid 11)
                                 :launch *other-launch-text* :recipient *launch-text*
                                 :wake t))
      (store-facts store (list :hint-started :launch *launch-text*
                                              :hint (test-uuid 31)
                                              :deliveries (list (test-uuid 11))))
      (store-facts store (list :hint-ended :launch *launch-text*
                                              :hint (test-uuid 31)
                                              :outcome "requested" :reason nil))
      (pomo:execute "update wakes set status = 'requested', seen_at = now()
                     where delivery = $1" (test-uuid 11))
      (let ((reads (read-of *launch-text*)))
        (is (equal "requested" (getf (hint-row (test-uuid 31)) :outcome)))
        (is (null (open-of reads)))
        (is (null (hint-of reads)))
        (is (null (new-hint-of reads))))
      ;; Open wakes, never a hint: two calls give two different new hints.
      (store-facts store
                   (message-sent (test-uuid 2) (test-uuid 12)
                                 :recipient *other-launch-text* :wake t)
                   (message-sent (test-uuid 9) (test-uuid 13)
                                 :recipient *other-launch-text* :wake t))
      (let* ((first (read-of *other-launch-text*))
             (second (read-of *other-launch-text*))
             (new-hint (new-hint-of first)))
        (is (= 2 (length (open-of first))))
        (is (null (hint-of first)))
        (is (uuid-p new-hint))
        (is (null (hint-of second)))
        (is (uuid-p (new-hint-of second)))
        (is (string/= new-hint (new-hint-of second))))
      ;; The last hint without result, started 12.5 s ago.
      (store-facts store
                   (message-sent (test-uuid 3) (test-uuid 14)
                                 :launch *other-launch-text* :recipient *launch-text*
                                 :wake t))
      (store-facts store (list :hint-started :launch *launch-text*
                                              :hint (test-uuid 32)
                                              :deliveries (list (test-uuid 14))))
      (let* ((reads (with-store-transaction (store)
                      (pomo:execute
                       "update hints set started_at = now() - interval '12.5 seconds'
                        where id = $1" (test-uuid 32))
                      (read-wake-reads *launch-text*)))
             (hint (hint-of reads)))
        (is (equal (test-uuid 32) (hint-id-of hint)))
        (is (null (outcome-of hint)))
        (is (near (age-of hint) 12.5))
        (is (not (seen-p-of hint))))
      ;; Once ended, each outcome counts its age from the end, not the long-ago start.
      (dolist (case '(("requested" :requested) ("no-effect" :no-effect)
                      ("uncertain" :uncertain)))
        (destructuring-bind (text keyword) case
          (let* ((reads (with-store-transaction (store)
                          (pomo:execute
                           "update hints set started_at = now() - interval '100 seconds',
                                           ended_at = now() - interval '3 seconds',
                                           outcome = $2
                            where id = $1"
                           (test-uuid 32) text)
                          (read-wake-reads *launch-text*)))
                 (hint (hint-of reads)))
            (is (eq keyword (outcome-of hint)) "~A" text)
            (is (near (age-of hint) 3) "~A" text))))
      ;; A time in the future gives a negative age.
      (store-facts store (list :hint-started :launch *launch-text*
                                              :hint (test-uuid 33)
                                              :deliveries (list (test-uuid 14))))
      (let* ((reads (with-store-transaction (store)
                      (pomo:execute
                       "update hints set started_at = now() + interval '5 seconds'
                        where id = $1" (test-uuid 33))
                      (read-wake-reads *launch-text*)))
             (hint (hint-of reads)))
        (is (minusp (age-of hint)))
        (is (near (age-of hint) -5)))
      (store-facts store (list :hint-ended :launch *launch-text*
                                              :hint (test-uuid 33)
                                              :outcome "requested" :reason nil))
      ;; Two hints whose times contradict their numbers: the higher number wins.
      (dolist (id (list (test-uuid 34) (test-uuid 35)))
        (store-facts store (list :hint-started :launch *launch-text*
                                                :hint id
                                                :deliveries (list (test-uuid 14))))
        (store-facts store (list :hint-ended :launch *launch-text*
                                                :hint id
                                                :outcome "requested" :reason nil)))
      (is (< (getf (hint-row (test-uuid 34)) :number)
             (getf (hint-row (test-uuid 35)) :number)))
      (let ((reads (with-store-transaction (store)
                     (pomo:execute
                      "update hints set started_at = now() - interval '10 seconds',
                                       ended_at = now() - interval '5 seconds'
                       where id = $1" (test-uuid 34))
                     (pomo:execute
                      "update hints set started_at = now() - interval '100 seconds',
                                       ended_at = now() - interval '90 seconds'
                       where id = $1" (test-uuid 35))
                     (read-wake-reads *launch-text*))))
        (is (equal (test-uuid 35) (hint-id-of (hint-of reads))))
        (is (eq :requested (outcome-of (hint-of reads))))
        (is (near (age-of (hint-of reads)) 90)))
      ;; seen-p: one of two covered wakes seen, its status requested (no longer open).
      (store-facts store
                   (message-sent (test-uuid 4) (test-uuid 15)
                                 :launch *other-launch-text* :recipient *launch-text*
                                 :wake t)
                   (message-sent (test-uuid 5) (test-uuid 16)
                                 :launch *other-launch-text* :recipient *launch-text*
                                 :wake t))
      (store-facts store (list :hint-started :launch *launch-text*
                                              :hint (test-uuid 36)
                                              :deliveries (list (test-uuid 15)
                                                                (test-uuid 16))))
      (pomo:execute "update wakes set status = 'requested', seen_at = now()
                     where delivery = $1" (test-uuid 15))
      (let ((hint (hint-of (read-of *launch-text*))))
        (is (equal (test-uuid 36) (hint-id-of hint)))
        (is (null (outcome-of hint)))
        (is (seen-p-of hint)))
      (store-facts store (list :hint-ended :launch *launch-text*
                                              :hint (test-uuid 36)
                                              :outcome "requested" :reason nil))
      ;; seen-p: seen while attempting.
      (store-facts store
                   (message-sent (test-uuid 6) (test-uuid 17)
                                 :launch *other-launch-text* :recipient *launch-text*
                                 :wake t))
      (store-facts store (list :hint-started :launch *launch-text*
                                              :hint (test-uuid 37)
                                              :deliveries (list (test-uuid 17))))
      (pomo:execute "update wakes set seen_at = now() where delivery = $1"
                    (test-uuid 17))
      (let ((hint (hint-of (read-of *launch-text*))))
        (is (equal (test-uuid 37) (hint-id-of hint)))
        (is (seen-p-of hint)))
      (store-facts store (list :hint-ended :launch *launch-text*
                                              :hint (test-uuid 37)
                                              :outcome "requested" :reason nil))
      ;; seen-p: mail seen of an earlier hint, or of another launch's hint, is NIL.
      (store-facts store
                   (message-sent (test-uuid 7) (test-uuid 18)
                                 :launch *other-launch-text* :recipient *launch-text*
                                 :wake t))
      (store-facts store (list :hint-started :launch *launch-text*
                                              :hint (test-uuid 38)
                                              :deliveries (list (test-uuid 18))))
      (store-facts store (list :hint-started :launch *other-launch-text*
                                              :hint (test-uuid 51)
                                              :deliveries (list (test-uuid 12))))
      (pomo:execute "update wakes set status = 'requested', seen_at = now()
                     where delivery = $1" (test-uuid 12))
      (store-facts store (list :hint-ended :launch *other-launch-text*
                                              :hint (test-uuid 51)
                                              :outcome "requested" :reason nil))
      (let ((hint (hint-of (read-of *launch-text*))))
        (is (equal (test-uuid 38) (hint-id-of hint)))
        (is (null (outcome-of hint)))
        (is (not (seen-p-of hint))))
      (store-facts store (list :hint-ended :launch *launch-text*
                                              :hint (test-uuid 38)
                                              :outcome "requested" :reason nil))
      ;; Another launch's hint and wakes never show.
      (store-facts store (list :hint-started :launch *other-launch-text*
                                              :hint (test-uuid 52)
                                              :deliveries (list (test-uuid 13))))
      (let* ((q-reads (with-store-transaction (store)
                        (pomo:execute
                         "update hints set started_at = now() - interval '7 seconds'
                          where id = $1" (test-uuid 52))
                        (read-wake-reads *other-launch-text*)))
             (q-hint (hint-of q-reads))
             (q-open (mapcar #'postal-broker/core/wakes::wake-delivery
                             (open-of q-reads)))
             (p-reads (read-of *launch-text*))
             (p-hint (hint-of p-reads))
             (p-open (mapcar #'postal-broker/core/wakes::wake-delivery
                             (open-of p-reads))))
        (is (equal (test-uuid 52) (hint-id-of q-hint)))
        (is (null (outcome-of q-hint)))
        (is (near (age-of q-hint) 7))
        (is (equal (list (test-uuid 13)) q-open))
        (is (equal (test-uuid 38) (hint-id-of p-hint)))
        (is (eq :requested (outcome-of p-hint)))
        (is (not (member (test-uuid 13) p-open :test #'equal)))))))

(test a-hint-covers-exactly-its-deliveries-and-ends-with-its-outcome
  (with-test-database (store)
    (store-facts store *registered* *other-registered*)
    (dolist (entry '((1 11) (2 12) (3 13)))
      (destructuring-bind (message delivery) entry
        (store-facts store (message-sent (test-uuid message) (test-uuid delivery)
                                         :launch *other-launch-text*
                                         :recipient *launch-text* :wake t))))
    (dolist (entry '((4 14) (5 15)))
      (destructuring-bind (message delivery) entry
        (store-facts store (message-sent (test-uuid message) (test-uuid delivery)
                                         :launch *launch-text*
                                         :recipient *other-launch-text* :wake t))))
    (insert-message (test-uuid 6))
    (insert-delivery (test-uuid 16) (test-uuid 6) *launch-text*)
    (pomo:execute "update wakes set attempts = 1 where delivery = $1" (test-uuid 12))
    (pomo:execute "update wakes set attempts = 2 where delivery = $1" (test-uuid 13))
    (let ((hint (test-uuid 31)) (other-hint (test-uuid 32))
          (named (list (test-uuid 11) (test-uuid 12)))
          (before (wake-rows)))
      (store-facts store (list :hint-started :launch *launch-text*
                                              :hint hint :deliveries named))
      (is (shows-p (hint-row hint)
                   (list :id hint :launch *launch-text* :outcome nil
                         :ended-at nil :reason nil)))
      (is (recent-p "hints" "started_at" "id" hint))
      (is (shows-p (wake-row (test-uuid 11))
                   (list :status "attempting" :attempts 1 :hint hint)))
      (is (shows-p (wake-row (test-uuid 12))
                   (list :status "attempting" :attempts 2 :hint hint)))
      (is (equal (remove-if (lambda (r) (member (first r) named :test #'equal)) before)
                 (remove-if (lambda (r) (member (first r) named :test #'equal))
                            (wake-rows))))
      (let ((hints-before (hint-rows)) (wakes-before (wake-rows)))
        (signals error
          (store-facts store (list :hint-started :launch *launch-text*
                                                  :hint (test-uuid 33)
                                                  :deliveries (list (test-uuid 13) (test-uuid 16)))))
        (is (equal hints-before (hint-rows)))
        (is (equal wakes-before (wake-rows))))
      (store-facts store (list :hint-started :launch *other-launch-text*
                                              :hint other-hint
                                              :deliveries (list (test-uuid 14))))
      (let ((hints-before (hint-rows)) (wakes-before (wake-rows))
            (started (getf (hint-row hint) :started-at)))
        (store-facts store (list :hint-ended :launch *launch-text* :hint hint
                                                :outcome "no-effect"
                                                :reason "the adapter failed"))
        (let ((ended (hint-row hint)))
          (is (equal "no-effect" (getf ended :outcome)))
          (is (equal "the adapter failed" (getf ended :reason)))
          (is (equal started (getf ended :started-at)))
          (is (stringp (getf ended :ended-at)))
          (is (recent-p "hints" "ended_at" "id" hint)))
        (is (equal wakes-before (wake-rows)))
        (is (equal (remove-if (lambda (r) (equal (first r) hint)) hints-before)
                   (remove-if (lambda (r) (equal (first r) hint)) (hint-rows)))))
      (let ((hints-before (hint-rows)) (wakes-before (wake-rows)))
        (store-facts store (list :hint-ended :launch *other-launch-text*
                                                :hint other-hint
                                                :outcome "requested" :reason nil))
        (let ((ended (hint-row other-hint)))
          (is (equal "requested" (getf ended :outcome)))
          (is (null (getf ended :reason)))
          (is (stringp (getf ended :ended-at)))
          (is (recent-p "hints" "ended_at" "id" other-hint)))
        (is (equal (remove-if (lambda (r) (equal (first r) other-hint)) hints-before)
                   (remove-if (lambda (r) (equal (first r) other-hint)) (hint-rows))))
        (is (equal wakes-before (wake-rows))))
      (let ((hints-before (hint-rows)) (wakes-before (wake-rows)))
        (signals error
          (store-facts store (list :hint-ended :launch *launch-text* :hint hint
                                                  :outcome "requested" :reason nil)))
        (signals error
          (store-facts store (list :hint-ended :launch *launch-text*
                                                  :hint (test-uuid 99)
                                                  :outcome "requested" :reason nil)))
        (is (equal hints-before (hint-rows)))
        (is (equal wakes-before (wake-rows)))))))

(test only-the-named-wakes-change-status-and-seen-time
  (with-test-database (store)
    (store-facts store *registered* *other-registered*)
    (dolist (entry '((1 11) (2 12) (3 13)))
      (destructuring-bind (message delivery) entry
        (store-facts store (message-sent (test-uuid message) (test-uuid delivery)
                                         :launch *other-launch-text*
                                         :recipient *launch-text* :wake t))))
    (dolist (entry '((4 14) (5 15)))
      (destructuring-bind (message delivery) entry
        (store-facts store (message-sent (test-uuid message) (test-uuid delivery)
                                         :launch *launch-text*
                                         :recipient *other-launch-text* :wake t))))
    (insert-message (test-uuid 6))
    (insert-delivery (test-uuid 16) (test-uuid 6) *launch-text*)
    (pomo:execute "insert into hints (id, launch) values ($1, $2)"
                  (test-uuid 31) *launch-text*)
    (pomo:execute "update wakes set attempts = 2, hint = $1,
                           seen_at = now() - interval '1 hour'
                    where delivery = $2" (test-uuid 31) (test-uuid 12))
    (pomo:execute "update wakes set attempts = 1 where delivery = $1" (test-uuid 13))
    (let* ((named (list (test-uuid 11) (test-uuid 12)))
           (before-11 (wake-row (test-uuid 11)))
           (before-12 (wake-row (test-uuid 12)))
           (others-before (remove-if (lambda (r) (member (first r) named :test #'equal))
                                     (wake-rows))))
      (store-facts store (list :wakes-changed :launch *launch-text*
                                                  :status :unneeded
                                                  :deliveries (append named named)))
      (flet ((same-but-status (before after)
               (and (equal "unneeded" (getf after :status))
                    (equal (getf before :attempts) (getf after :attempts))
                    (equal (getf before :hint) (getf after :hint))
                    (equal (getf before :seen-at) (getf after :seen-at)))))
        (is (same-but-status before-11 (wake-row (test-uuid 11))))
        (is (same-but-status before-12 (wake-row (test-uuid 12)))))
      (is (equal others-before
                 (remove-if (lambda (r) (member (first r) named :test #'equal))
                            (wake-rows))))
      (let ((wakes-before (wake-rows)))
        (signals error
          (store-facts store (list :wakes-changed :launch *launch-text*
                                                  :status "failed"
                                                  :deliveries (list (test-uuid 13) (test-uuid 16)))))
        (is (equal wakes-before (wake-rows))))
      (let ((status-11 (getf (wake-row (test-uuid 11)) :status))
            (status-13 (getf (wake-row (test-uuid 13)) :status))
            (old-seen-12 (getf (wake-row (test-uuid 12)) :seen-at)))
        (store-facts store (list :mail-seen :launch *launch-text*
                                            :deliveries (list (test-uuid 11))))
        (is (recent-p "wakes" "seen_at" "delivery" (test-uuid 11)))
        (is (equal status-11 (getf (wake-row (test-uuid 11)) :status)))
        (is (null (getf (wake-row (test-uuid 13)) :seen-at)))
        (let ((seen-11 (getf (wake-row (test-uuid 11)) :seen-at)))
          (is (stringp seen-11))
          (store-facts store (list :mail-seen :launch *launch-text*
                                              :deliveries (list (test-uuid 11)
                                                                (test-uuid 13))))
          (is (equal seen-11 (getf (wake-row (test-uuid 11)) :seen-at)))
          (is (recent-p "wakes" "seen_at" "delivery" (test-uuid 13)))
          (is (equal status-13 (getf (wake-row (test-uuid 13)) :status))))
        (is (equal old-seen-12 (getf (wake-row (test-uuid 12)) :seen-at)))
        (is (null (getf (wake-row (test-uuid 14)) :seen-at)))
        (is (null (getf (wake-row (test-uuid 15)) :seen-at)))
        (is (equal status-11 (getf (wake-row (test-uuid 11)) :status))))
      (let ((wakes-before (wake-rows)))
        (signals error
          (store-facts store (list :mail-seen :launch *launch-text*
                                              :deliveries (list (test-uuid 13) (test-uuid 16)))))
        (is (equal wakes-before (wake-rows)))))))

(test turns-counts-caps-and-a-new-run-or-conversation
  (with-test-database (store)
    (store-facts store (list* :launch-registered :send-cap 5 (rest *registered*))
                 *other-registered*)
    (let ((default-row (row *other-launch-id*)))
      (is (shows-p default-row (list :send-cap nil :turn nil :sends 0)))
      (is (shows-p (row *launch-id*) (list :send-cap 5 :turn nil :sends 0)))
      (flet ((launch (&rest facts)
               (apply #'shows-p (row *launch-id*) facts))
             (unchanged-other () (is (equal default-row (row *other-launch-id*)))))
        (store-facts store (list :send-counted :launch *launch-text* :sends 2))
        (is (launch (list :sends 2)))
        (unchanged-other)
        (store-facts store (list :send-counted :launch *launch-text* :sends 5))
        (is (launch (list :sends 5)))
        (unchanged-other)
        (store-facts store (list :turn-started :launch *launch-text* :turn "turn-one"))
        (is (launch (list :turn "turn-one" :sends 0 :send-cap 5)))
        (unchanged-other)
        (store-facts store (list :send-counted :launch *launch-text* :sends 4))
        (store-facts store (list* :run-started :send-cap 7 (rest *run-started*)))
        (is (launch (list :run "22222222-2222-4222-8222-222222222222"
                          :turn nil :sends 0 :send-cap 7)))
        (unchanged-other)
        (store-facts store (list :turn-started :launch *launch-text* :turn "turn-two")
                     (list :send-counted :launch *launch-text* :sends 3)
                     *conversation-changed*)
        (is (launch (list :conversation "0199c1f2-4a5b-7c6d-8e9f-0a1b2c3d4e5f"
                          :turn "turn-two" :sends 3 :send-cap 7)))
        (unchanged-other)
        (store-facts store *run-started*)
        (is (launch (list :run "22222222-2222-4222-8222-222222222222"
                          :conversation nil :turn nil :sends 0 :send-cap nil)))
        (unchanged-other)))))

;;; The log keeps the size of mail, not its text

(test the-log-line-of-a-message-shows-the-size-of-its-text-and-none-of-it
  (let* ((text "héllo wörld ✓ 😀")        ; 15 characters, 22 bytes
         (line (fact-line (message-sent (test-uuid 1) (test-uuid 11) :text text :quiet t))))
    (is (equal (format nil "message-sent ~A message=~S kind=\"message\" text=<22 bytes> quiet=t ~
                            follows=null delivery=~S recipient=~S"
                       *launch-text* (test-uuid 1) (test-uuid 11) *other-launch-text*)
               line))
    (is (null (search text line)))
    (is (null (search "wörld" line)))
    (is (equal (format nil "message-sent ~A text=null" *launch-text*)
               (fact-line (list :message-sent :launch *launch-text* :text nil))))))

(test the-log-line-of-a-claim-keeps-the-case-of-its-refs
  (is (equal (format nil "claim-set ~A role=\"Scout\" refs=(\"SL-005\" \"phase-05\")"
                     *launch-text*)
             (fact-line (list :claim-set :launch *launch-text* :role "Scout"
                                         :refs '("SL-005" "phase-05"))))))

(test the-log-line-of-a-request-shows-the-size-of-its-content-and-result-and-none-of-them
  (let* (;; 50 characters, 53 bytes
         (content "{\"to\":\"postal.3@4242-1797296380\",\"text\":\"héllo ✓\"}")
         ;; 26 characters, 35 bytes
         (result "{\"ok\":true,\"note\":\"日本語 😀\"}")
         (line (fact-line
                (list :request-recorded :launch *launch-text* :request (test-uuid 21)
                                        :type "send" :content content :result result))))
    (is (equal (format nil "request-recorded ~A request=~S type=\"send\" content=<53 bytes> ~
                            result=<35 bytes>"
                       *launch-text* (test-uuid 21))
               line))
    (is (null (search content line)))
    (is (null (search result line)))
    (is (null (search "日本語" line)))
    (is (null (search "héllo" line)))))

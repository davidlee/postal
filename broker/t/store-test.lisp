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
                                               registered_at::text, retired_at::text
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
          :conversation (stored-launch-conversation stored))))

;;; Migrations

(defun write-migration (directory name sql)
  (with-open-file (stream (format nil "~A/~A" directory name)
                          :direction :output :if-exists :supersede)
    (write-string sql stream)))

(defmacro with-migrations ((directory &rest files) &body body)
  "Evaluate BODY with DIRECTORY bound to a new directory that holds FILES, each a list of
a name and SQL."
  `(with-temporary-directory (,directory)
     (loop for (name sql) in (list ,@files)
           do (write-migration ,directory name sql))
     ,@body))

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
        (dolist (fact (list *registered* *run-started* *conversation-changed-again* *launch-retired*))
          (signals error (store-facts store fact))
          (is (equal retired (row *launch-id*))))))))

(test a-fact-needs-its-launch
  (with-test-database (store)
    (dolist (fact (list *run-started* *conversation-changed* *launch-retired* '(:no-such-fact)))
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
                            (follows :null) (notice-of :null) (quiet nil))
  "Insert a row of messages with SQL of the test's own. The defaults make a valid message;
:null leaves a column empty."
  (pomo:execute "insert into messages (id, kind, sender, text, follows, notice_of, quiet)
                 values ($1, $2, $3, $4, $5, $6, $7)"
                id kind sender text follows notice-of quiet))

(defun insert-notice (id notice-of &key (sender :null) (text :null))
  "Insert a valid notice of the message NOTICE-OF, unless a key makes it another kind of row."
  (insert-message id :kind "stranded-notice" :sender sender :text text :notice-of notice-of))

(defun insert-delivery (id message recipient)
  (pomo:execute "insert into deliveries (id, message, recipient) values ($1, $2, $3)"
                id message recipient))

(defun insert-request (launch id &key (type "send") (content "{}") (result "{}"))
  "Insert a row of requests. CONTENT and RESULT are JSON text, or :null."
  (pomo:execute "insert into requests (launch, id, type, content, result)
                 values ($1, $2, $3, $4::text::jsonb, $5::text::jsonb)"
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

(test the-mailbox-migration-creates-its-tables-view-and-index
  (with-test-database (store)
    (is (equal '(1 2) (recorded-migrations)))
    (dolist (table *mailbox-tables*)
      (is (pomo:table-exists-p table) "~A is missing" table))
    (is (equal '("pending_deliveries")
               (pomo:query "select viewname from pg_views where schemaname = 'public'" :column)))
    (is (= 1 (pomo:query "select count(*) from pg_indexes
                          where tablename = 'deliveries' and indexdef like '%(recipient)%'"
                         :single)))))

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
    (with-migrations (first-only (list "0001-launches.sql"
                                       (uiop:read-file-string
                                        (asdf:system-relative-pathname
                                         "postal-broker" "migrations/0001-launches.sql"))))
      (let (before)
        (with-open-store (store name first-only)
          (store-facts store *registered*)
          (setf before (row *launch-id*))
          (is (not (pomo:table-exists-p "messages"))))
        (with-open-store (store name)
          (is (equal '(1 2) (recorded-migrations)))
          (is (equal before (row *launch-id*)))
          (dolist (table *mailbox-tables*)
            (is (pomo:table-exists-p table) "~A is missing" table))))
      (signals newer-database (open-store (connection-arguments name) first-only)))))

;;; The mailbox: facts

(defun message-sent (message delivery &key (launch *launch-text*)
                                        (recipient *other-launch-text*)
                                        (text "hello") quiet follows)
  "A :message-sent fact, as DECIDE returns it, of a message from LAUNCH to RECIPIENT."
  (list :message-sent :launch launch :message message :kind "message" :text text
                      :quiet quiet :follows follows :delivery delivery :recipient recipient))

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
                      from requests where launch = $1 and id = $2"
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
        (is (equal "send" (pomo:query "select type from requests where launch = $1 and id = $2"
                                      *launch-text* id :single)))
        (is (request-recorded-p
             *launch-text* id
             "{\"nested\":{\"note\":\"héllo ✓ 😀\"},\"to\":\"postal.3@4242-1797296380\"}"
             "{ \"note\": \"日本語\", \"delivery\": [1, 2], \"status\": \"sent\" }"))
        (is (equal "héllo ✓ 😀"
                   (pomo:query "select content #>> '{nested,note}' from requests
                                where launch = $1 and id = $2"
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

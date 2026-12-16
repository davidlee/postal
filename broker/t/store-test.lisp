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

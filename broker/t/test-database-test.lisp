(in-package #:postal-broker/tests)
(in-suite :broker)

(defun current-database ()
  (pomo:query "select current_database()" :single))

(defun database-exists-p (name)
  (with-admin-connection ()
    (pomo:query "select exists (select from pg_database where datname = $1)"
                name :single)))

(test each-test-database-is-new-and-empty
  (let ((first (with-test-database ()
                 (pomo:execute "create table leftover ()")
                 (current-database))))
    (with-test-database ()
      (is (string/= first (current-database)))
      (is (zerop (pomo:query "select count(*) from pg_tables
                              where schemaname = 'public'"
                             :single))))))

(test a-test-database-is-dropped-after-use
  (let ((name (with-test-database ()
                (is (database-exists-p (current-database)))
                (current-database))))
    (is (not (database-exists-p name)))))

(test a-test-database-is-dropped-after-an-error
  (let ((name nil))
    (signals simple-error
      (with-test-database ()
        (setf name (current-database))
        (error "The test body failed.")))
    (is (stringp name))
    (is (not (database-exists-p name)))))

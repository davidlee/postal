(in-package #:postal-broker/tests)

;;;; Each test gets a database of its own, dropped afterwards. The cluster is the
;;;; one that `dev-db` runs. Tests never touch its `postal` database, or the
;;;; host's PostgreSQL.

(defun required-env (name)
  (or (uiop:getenvp name)
      (error "~A is not set. Run the tests with `just test`." name)))

(defun call-with-connection (database work)
  "Call WORK connected to DATABASE on the dev cluster, over its Unix socket."
  (let ((cl-postgres:*unix-socket-dir*
          (namestring (uiop:ensure-directory-pathname (required-env "PGHOST")))))
    (pomo:with-connection (list database (required-env "PGUSER") "" :unix
                                :port (parse-integer (required-env "PGPORT")))
      (funcall work))))

(defmacro with-admin-connection (() &body body)
  "Evaluate BODY connected to the cluster's `postgres` database."
  `(call-with-connection "postgres" (lambda () ,@body)))

(defun fresh-database-name ()
  (format nil "postal_test_~(~36R~)" (random (expt 36 12) (make-random-state t))))

(defun call-with-test-database (work)
  (let ((name (fresh-database-name)))
    (with-admin-connection ()
      (pomo:execute (format nil "create database ~A" name)))
    (unwind-protect (call-with-connection name work)
      (with-admin-connection ()
        (pomo:execute (format nil "drop database ~A with (force)" name))))))

(defmacro with-test-database (() &body body)
  "Evaluate BODY connected to a new, empty database, then drop the database."
  `(call-with-test-database (lambda () ,@body)))

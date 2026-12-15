(in-package #:postal-broker/tests)

;;;; Each test gets a database of its own, dropped afterwards. The cluster is the
;;;; one that `dev-db` runs. Tests never touch its `postal` database, or the
;;;; host's PostgreSQL.

(defun required-env (name)
  (or (uiop:getenvp name)
      (error "~A is not set. Run the tests with `just test`." name)))

(defun connection-arguments (database)
  "The arguments to CONNECT for DATABASE on the dev cluster, over its Unix socket."
  (list :database database
        :user (required-env "PGUSER")
        :socket-directory (required-env "PGHOST")
        :port (parse-integer (required-env "PGPORT"))))

(defun call-with-closing (connection work)
  "Call WORK with CONNECTION as Postmodern's current one, then close it."
  (unwind-protect (let ((pomo:*database* connection))
                    (funcall work))
    (close-store connection)))

(defun call-with-connection (database work)
  "Call WORK connected to DATABASE on the dev cluster, without the broker's lock."
  (call-with-closing (apply #'connect (connection-arguments database)) work))

(defmacro with-connection ((database) &body body)
  `(call-with-connection ,database (lambda () ,@body)))

(defmacro with-open-store ((store database &optional (migrations nil migrations-p)) &body body)
  "Evaluate BODY with a store on DATABASE, as STORE and as Postmodern's current connection."
  `(let ((,store (open-store (connection-arguments ,database) ,@(and migrations-p (list migrations)))))
     (call-with-closing ,store (lambda () ,@body))))

(defmacro with-admin-connection (() &body body)
  "Evaluate BODY connected to the cluster's `postgres` database."
  `(with-connection ("postgres") ,@body))

(defun fresh-database-name ()
  (format nil "postal_test_~(~36R~)" (random (expt 36 12) (make-random-state t))))

(defun call-with-empty-database (work)
  (let ((name (fresh-database-name)))
    (with-admin-connection ()
      (pomo:execute (format nil "create database ~A" name)))
    (unwind-protect (funcall work name)
      (with-admin-connection ()
        (pomo:execute (format nil "drop database ~A with (force)" name))))))

(defmacro with-empty-database ((name) &body body)
  "Evaluate BODY with NAME bound to a new, empty database, then drop it."
  `(call-with-empty-database (lambda (,name) ,@body)))

(defmacro with-test-database ((&optional (store (gensym "STORE"))) &body body)
  "Evaluate BODY with a store on a new, migrated database, as STORE and as Postmodern's
current connection. Then drop the database."
  (let ((name (gensym "NAME")))
    `(with-empty-database (,name)
       (with-open-store (,store ,name)
         ,@body))))

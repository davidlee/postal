(in-package #:postal-broker/core/tests)
(in-suite :core)

(defparameter *earlier-run-uuid* "11111111-1111-4111-8111-111111111111")

(defun adapter-hello (&key (run *run-uuid*) (started 100))
  (read-message :hello :set `(("run" . ,(json-string run))
                              ("started" . ,(princ-to-string started)))))

(defun hook-hello (&key (run *run-uuid*))
  (read-message :hello :omit '("instance" "started" "wake")
                       :set `(("run" . ,(json-string run))
                              ("role" . "\"hook\""))))

(defun attached (&rest connections)
  "The set after these connected in order. Each is a list of the connection and, as for
ADAPTER-HELLO, what its hello says."
  (loop with attachments = '()
        for (connection . hello) in connections
        do (setf attachments
                 (attach attachments connection (apply #'adapter-hello hello)))
        finally (return attachments)))

(defun preferred-connection (attachments &key (run *run-uuid*))
  (let ((preferred (preferred-adapter attachments run)))
    (and preferred (attachment-connection preferred))))

(test an-attachment-keeps-its-connection-and-hello
  (let* ((hello (adapter-hello))
         (attachments (attach '() :a hello)))
    (is (= 1 (length attachments)))
    (is (eq :a (attachment-connection (first attachments))))
    (is (eq hello (attachment-hello (first attachments))))))

(test the-latest-started-is-preferred
  (is (eq :b (preferred-connection (attached '(:a :started 100) '(:b :started 200)))))
  (is (eq :a (preferred-connection (attached '(:a :started 200) '(:b :started 100)))))
  (is (eq :b (preferred-connection
              (attached '(:a :started 100) '(:b :started 300) '(:c :started 200))))))

(test between-equals-the-last-to-connect-is-preferred
  (is (eq :b (preferred-connection (attached '(:a :started 100) '(:b :started 100)))))
  (is (eq :b (preferred-connection
              (attached '(:a :started 100) '(:b :started 100) '(:c :started 50))))))

(test an-earlier-runs-adapter-is-never-preferred
  (let* ((earlier `(:a :run ,*earlier-run-uuid* :started 200))
         (alone (attached earlier)))
    (is (connected-p alone))
    (is (null (preferred-connection alone)))
    (is (eq :a (preferred-connection alone :run *earlier-run-uuid*)))
    (is (eq :b (preferred-connection (attached earlier '(:b :started 100)))))
    (is (eq :b (preferred-connection (attached '(:b :started 100) earlier))))))

(test without-adapters-a-launch-is-not-connected
  (is (not (connected-p '())))
  (is (null (preferred-connection '()))))

(test a-hook-does-not-attach
  (is (null (attach '() :hook (hook-hello))))
  (let ((attachments (attached '(:a))))
    (is (equal attachments (attach attachments :hook (hook-hello))))))

(test each-connection-is-one-attachment
  (let ((both (attached '(:a) '(:b)))) ; both hellos name the same instance
    (is (equal '(:b :a) (mapcar #'attachment-connection both)))
    (is (equal '(:b) (mapcar #'attachment-connection (detach both :a))))
    (is (equal '(:a) (mapcar #'attachment-connection (detach both :b))))
    (is (null (detach (detach both :a) :b)))))

(test connections-that-look-alike-are-not-the-same
  (let* ((first (list 1))
         (second (list 1))
         (left (detach (attached (list first) (list second)) first)))
    (is (= 1 (length left)))
    (is (eq second (attachment-connection (first left))))))

(test detaching-an-unknown-connection-changes-nothing
  (let ((attachments (attached '(:a) '(:b))))
    (is (equal attachments (detach attachments :hook))))
  (is (null (detach '() :hook))))

(test the-set-passed-in-is-not-modified
  (let* ((attachments (attached '(:a) '(:b) '(:c)))
         (copy (copy-list attachments)))
    (attach attachments :d (adapter-hello))
    (mapc (lambda (connection) (detach attachments connection)) '(:a :b :c))
    (is (equal copy attachments))))

(in-package #:postal-broker/core/tests)
(in-suite :core)

(defparameter *earlier-run-uuid* "11111111-1111-4111-8111-111111111111")

(defun adapter-hello (&key (run *run-uuid*) (started 100) (wake :conversation))
  (read-message :hello
                :omit (unless wake '("wake"))
                :set `(("run" . ,(json-string run))
                       ("started" . ,(princ-to-string started))
                       ,@(when wake
                           (list (cons "wake"
                                       (json-string
                                        (string-downcase (symbol-name wake)))))))))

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

(test the-last-adapter-to-start-that-can-be-woken-is-chosen
  (is (eq :a (preferred-connection
              (attached '(:a :started 100 :wake :any)
                        '(:b :started 200 :wake nil)))))
  (is (null (preferred-connection
             (attached '(:a :started 100 :wake nil)
                       '(:b :started 200 :wake nil)))))
  (is (eq :a (preferred-connection
              (attached '(:a :started 100 :wake :conversation)
                        '(:b :started 50 :wake :any)))))
  (is (eq :b (preferred-connection
              (attached '(:a :started 100 :wake :conversation)
                        '(:b :started 200 :wake :any)))))
  (is (null (preferred-connection
             (attached (list :a :run *earlier-run-uuid* :started 200 :wake :any)))))
  (is (eq :b (preferred-connection
              (attached (list :a :run *earlier-run-uuid* :started 200 :wake :any)
                        '(:b :started 100 :wake :conversation))))))

(test a-connection-carries-one-hint
  (let* ((attachments (attached '(:a :started 100 :wake :any)
                                '(:b :started 200 :wake :conversation)
                                '(:c :started 50 :wake :any)))
         (original (copy-list attachments))
         (b (find :b attachments :key #'attachment-connection))
         (c (find :c attachments :key #'attachment-connection))
         (with-a (carry-hint attachments :a "hint-1")))
    (is (equal '(:c :b :a) (mapcar #'attachment-connection with-a)))
    (is (eq :a (hint-carrier with-a "hint-1")))
    (is (null (hint-carrier with-a "other")))
    (is (eq b (find :b with-a :key #'attachment-connection)))
    (is (eq c (find :c with-a :key #'attachment-connection)))
    (is (null (hint-carrier attachments "hint-1")))
    (is (equal original attachments))
    (let* ((with-b (carry-hint with-a :b "hint-b"))
           (with-a2 (carry-hint with-b :a "hint-2"))
           (forgot-unknown (forget-hint with-a2 "unknown"))
           (forgot-b (forget-hint with-a2 "hint-b"))
           (forgot-a (forget-hint with-a2 "hint-2")))
      (is (eq :a (hint-carrier with-a2 "hint-2")))
      (is (null (hint-carrier with-a2 "hint-1")))
      (is (eq :b (hint-carrier with-a2 "hint-b")))
      (is (equal '(:c :b :a) (mapcar #'attachment-connection with-a2)))
      (is (eq c (find :c with-a2 :key #'attachment-connection)))
      (is (eq (find :b with-b :key #'attachment-connection)
              (find :b with-a2 :key #'attachment-connection)))
      (is (eq :a (hint-carrier forgot-unknown "hint-2")))
      (is (eq :b (hint-carrier forgot-unknown "hint-b")))
      (is (eq c (find :c forgot-unknown :key #'attachment-connection)))
      (is (null (hint-carrier forgot-b "hint-b")))
      (is (eq :a (hint-carrier forgot-b "hint-2")))
      (is (equal '(:c :b :a) (mapcar #'attachment-connection forgot-b)))
      (is (eq (find :a with-a2 :key #'attachment-connection)
              (find :a forgot-b :key #'attachment-connection)))
      (is (eq c (find :c forgot-b :key #'attachment-connection)))
      (is (null (hint-carrier forgot-a "hint-2")))
      (is (eq :b (hint-carrier forgot-a "hint-b")))
      (is (equal '(:c :b :a) (mapcar #'attachment-connection forgot-a)))
      (is (eq (find :b with-a2 :key #'attachment-connection)
              (find :b forgot-a :key #'attachment-connection)))
      (is (eq c (find :c forgot-a :key #'attachment-connection)))))
  (let* ((attachments (attached '(:a :started 100 :wake :any)))
         (with-hint (carry-hint attachments :a "hint-1"))
         (unknown (carry-hint with-hint :ghost "hint-2")))
    (is (equal '(:a) (mapcar #'attachment-connection unknown)))
    (is (eq :a (hint-carrier unknown "hint-1")))
    (is (null (hint-carrier unknown "hint-2")))
    (is (eq (first with-hint) (first unknown)))
    (is (null (hint-carrier '() "hint-1")))))

(test detach-forgets-the-hint
  (let* ((attachments (carry-hint
                       (carry-hint (attached '(:a :wake :any) '(:b :wake :any))
                                   :a "hint-a")
                       :b "hint-b"))
         (after (detach attachments :a))
         (reattached (attach after :a (adapter-hello))))
    (is (eq :a (hint-carrier attachments "hint-a")))
    (is (null (hint-carrier after "hint-a")))
    (is (eq :b (hint-carrier after "hint-b")))
    (is (null (hint-carrier reattached "hint-a")))
    (is (eq :b (hint-carrier reattached "hint-b")))
    (is (equal '(:a :b) (mapcar #'attachment-connection reattached)))))

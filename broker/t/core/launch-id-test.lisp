(in-package #:postal-broker/core/tests)
(in-suite :core)

(defparameter *safe-launch-ids*
  '(("postal.2@1707857-1797296380" "postal.2" 1707857)
    ("a-1-2@3-4" "a-1-2" 3)
    ("Postal_X.9@00123-00045" "Postal_X.9" 123)
    ("0abc@0-0" "0abc" 0))
  "Texts that are launch IDs, with their names and pids.")

(test a-launch-id-round-trips
  (dolist (entry *safe-launch-ids*)
    (destructuring-bind (text expected-name expected-pid) entry
      (multiple-value-bind (id reason) (parse-launch-id text "/tmp/x")
        (declare (ignore reason))
        (is (typep id 'launch-id))
        (is (string= text (launch-id-text id)))
        (is (string= expected-name (launch-id-name id)))
        (is (eql expected-pid (launch-id-pid id)))
        (is (string= (concatenate 'string "/tmp/x/launches/" text "/postal.sock")
                     (socket-path id "/tmp/x")))))))

(test socket-path-has-one-slash-after-the-directory
  (let ((id (parse-launch-id "a@1-2" "/tmp/x")))
    (is (string= "/tmp/x/launches/a@1-2/postal.sock"
                 (socket-path id "/tmp/x")))
    (is (string= "/tmp/x/launches/a@1-2/postal.sock"
                 (socket-path id "/tmp/x/")))))

(test the-socket-is-in-the-launchs-directory
  (let ((id (parse-launch-id "a@1-2" "/tmp/x")))
    (is (string= "/tmp/x/launches/a@1-2" (launch-directory id "/tmp/x/")))
    (is (string= (format nil "~A/~A" (launch-directory id "/tmp/x") *socket-name*)
                 (socket-path id "/tmp/x")))))

(defparameter *unsafe-launch-ids*
  (list "../../x"
        "../../x@1-2"
        ".hidden@1-2"
        "a b@1-2"
        "@1-2"
        "a@b@1-2"
        "a/b@1-2"
        "a:b@1-2"
        (concatenate 'string (chars 233) "@1-2")
        "a@-2"
        "a@"
        "a@1-"
        "a-1-2"
        "a@12"
        "a@1-2x"
        (concatenate 'string "a@" (chars 1633) "-2")
        (concatenate 'string "a@1-" (chars 1633))
        (concatenate 'string "a@1-2" (chars 10))
        "")
  "Texts that are not launch IDs.")

(test an-unsafe-name-is-refused
  (dolist (text *unsafe-launch-ids*)
    (multiple-value-bind (id reason) (parse-launch-id text "/tmp/x")
      (is (null id))
      (is (stringp reason))
      (is (plusp (length reason))))))

(test a-socket-path-over-107-bytes-is-refused
  (let* ((id "a@1-2")
         (base "/tmp/")
         (dir-80 (concatenate 'string base (make-string 75 :initial-element #\x)))
         (dir-81 (concatenate 'string base (make-string 76 :initial-element #\x)))
         (slash-81 (concatenate 'string base (make-string 75 :initial-element #\x)
                                "/")))
    (multiple-value-bind (parsed reason) (parse-launch-id id dir-80)
      (declare (ignore reason))
      (is (not (null parsed)))
      (is (= 107 (length (socket-path parsed dir-80)))))
    (is (null (parse-launch-id id dir-81)))
    (multiple-value-bind (parsed reason) (parse-launch-id id slash-81)
      (declare (ignore reason))
      (is (not (null parsed)))
      (is (= 107 (length (socket-path parsed slash-81))))
      (is (null (search "//" (socket-path parsed slash-81)))))
    (let* ((char (code-char 233))
           (under (concatenate 'string base
                               (make-string 37 :initial-element char) "x"))
           (over (concatenate 'string base
                              (make-string 38 :initial-element char))))
      (is (= 43 (length under)))
      (is (= 43 (length over)))
      (multiple-value-bind (parsed reason) (parse-launch-id id under)
        (declare (ignore reason))
        (is (not (null parsed))))
      (is (null (parse-launch-id id over))))))

(test launch-id-from-has-the-shape-that-parse-launch-id-has
  (dolist (entry *safe-launch-ids*)
    (destructuring-bind (text name pid) entry
      (let ((id (launch-id-from text)))
        (is (typep id 'launch-id) "~A" text)
        (when (typep id 'launch-id)
          (is (string= text (launch-id-text id)))
          (is (string= name (launch-id-name id)))
          (is (eql pid (launch-id-pid id)))))))
  (dolist (text *unsafe-launch-ids*)
    (is (null (launch-id-from text)) "~S" text)))

(test launch-id-from-ignores-the-length-of-the-socket-path
  (let ((text (format nil "~A@1-2" (make-string 150 :initial-element #\x))))
    (is (typep (launch-id-from text) 'launch-id))
    (is (null (parse-launch-id text "/tmp/x"))
        "parse-launch-id still refuses it for its socket path")))

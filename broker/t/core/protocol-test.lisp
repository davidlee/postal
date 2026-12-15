(in-package #:postal-broker/core/tests)
(in-suite :core)

(defparameter *hello-id* "0d5c2f1a-6b3e-4d7c-9e8f-1a2b3c4d5e6f")
(defparameter *report-id* "91be4d2c-7a8f-4e5b-b1c0-d9e8f7a6b5c4")
(defparameter *instance-uuid* "77aa1c3e-5d0b-4c1f-8a2e-3b9d6f7e8c90")
(defparameter *conversation* "0199c1f2-4a5b-7c6d-8e9f-0a1b2c3d4e5f")

(defparameter *hello-fields*
  `(("type" . "\"hello\"")
    ("id" . ,(json-string *hello-id*))
    ("version" . "1")
    ("run" . ,(json-string *run-uuid*))
    ("role" . "\"adapter\"")
    ("instance" . ,(json-string *instance-uuid*))
    ("started" . "1797296391250")
    ("wake" . "\"conversation\"")))

(defparameter *report-fields*
  `(("type" . "\"report-conversation\"")
    ("id" . ,(json-string *report-id*))
    ("conversation" . ,(json-string *conversation*))))

(defun read-message (kind &key omit set (greeted (eq kind :report)))
  "Read a :HELLO or :REPORT message with changes from the base fields."
  (let ((base (ecase kind (:hello *hello-fields*) (:report *report-fields*))))
    (read-request (utf8-octets (json-object-text base :omit omit :set set))
                  greeted)))

(defun answer-summary (answer)
  "The code (or :OK) and id of ANSWER, as a list."
  (typecase answer
    (protocol-error (list (protocol-error-code answer) (protocol-error-id answer)))
    (request (list :ok (request-id answer)))
    (t (list :not-a-message answer))))

(defun error-message (answer)
  (and (typep answer 'protocol-error) (protocol-error-message answer)))

(test the-first-message-must-be-hello
  (dolist (case
           (list
            (list "report" (read-message :report :greeted nil)
                  (list :hello-required *report-id*))
            (list "report without id" (read-message :report :greeted nil :omit '("id"))
                  (list :hello-required nil))
            (list "missing type" (read-message :report :greeted nil :omit '("type"))
                  (list :hello-required *report-id*))
            (list "number type"
                  (read-message :report :greeted nil :set '(("type" . "1")))
                  (list :hello-required *report-id*))
            (list "unknown type"
                  (read-message :report :greeted nil :set '(("type" . "\"send\"")))
                  (list :hello-required *report-id*))
            (list "hello in upper case"
                  (read-message :hello :set '(("type" . "\"HELLO\"")))
                  (list :hello-required *hello-id*))
            (list "empty object" (read-request (utf8-octets "{}") nil)
                  (list :hello-required nil))))
    (destructuring-bind (name answer expected) case
      (is (equal expected (answer-summary answer))
          "~A: expected ~S, got ~S" name expected (answer-summary answer)))))

(test a-second-hello-is-a-bad-message
  (dolist (case (list
                 (list "same version" nil nil)
                 (list "version 2" nil '(("version" . "2")))
                 (list "version 0" nil '(("version" . "0")))
                 (list "version 1.5" nil '(("version" . "1.5")))
                 (list "without version" '("version") nil)))
    (destructuring-bind (name omit set) case
      (let ((answer (read-message :hello :greeted t :omit omit :set set)))
        (is (equal (list :bad-message *hello-id*) (answer-summary answer))
            "~A: got ~S" name (answer-summary answer))))))

(test any-parsing-condition-is-bad-json
  (dolist (case
           (list
            (list "1e400"
                  (utf8-octets "{\"type\":\"hello\",\"version\":1e400}"))
            (list "invalid UTF-8"
                  (concatenated-octets "{\"type\":\"" '(#xFF) "\"}"))
            (list "two objects" (utf8-octets "{}{}"))
            (list "an array" (utf8-octets "[]"))
            (list "empty" (utf8-octets ""))
            (list "null" (utf8-octets "null"))))
    (destructuring-bind (name octets) case
      (dolist (greeted '(nil t))
        (let ((answer (read-request octets greeted)))
          (is (equal (list :bad-json nil) (answer-summary answer))
              "~A, greeted ~S: got ~S" name greeted (answer-summary answer)))))))

(test an-unknown-field-is-a-bad-message
  (dolist (case
           (list
            (list "adapter hello"
                  (read-message :hello :set '(("foo" . "1")))
                  *hello-id*)
            (list "hook hello"
                  (read-message :hello :omit '("instance" "started" "wake")
                                :set '(("role" . "\"hook\"") ("foo" . "1")))
                  *hello-id*)
            (list "report"
                  (read-message :report :set '(("foo" . "1")))
                  *report-id*)))
    (destructuring-bind (name answer id) case
      (is (equal (list :bad-message id) (answer-summary answer)) "~A" name)
      (is (equal "unknown field: foo" (error-message answer)) "~A" name))))

(test an-error-without-an-id-says-null
  (dolist (case
           (list
            (list "report without id"
                  (read-message :report :omit '("id")) :bad-message)
            (list "hello without id"
                  (read-message :hello :greeted nil :omit '("id")) :bad-message)
            (list "malformed id"
                  (read-message :report :set '(("id" . "\"1\""))) :bad-message)
            (list "upper-case id"
                  (read-message :report
                                :set (list (cons "id"
                                                 (json-string (string-upcase *report-id*)))))
                  :bad-message)
            (list "number id"
                  (read-message :report :set '(("id" . "1"))) :bad-message)
            (list "boolean id"
                  (read-message :report :set '(("id" . "false"))) :bad-message)
            (list "null id"
                  (read-message :report :set '(("id" . "null"))) :bad-message)
            (list "bad JSON" (read-request (utf8-octets "[]") t) :bad-json)))
    (destructuring-bind (name answer code) case
      (is (equal (list code nil) (answer-summary answer))
          "~A: expected ~S, got ~S" name (list code nil) (answer-summary answer))
      (let ((text (sb-ext:octets-to-string (answer-line answer)
                                           :external-format :utf-8)))
        (is (search "\"id\":null" text) "~A: line is ~S" name text)))))

(test version-must-be-the-integer-one
  (let ((answer (read-message :hello :greeted nil)))
    (is (typep answer 'hello))
    (is (equal (list :ok *hello-id*) (answer-summary answer))))
  (dolist (raw '("-1" "0" "2" "1000"))
    (let ((answer (read-message :hello :set (list (cons "version" raw)))))
      (is (equal (list :unsupported-version *hello-id*) (answer-summary answer))
          "version ~A" raw)))
  (dolist (raw '("1.0" "1.5" "\"1\"" "true" "false" "null" "[]" "{}"))
    (let ((answer (read-message :hello :set (list (cons "version" raw)))))
      (is (equal (list :bad-message *hello-id*) (answer-summary answer))
          "version ~A" raw)
      (is (search "version" (or (error-message answer) ""))
          "version ~A" raw)))
  (let ((answer (read-message :hello :omit '("version"))))
    (is (equal (list :bad-message *hello-id*) (answer-summary answer)))
    (is (equal "missing field: version" (error-message answer)))))

(test id-run-and-instance-are-lower-case-uuids
  (dolist (case (list (list :hello "run" *hello-id*)
                      (list :hello "instance" *hello-id*)
                      (list :report "id" *report-id*)
                      (list :hello "id" *hello-id*)))
    (destructuring-bind (kind field base-id) case
      (let ((id (if (string= field "id") *run-uuid* base-id))
            (raw (json-string *run-uuid*)))
        (let ((answer (read-message kind :set (list (cons field raw)))))
          (is (equal (list :ok id) (answer-summary answer))
              "~A ~A accepted" kind field)))
      (dolist (bad (list (json-string (string-upcase *run-uuid*))
                         (json-string "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5")
                         (json-string "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e0")
                         (json-string "5f0c6a52x8f0e-4b7e-9a55-0d5b7c1f2f5e")
                         "1" "true" "false" "null" "[]" "{}"))
        (let* ((answer (read-message kind :set (list (cons field bad))))
               (expected-id (if (string= field "id") nil base-id)))
          (is (equal (list :bad-message expected-id) (answer-summary answer))
              "~A ~A value ~A" kind field bad)
          (is (search field (or (error-message answer) ""))
              "~A ~A value ~A" kind field bad)))
      (let* ((answer (read-message kind :omit (list field)))
             (expected-id (if (string= field "id") nil base-id)))
        (is (equal (list :bad-message expected-id) (answer-summary answer))
            "~A ~A missing" kind field)))))

(test role-is-adapter-or-hook
  (let ((answer (read-message :hello :greeted nil)))
    (is (typep answer 'hello))
    (is (eq :adapter (and (typep answer 'hello) (hello-role answer)))))
  (let ((answer (read-message :hello :greeted nil :omit '("instance" "started" "wake")
                              :set '(("role" . "\"hook\"")))))
    (is (typep answer 'hello))
    (is (eq :hook (and (typep answer 'hello) (hello-role answer))))
    (is (null (and (typep answer 'hello) (hello-instance answer))))
    (is (null (and (typep answer 'hello) (hello-started answer))))
    (is (null (and (typep answer 'hello) (hello-wake answer)))))
  (dolist (raw (list "\"Adapter\"" "\"admin\"" "\"\"" "1" "true" "false" "null"))
    (let ((answer (read-message :hello :set (list (cons "role" raw)))))
      (is (equal (list :bad-message *hello-id*) (answer-summary answer))
          "role ~A" raw)
      (is (search "role" (or (error-message answer) "")) "role ~A" raw)))
  (let ((answer (read-message :hello :omit '("role"))))
    (is (equal (list :bad-message *hello-id*) (answer-summary answer)))
    (is (equal "missing field: role" (error-message answer)))))

(test started-is-a-non-negative-integer
  (dolist (raw '("0" "1797296391250" "999999999999999999999999"))
    (let ((answer (read-message :hello :set (list (cons "started" raw)))))
      (is (typep answer 'hello) "started ~A" raw)
      (is (equal (parse-integer raw)
                 (and (typep answer 'hello) (hello-started answer)))
          "started ~A" raw)))
  (dolist (raw '("-1" "0.0" "1.5" "\"0\"" "true" "false" "null" "[]" "{}"))
    (let ((answer (read-message :hello :set (list (cons "started" raw)))))
      (is (equal (list :bad-message *hello-id*) (answer-summary answer))
          "started ~A" raw)
      (is (search "started" (or (error-message answer) ""))
          "started ~A" raw))))

(test wake-is-any-conversation-or-missing
  (dolist (case (list (list "\"any\"" :any)
                      (list "\"conversation\"" :conversation)))
    (destructuring-bind (raw expected) case
      (let ((answer (read-message :hello :set (list (cons "wake" raw)))))
        (is (typep answer 'hello) "wake ~A" raw)
        (is (eq expected (and (typep answer 'hello) (hello-wake answer)))
            "wake ~A" raw))))
  (let ((answer (read-message :hello :omit '("wake"))))
    (is (typep answer 'hello))
    (is (null (and (typep answer 'hello) (hello-wake answer)))))
  (dolist (raw (list "\"never\"" "\"Any\"" "\"CONVERSATION\"" "\"\""
                     "1" "true" "false" "null" "[]" "{}"))
    (let ((answer (read-message :hello :set (list (cons "wake" raw)))))
      (is (equal (list :bad-message *hello-id*) (answer-summary answer))
          "wake ~A" raw)
      (is (search "wake" (or (error-message answer) "")) "wake ~A" raw))))

(test conversation-is-a-clean-string-of-one-to-200-characters
  (let ((astral (make-string 200 :initial-element (code-char #x1F600))))
    (dolist (value (list "x" (make-string 200 :initial-element #\x)
                         astral (chars #xE9 #x20AC #x1F600) "a b"))
      (let ((answer (read-message :report
                                  :set (list (cons "conversation"
                                                   (json-string value))))))
        (is (typep answer 'report-conversation) "conversation ~S" value)
        (is (equal value
                   (and (typep answer 'report-conversation)
                        (report-conversation-conversation answer)))
            "conversation ~S" value))))
  (let ((too-long (make-string 201 :initial-element #\x))
        (too-long-astral (make-string 201 :initial-element (code-char #x1F600))))
    (dolist (value (append (list "" too-long too-long-astral)
                           (mapcar (lambda (code) (chars 97 code 98))
                                   '(0 1 10 31 127 159))))
      (let ((answer (read-message :report
                                  :set (list (cons "conversation"
                                                   (json-string value))))))
        (is (equal (list :bad-message *report-id*) (answer-summary answer))
            "conversation length ~D" (length value))
        (is (search "conversation" (or (error-message answer) ""))
            "conversation length ~D" (length value)))))
  (dolist (raw '("1" "true" "false" "null" "[]" "{}"))
    (let ((answer (read-message :report :set (list (cons "conversation" raw)))))
      (is (equal (list :bad-message *report-id*) (answer-summary answer))
          "conversation ~A" raw)))
  (let ((answer (read-message :report :omit '("conversation"))))
    (is (equal (list :bad-message *report-id*) (answer-summary answer)))
    (is (equal "missing field: conversation" (error-message answer)))))

(test type-is-a-known-clean-string
  (is (typep (read-message :hello :greeted nil) 'hello))
  (is (typep (read-message :report) 'report-conversation))
  (dolist (raw '("\"send\"" "\"Report-Conversation\"" "\"HELLO\"" "\"\""
                 "\"send\\u0001\""))
    (let ((answer (read-message :report :set (list (cons "type" raw)))))
      (is (equal (list :unknown-type *report-id*) (answer-summary answer))
          "type ~A" raw)))
  (dolist (raw '("1" "true" "false" "null" "[]" "{}"))
    (let ((answer (read-message :report :set (list (cons "type" raw)))))
      (is (equal (list :bad-message *report-id*) (answer-summary answer))
          "type ~A" raw)
      (is (equal "bad value in field: type" (error-message answer)) "type ~A" raw)))
  (let ((answer (read-message :report :omit '("type"))))
    (is (equal (list :bad-message *report-id*) (answer-summary answer)))
    (is (equal "missing field: type" (error-message answer)))))

(test null-and-false-are-bad-in-every-field
  (dolist (kind '(:hello :report))
    (dolist (field (if (eq kind :hello)
                       '("type" "id" "version" "run" "role"
                         "instance" "started" "wake")
                       '("type" "id" "conversation")))
      (dolist (raw '("null" "false"))
        (let* ((greeted (or (eq kind :report) (string= field "type")))
               (answer (read-message kind :greeted greeted
                                     :set (list (cons field raw))))
               (expected-id (if (string= field "id")
                                nil
                                (if (eq kind :hello) *hello-id* *report-id*))))
          (is (equal (list :bad-message expected-id) (answer-summary answer))
              "~A ~A = ~A" kind field raw)
          (is (search field (or (error-message answer) ""))
              "~A ~A = ~A" kind field raw))))))

(test nul-in-every-string-field-is-refused
  (let ((raw "\"a\\u0000b\""))
    (dolist (field '("id" "run" "role" "instance" "wake"))
      (let* ((answer (read-message :hello :set (list (cons field raw))))
             (expected-id (if (string= field "id") nil *hello-id*)))
        (is (equal (list :bad-message expected-id) (answer-summary answer))
            "hello field ~A" field)))
    (let ((answer (read-message :report :set (list (cons "type" raw)))))
      (is (equal (list :bad-message *report-id*) (answer-summary answer))
          "type"))
    (let ((answer (read-message :report :set (list (cons "conversation" raw)))))
      (is (equal (list :bad-message *report-id*) (answer-summary answer))
          "conversation"))
    (let* ((nul-name (concatenate 'string "fo" (chars 0) "o"))
           (answer (read-message :hello :set (list (cons nul-name "1")))))
      (is (equal (list :bad-message *hello-id*) (answer-summary answer))
          "field name with NUL"))))

(test a-hook-refuses-instance-started-and-wake
  (dolist (case (list (list "instance" (json-string *instance-uuid*))
                      (list "started" "1797296391250")
                      (list "wake" "\"conversation\"")))
    (destructuring-bind (field raw) case
      (let ((answer (read-message :hello :omit '("instance" "started" "wake")
                                  :set `(("role" . "\"hook\"") (,field . ,raw)))))
        (is (equal (list :bad-message *hello-id*) (answer-summary answer))
            "hook ~A" field)
        (is (equal (format nil "unknown field: ~A" field) (error-message answer))
            "hook ~A" field)))))

(test adapter-requires-instance-and-started
  (dolist (field '("instance" "started"))
    (let ((answer (read-message :hello :omit (list field))))
      (is (equal (list :bad-message *hello-id*) (answer-summary answer)) field)
      (is (equal (format nil "missing field: ~A" field) (error-message answer))
          field))))

(test another-version-with-unknown-fields-is-still-unsupported-version
  (dolist (case (list
                 (list "known id" nil "2" *hello-id*)
                 (list "no id" '("id" "run" "role" "instance" "started" "wake")
                       "2" nil)
                 (list "version 0" nil "0" *hello-id*)))
    (destructuring-bind (name omit raw expected-id) case
      (let ((answer
              (read-message :hello :omit omit
                            :set (list (cons "version" raw) '("foo" . "1")))))
        (is (equal (list :unsupported-version expected-id)
                   (answer-summary answer))
            "~A: got ~S" name (answer-summary answer))))))

(test each-error-code-closes-or-not
  (let ((table '((:hello-required . t)
                 (:unsupported-version . t)
                 (:too-long . t)
                 (:bad-json . t)
                 (:retired . t)
                 (:too-many-connections . t)
                 (:unknown-type . nil)
                 (:bad-message . nil)
                 (:old-run . nil)
                 (:internal . nil))))
    (is (= 10 (length table)))
    (dolist (entry table)
      (let* ((code (car entry))
             (expected (cdr entry))
             (problem (make-protocol-error code "x" *report-id*)))
        (is (eq expected (closes-connection-p problem))
            "~A expected ~A" code expected)))))

(test an-unknown-code-signals-an-error
  (let ((code (intern "NOT-A-CODE" :keyword)))
    (signals error (make-protocol-error code "x"))
    (signals error (closes-connection-p (make-protocol-error code "x")))))

(test a-valid-adapter-hello-reads-its-fields
  (let ((answer (read-message :hello :greeted nil)))
    (is (typep answer 'hello))
    (when (typep answer 'hello)
      (is (equal *hello-id* (request-id answer)))
      (is (equal *run-uuid* (hello-run answer)))
      (is (eq :adapter (hello-role answer)))
      (is (equal *instance-uuid* (hello-instance answer)))
      (is (eql 1797296391250 (hello-started answer)))
      (is (eq :conversation (hello-wake answer))))))

(test a-valid-report-reads-its-fields
  (let ((answer (read-message :report)))
    (is (typep answer 'report-conversation))
    (when (typep answer 'report-conversation)
      (is (equal *report-id* (request-id answer)))
      (is (equal *conversation*
                 (report-conversation-conversation answer))))))

(test every-answer-is-one-line-with-designed-field-order
  (let* ((message (concatenate 'string "unknown field: \""
                               (chars #xE9) "\\" (chars 10) (chars #x1F600) "\""))
         (problem (make-protocol-error :bad-message message *report-id*))
         (result (hello-result *hello-id* "postal.2@1707857-1797296380")))
    (dolist (case (list (list "error" (answer-line problem)
                              '("\"type\"" "\"id\"" "\"code\"" "\"message\""))
                        (list "result" (answer-line result)
                              '("\"type\"" "\"id\"" "\"value\""))))
      (destructuring-bind (name line keys) case
        (let ((text (sb-ext:octets-to-string line :external-format :utf-8)))
          (is (not (find (code-char 10) text)) "~A has newline: ~S" name text)
          (is (not (find (code-char 13) text)) "~A has return: ~S" name text)
          (let ((positions (mapcar (lambda (key) (search key text)) keys)))
            (is (every #'identity positions) "~A missing fields: ~S" name text)
            (when (every #'identity positions)
              (is (apply #'< positions) "~A field order: ~S" name text)))
          (let ((object (read-object line)))
            (is (hash-table-p object) "~A not JSON: ~S" name text)
            (when (hash-table-p object)
              (if (string= name "error")
                  (progn
                    (is (equal "error" (gethash "type" object)))
                    (is (string= "bad-message" (gethash "code" object)))
                    (is (string= message (gethash "message" object))))
                  (progn
                    (is (equal "result" (gethash "type" object)))
                    (let ((value (gethash "value" object)))
                      (is (hash-table-p value))
                      (is (equal "postal.2@1707857-1797296380"
                                 (and (hash-table-p value)
                                      (gethash "launch" value))))))))))))))

(test the-id-is-repeated
  (dolist (case (list
                 (list "hello result"
                       (hello-result *hello-id* "postal.2@1707857-1797296380")
                       *hello-id*)
                 (list "report result" (report-result *report-id*) *report-id*)
                 (list "error"
                       (make-protocol-error :unknown-type "unknown type: send"
                                            *report-id*)
                       *report-id*)))
    (destructuring-bind (name answer id) case
      (let ((object (read-object (answer-line answer))))
        (is (hash-table-p object) "~A: ~S" name object)
        (is (equal id (and (hash-table-p object) (gethash "id" object)))
            "~A" name)))))

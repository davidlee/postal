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

(defparameter *mail-id* "3c9e7a10-52d4-4b8f-a1e6-7d2f0c4b8a95")
(defparameter *delivery-uuid* "b7a1f0e2-9c34-4d58-8e21-6f5a3c9d0b47")
(defparameter *message-uuid* "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02")
(defparameter *peer-launch* "worker@1707900-1797296400")
(defparameter *launch-owner* (launch-id-from *peer-launch*)
  "A launch ID, the owner of the launch socket in the protocol tests.")

(defparameter *mail-kinds*
  '(:list-agents :self-identify :send :inbox :reply :ack :status)
  "The kinds of the requests that the mailbox adds, which are all of a greeted connection.")

(defparameter *mail-base-fields*
  `((:list-agents ("type" . "\"list-agents\"") ("id" . ,(json-string *mail-id*)))
    (:self-identify ("type" . "\"self-identify\"") ("id" . ,(json-string *mail-id*))
     ("conversation" . ,(format nil "{\"id\":~A}" (json-string *conversation*))))
    (:send ("type" . "\"send\"") ("id" . ,(json-string *mail-id*))
     ("to" . ,(json-string *peer-launch*)) ("text" . "\"Please review.\""))
    (:inbox ("type" . "\"inbox\"") ("id" . ,(json-string *mail-id*)))
    (:reply ("type" . "\"reply\"") ("id" . ,(json-string *mail-id*))
     ("delivery" . ,(json-string *delivery-uuid*)) ("text" . "\"Thanks.\""))
    (:ack ("type" . "\"ack\"") ("id" . ,(json-string *mail-id*))
     ("deliveries" . ,(format nil "[~A]" (json-string *delivery-uuid*))))
    (:status ("type" . "\"status\"") ("id" . ,(json-string *mail-id*))
     ("message" . ,(json-string *message-uuid*))))
  "The valid fields of the smallest request of each new kind.")

(defparameter *new-request-base-fields*
  `((:queues ("type" . "\"queues\"") ("id" . ,(json-string *mail-id*)))
    (:thread ("type" . "\"thread\"") ("id" . ,(json-string *mail-id*)))
    (:tail ("type" . "\"tail\"") ("id" . ,(json-string *mail-id*)))
    (:cap ("type" . "\"cap\"") ("id" . ,(json-string *mail-id*))
     ("launch" . ,(json-string *peer-launch*))))
  "The valid fields of the smallest request of each phase 2 kind.")

(defparameter *wake-id* "6b1f3a92-0c5d-4e7a-8b26-f4d1c9e07a53")
(defparameter *turn-uuid* "0199c201-3d4e-7f50-9a6b-1c2d3e4f5a6b")

(defparameter *turn-fields*
  `(("type" . "\"report-turn\"")
    ("id" . ,(json-string *report-id*))
    ("conversation" . ,(json-string *conversation*))
    ("turn" . ,(json-string *turn-uuid*))))

(defparameter *notice-fields*
  `(("type" . "\"report-notice\"")
    ("id" . ,(json-string *report-id*))
    ("deliveries" . ,(format nil "[~A,~A]" (json-string *delivery-uuid*)
                             (json-string *message-uuid*)))))

(defparameter *outcome-fields*
  `(("type" . "\"result\"")
    ("id" . ,(json-string *wake-id*))
    ("value" . "{\"outcome\":\"requested\"}"))
  "A result that answers a wake.")

(defparameter *wake-error-fields*
  `(("type" . "\"error\"")
    ("id" . ,(json-string *wake-id*))
    ("code" . "\"unknown-type\"")
    ("message" . "\"unknown type: wake\""))
  "An error that answers a wake, as today's client sends it.")

(defparameter *rally-id* "3f9a21c0-5d4e-4b7a-9c18-e6a0d2b4f813")
(defparameter *attempt-id* "a41c7e92-0b3d-4f65-8d1a-7c9e2f5b6a30")

(defparameter *rally-base-fields*
  `((:rally-open ("type" . "\"rally-open\"") ("id" . ,(json-string *mail-id*))
     ("with" . ,(json-string *peer-launch*)))
    (:rally-close ("type" . "\"rally-close\"") ("id" . ,(json-string *mail-id*))
     ("rally" . ,(json-string *rally-id*)))
    (:rally-show ("type" . "\"rally-show\"") ("id" . ,(json-string *mail-id*)))
    (:stop-check ("type" . "\"stop-check\"") ("id" . ,(json-string *mail-id*))
     ("attempt" . ,(json-string *attempt-id*)))
    (:report-interrupt ("type" . "\"report-interrupt\"") ("id" . ,(json-string *mail-id*))
     ("turn" . ,(json-string *turn-uuid*)))
    (:rally-stop ("type" . "\"rally-stop\"") ("id" . ,(json-string *mail-id*))
     ("rally" . ,(json-string *rally-id*))))
  "The valid fields of the smallest request of each rally kind.")

(defun base-fields (kind)
  (ecase kind
    (:hello *hello-fields*)
    (:report *report-fields*)
    (:report-turn *turn-fields*)
    (:report-notice *notice-fields*)
    (:wake-result *outcome-fields*)
    (:wake-error *wake-error-fields*)
    ((:list-agents :self-identify :send :inbox :reply :ack :status)
     (rest (assoc kind *mail-base-fields*)))
    ((:queues :thread :tail :cap)
     (rest (assoc kind *new-request-base-fields*)))
    ((:rally-open :rally-close :rally-show :stop-check :report-interrupt :rally-stop)
     (rest (assoc kind *rally-base-fields*)))))

(defun base-id (kind)
  "The id of the request that READ-MESSAGE builds of KIND."
  (ecase kind
    (:hello *hello-id*)
    (:report *report-id*)
    ((:report-turn :report-notice) *report-id*)
    ((:wake-result :wake-error) *wake-id*)
    ((:list-agents :self-identify :send :inbox :reply :ack :status) *mail-id*)
    ((:queues :thread :tail :cap) *mail-id*)
    ((:rally-open :rally-close :rally-show :stop-check :report-interrupt :rally-stop)
     *mail-id*)))

(defun read-message (kind &key omit set (owner *launch-owner*)
                              (role (unless (eq kind :hello) :adapter)))
  "Read a message of KIND, :HELLO, :REPORT, :REPORT-TURN, :REPORT-NOTICE, :WAKE-RESULT,
:WAKE-ERROR (an error that answers a wake), one of *MAIL-KINDS* or a phase 2 request,
with changes from its base fields. OWNER is the socket's owner (a launch ID, :HUMAN or
:ADMIN); ROLE is the connection's role before this line, NIL before a hello."
  (read-request (utf8-octets (json-object-text (base-fields kind) :omit omit :set set))
                owner role))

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
            (list "report" (read-message :report :role nil)
                  (list :hello-required *report-id*))
            (list "report without id" (read-message :report :role nil :omit '("id"))
                  (list :hello-required nil))
            (list "missing type" (read-message :report :role nil :omit '("type"))
                  (list :hello-required *report-id*))
            (list "number type"
                  (read-message :report :role nil :set '(("type" . "1")))
                  (list :hello-required *report-id*))
            (list "unknown type"
                  (read-message :report :role nil :set '(("type" . "\"no-such-type\"")))
                  (list :hello-required *report-id*))
            (list "hello in upper case"
                  (read-message :hello :set '(("type" . "\"HELLO\"")))
                  (list :hello-required *hello-id*))
            (list "empty object" (read-request (utf8-octets "{}") *launch-owner* nil)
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
      (let ((answer (read-message :hello :role :adapter :omit omit :set set)))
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
      (dolist (role (list nil :adapter))
        (let ((answer (read-request octets *launch-owner* role)))
          (is (equal (list :bad-json nil) (answer-summary answer))
              "~A, role ~S: got ~S" name role (answer-summary answer)))))))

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
                  (read-message :hello :role nil :omit '("id")) :bad-message)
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
            (list "bad JSON" (read-request (utf8-octets "[]") *launch-owner* :adapter)
                  :bad-json)))
    (destructuring-bind (name answer code) case
      (is (equal (list code nil) (answer-summary answer))
          "~A: expected ~S, got ~S" name (list code nil) (answer-summary answer))
      (let ((text (sb-ext:octets-to-string (message-line answer)
                                           :external-format :utf-8)))
        (is (search "\"id\":null" text) "~A: line is ~S" name text)))))

(test version-must-be-the-integer-one
  (let ((answer (read-message :hello :role nil)))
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
  (let ((answer (read-message :hello :role nil)))
    (is (typep answer 'hello))
    (is (eq :adapter (and (typep answer 'hello) (hello-role answer)))))
  (let ((answer (read-message :hello :role nil :omit '("instance" "started" "wake")
                              :set '(("role" . "\"hook\"")))))
    (is (typep answer 'hello))
    (is (eq :hook (and (typep answer 'hello) (hello-role answer))))
    (is (null (and (typep answer 'hello) (hello-instance answer))))
    (is (null (and (typep answer 'hello) (hello-started answer))))
    (is (null (and (typep answer 'hello) (hello-wake answer)))))
  (dolist (raw (list "\"Adapter\"" "\"\"" "1" "true" "false" "null"))
    (let ((answer (read-message :hello :set (list (cons "role" raw)))))
      (is (equal (list :bad-message *hello-id*) (answer-summary answer))
          "role ~A" raw)
      (is (search "role" (or (error-message answer) "")) "role ~A" raw)))
  (dolist (role (list "human" "admin"))
    (let* ((answer (read-message :hello
                                 :omit '("run" "instance" "started" "wake")
                                 :set (list (cons "role"
                                                  (json-string role)))))
           (message (or (error-message answer) "")))
      (is (equal (list :bad-message *hello-id*) (answer-summary answer))
          "role ~A on a launch socket" role)
      (is (search role message) "role ~A is named: ~A" role message)
      (is (search "socket" message) "role ~A owner reason: ~A" role message)
      (is (null (search "bad value in field: role" message))
          "role ~A is refused for the owner, not as an unknown role: ~A" role message)))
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
  (is (typep (read-message :hello :role nil) 'hello))
  (is (typep (read-message :report) 'report-conversation))
  (dolist (raw '("\"no-such-type\"" "\"Report-Conversation\"" "\"HELLO\"" "\"\""
                 "\"SEND\"" "\"Inbox\"" "\"no-such-type\\u0001\""))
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
        (let* ((role (if (or (eq kind :report) (string= field "type"))
                         :adapter
                         nil))
               (answer (read-message kind :role role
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
                 (:wrong-socket . nil)
                 (:no-such-name . nil)
                 (:ambiguous-name . nil)
                 (:ambiguous-id . nil)
                 (:old-run . nil)
                 (:internal . nil)
                 (:no-such-launch . nil)
                 (:name-reused . nil)
                 (:recipient-retired . nil)
                 (:follows-unknown . nil)
                 (:not-yours . nil)
                 (:not-replyable . nil)
                 (:sender-retired . nil)
                 (:request-conflict . nil)
                 (:field-too-long . nil)
                 (:cap-reached . nil)
                 (:rally-busy . nil)
                 (:jail-upwards . nil)
                 (:no-such-referee . nil)
                 (:worktree-differs . nil)
                 (:other-project . nil)
                 (:no-such-rally . nil)
                 (:rally-ended . nil))))
    (is (= 31 (length table)))
    (is (= (length postal-broker/core/protocol::*error-codes*) (length table))
        "the table lists every code that the protocol has")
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
  (let ((answer (read-message :hello :role nil)))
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
    (dolist (case (list (list "error" (message-line problem)
                              '("\"type\"" "\"id\"" "\"code\"" "\"message\""))
                        (list "result" (message-line result)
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
                       (make-protocol-error :unknown-type "unknown type: no-such-type"
                                            *report-id*)
                       *report-id*)))
    (destructuring-bind (name answer id) case
      (let ((object (read-object (message-line answer))))
        (is (hash-table-p object) "~A: ~S" name object)
        (is (equal id (and (hash-table-p object) (gethash "id" object)))
            "~A" name)))))

;;; The mailbox requests

(defun filled-string (count &optional (character #\x))
  (make-string count :initial-element character))

(defun chars-after (count code)
  "A string of COUNT letters and then the character with CODE."
  (concatenate 'string (filled-string count) (chars code)))

(defun json-array (raws)
  "The JSON array of the JSON texts RAWS."
  (format nil "[~{~A~^,~}]" raws))

(defun json-strings (strings)
  "STRINGS as a JSON array of strings."
  (json-array (mapcar #'json-string strings)))

(defun json-of (value)
  "VALUE as JSON text: a string, or a list of strings."
  (if (stringp value) (json-string value) (json-strings value)))

(defun distinct-uuids (count)
  "COUNT different lower case UUIDs."
  (loop for index from 1 to count
        collect (format nil "~(~8,'0x~)-0000-4000-8000-~(~12,'0x~)" index index)))

(defun raw-fields (&rest names-and-raws)
  "An alist of field names and the JSON text of their values, to :SET in READ-MESSAGE."
  (loop for (name raw) on names-and-raws by #'cddr
        collect (cons name raw)))

(defun refusal (answer)
  "The code, message and id of the protocol-error ANSWER, else :ACCEPTED and its type."
  (if (typep answer 'protocol-error)
      (list (protocol-error-code answer) (protocol-error-message answer)
            (protocol-error-id answer))
      (list :accepted (type-of answer))))

(defun slots-of (request)
  "The id and every slot of a mailbox REQUEST, in constructor order. A recipient that
is a launch ID is its text."
  (etypecase request
    (list-agents (list (request-id request) (list-agents-all request)))
    (self-identify (list (request-id request) (self-identify-conversation request)
                         (self-identify-role request) (self-identify-summary request)
                         (self-identify-refs request)))
    (send (let ((to (send-to request)))
            (list (request-id request) (if (typep to 'launch-id) (launch-id-text to) to)
                  (send-text request) (send-quiet request) (send-follows request))))
    (inbox (list (request-id request)))
    (reply (list (request-id request) (reply-delivery request) (reply-text request)))
    (ack (list (request-id request) (ack-deliveries request)))
    (status (list (request-id request) (status-message request)))))

(defun content-of (kind &key omit set)
  "The recorded content of the request that READ-MESSAGE makes of KIND."
  (recorded-request-content (read-message kind :omit omit :set set)))

(defun content-keys (content)
  (sort (loop for key being the hash-keys of content collect key) #'string<))

(test a-valid-mail-request-reads-every-slot
  (let ((cases
          `(("list-agents" :list-agents list-agents () (,*mail-id* nil))
            ("list-agents all" :list-agents list-agents ,(raw-fields "all" "true")
             (,*mail-id* t))
            ("list-agents not all" :list-agents list-agents ,(raw-fields "all" "false")
             (,*mail-id* nil))
            ("self-identify" :self-identify self-identify ()
             (,*mail-id* ,*conversation* :unchanged :unchanged :unchanged))
            ("self-identify current" :self-identify self-identify
             ,(raw-fields "conversation" "{\"current\":true}")
             (,*mail-id* :current :unchanged :unchanged :unchanged))
            ("self-identify with every field" :self-identify self-identify
             ,(raw-fields "role" "\"reviewer\"" "summary" "\"checking SL-005\""
                          "refs" "[\"SL-005\",\"PHASE-03\"]")
             (,*mail-id* ,*conversation* "reviewer" "checking SL-005"
                         ("SL-005" "PHASE-03")))
            ("self-identify with null" :self-identify self-identify
             ,(raw-fields "role" "null" "summary" "null" "refs" "null")
             (,*mail-id* ,*conversation* nil nil nil))
            ("self-identify with empty refs" :self-identify self-identify
             ,(raw-fields "refs" "[]")
             (,*mail-id* ,*conversation* :unchanged :unchanged nil))
            ("self-identify with empty strings" :self-identify self-identify
             ,(raw-fields "role" "\"\"" "summary" "\"\"" "refs" "[\"\"]")
             (,*mail-id* ,*conversation* "" "" ("")))
            ("send" :send send () (,*mail-id* ,*peer-launch* "Please review." nil nil))
            ("send to human" :send send ,(raw-fields "to" "\"human\"")
             (,*mail-id* :human "Please review." nil nil))
            ("send quiet" :send send ,(raw-fields "quiet" "true")
             (,*mail-id* ,*peer-launch* "Please review." t nil))
            ("send not quiet" :send send ,(raw-fields "quiet" "false")
             (,*mail-id* ,*peer-launch* "Please review." nil nil))
            ("send following" :send send
             ,(raw-fields "follows" (json-string *message-uuid*))
             (,*mail-id* ,*peer-launch* "Please review." nil ,*message-uuid*))
            ("inbox" :inbox inbox () (,*mail-id*))
            ("reply" :reply reply () (,*mail-id* ,*delivery-uuid* "Thanks."))
            ("ack" :ack ack () (,*mail-id* (,*delivery-uuid*)))
            ("ack of none" :ack ack ,(raw-fields "deliveries" "[]") (,*mail-id* nil))
            ("ack with a repeat" :ack ack
             ,(raw-fields "deliveries" (json-strings (list *delivery-uuid* *message-uuid*
                                                           *delivery-uuid*)))
             (,*mail-id* (,*delivery-uuid* ,*message-uuid* ,*delivery-uuid*)))
            ("status" :status status () (,*mail-id* ,*message-uuid*)))))
    (dolist (case cases)
      (destructuring-bind (name kind type set expected) case
        (let ((answer (read-message kind :set set)))
          (is (typep answer type) "~A: ~S" name (refusal answer))
          (when (typep answer type)
            (is (equal expected (slots-of answer)) "~A: ~S" name (slots-of answer))))))))

(defparameter *limit-cases*
  (let ((astral (code-char #x1F600)))
    `((:self-identify "role" ,(filled-string 64) ,(filled-string 65))
      (:self-identify "role" ,(filled-string 64 astral) ,(filled-string 65 astral))
      (:self-identify "summary" ,(filled-string 200) ,(filled-string 201))
      (:self-identify "summary" ,(filled-string 200 astral) ,(filled-string 201 astral))
      (:self-identify "refs" ,(make-list 16 :initial-element "r")
       ,(make-list 17 :initial-element "r"))
      (:self-identify "refs" ,(list "a" (filled-string 200) "b")
       ,(list "a" (filled-string 201) "b"))
      (:self-identify "refs" ,(list (filled-string 200 astral))
       ,(list "a" (filled-string 201 astral)))
      ,@(loop for kind in '(:send :reply)
              append `((,kind "text" ,(filled-string 65536) ,(filled-string 65537))
                       (,kind "text" ,(filled-string 32768 (code-char #xE9))
                              ,(filled-string 32769 (code-char #xE9)))
                       (,kind "text" ,(filled-string 21845 (code-char #x20AC))
                              ,(filled-string 21846 (code-char #x20AC)))
                       (,kind "text" ,(filled-string 16384 astral)
                              ,(filled-string 16385 astral))
                       (,kind "text" ,(chars-after 65534 #xE9)
                              ,(chars-after 65535 #xE9))))
      (:ack "deliveries" ,(distinct-uuids 100) ,(distinct-uuids 101))))
  "Each limit as (kind field value-at-the-limit value-one-over). A list is an array.")

(test a-field-at-its-limit-is-read-and-one-over-is-field-too-long
  (loop for (kind field at over) in *limit-cases*
        do (let ((answer (read-message kind :set (raw-fields field (json-of at)))))
             (is (not (typep answer 'protocol-error))
                 "~A ~A at its limit: ~S" kind field (refusal answer)))
           (is (equal (list :field-too-long (format nil "field too long: ~A" field)
                            (base-id kind))
                      (refusal (read-message kind :set (raw-fields field (json-of over)))))
               "~A ~A one over" kind field)))

(test a-field-over-its-limit-and-badly-formed-is-bad-message
  (let ((too-many-refs (append (make-list 16 :initial-element "\"r\"") (list "1"))))
    (dolist (case `((:self-identify "role" ,(json-string (chars-after 65 1)))
                    (:self-identify "summary" ,(json-string (chars-after 201 1)))
                    (:self-identify "refs" ,(json-array too-many-refs))
                    (:self-identify "refs" ,(json-strings (list (chars-after 201 1))))
                    (:send "text" ,(json-string (chars-after 65537 0)))
                    (:reply "text" ,(json-string (chars-after 65537 0)))
                    (:ack "deliveries" ,(json-array (append (mapcar #'json-string
                                                                    (distinct-uuids 100))
                                                            (list "1"))))))
      (destructuring-bind (kind field raw) case
        (is (equal (list :bad-message (format nil "bad value in field: ~A" field)
                         (base-id kind))
                   (refusal (read-message kind :set (raw-fields field raw))))
            "~A ~A" kind field)))))

(defparameter *bad-uuid-raws*
  (list "null" "1" "true" "false" "[]" "{}" "\"\"" "\"x\""
        (json-string (string-upcase *delivery-uuid*))
        (json-string (subseq *delivery-uuid* 1))
        (json-string (concatenate 'string *delivery-uuid* "0"))
        (json-string (substitute #\x #\- *delivery-uuid* :count 1)))
  "JSON values that are not a lower case UUID.")

(defun control-strings-raw (&optional (before "a") (after "b"))
  "JSON strings that hold one control character, or U+0000, between BEFORE and AFTER."
  (loop for code in '(0 1 10 31 127 159)
        collect (json-string (concatenate 'string before (chars code) after))))

(defparameter *wrong-values*
  (let ((identify-conversation
          (lambda (key) (format nil "{\"id\":~A}" (json-string key)))))
    `((:list-agents "all" ("1" "0" "\"true\"" "null" "[]" "{}"))
      (:self-identify "conversation"
       ("\"x\"" "1" "true" "false" "null" "[]" "{}"
        "{\"id\":\"a\",\"current\":true}" "{\"current\":false}" "{\"current\":\"true\"}"
        "{\"current\":null}" "{\"current\":1}" "{\"id\":null}" "{\"id\":1}" "{\"id\":\"\"}"
        "{\"x\":1}" "{\"id\":\"a\",\"x\":1}" "{\"current\":true,\"x\":1}"
        ,(funcall identify-conversation (filled-string 201))
        ,(funcall identify-conversation (filled-string 201 (code-char #x1F600)))
        ,@(mapcar (lambda (code) (funcall identify-conversation (chars 97 code 98)))
                  '(0 1 10 127 159))))
      (:self-identify "role"
       ("1" "true" "false" "[]" "{}" ,@(control-strings-raw)))
      (:self-identify "summary"
       ("1" "true" "false" "[]" "{}" ,@(control-strings-raw)))
      (:self-identify "refs"
       ("\"x\"" "1" "true" "false" "{}" "[1]" "[null]" "[true]" "[[\"a\"]]" "[{}]"
        ,@(mapcar (lambda (raw) (format nil "[\"ok\",~A]" raw)) (control-strings-raw))))
      (:send "to"
       ("1" "true" "false" "null" "[]" "{}" "\"Human\"" "\"HUMAN\"" "\" human\""
        "\"human \"" "\"human\\n\"" "\"human\\u0000\""
        ,@(mapcar #'json-string *unsafe-launch-ids*)))
      (:send "text" ("1" "true" "false" "null" "[]" "{}" "\"\"" ,(json-string (chars 0))
                     ,(json-string (chars 97 0 98))))
      (:send "quiet" ("\"true\"" "\"false\"" "1" "0" "null" "[]" "{}"))
      (:send "follows" ,*bad-uuid-raws*)
      (:reply "delivery" ,*bad-uuid-raws*)
      (:reply "text" ("1" "true" "false" "null" "[]" "{}" "\"\"" ,(json-string (chars 97 0 98))))
      (:ack "deliveries"
       ("\"x\"" "1" "true" "false" "null" "{}" "[1]" "[null]" "[true]" "[[]]" "[\"x\"]"
        ,(json-string *delivery-uuid*)
        ,(json-strings (list *delivery-uuid* (string-upcase *message-uuid*)))))
      (:status "message" ,*bad-uuid-raws*)))
  "Each field's JSON values that are of the wrong type or form, as (kind field raws).")

(defun bad-value-text (field)
  "The message of a bad value in FIELD. That of `to` names what it must be (RV-032 F-10)."
  (if (string= field "to")
      "bad value in field: to: a launch ID from list-agents, like postal.12@2647005-1797801115"
      (format nil "bad value in field: ~A" field)))

(test a-value-of-the-wrong-type-or-form-is-a-bad-message-naming-the-field
  (loop for (kind field raws) in *wrong-values*
        do (dolist (raw raws)
             (is (equal (list :bad-message (bad-value-text field)
                              (base-id kind))
                        (refusal (read-message kind :set (raw-fields field raw))))
                 "~A ~A = ~A" kind field raw))))

(test a-missing-required-field-is-a-bad-message-naming-the-field
  (dolist (case '((:self-identify "conversation") (:send "to") (:send "text")
                  (:reply "delivery") (:reply "text") (:ack "deliveries")
                  (:status "message")))
    (destructuring-bind (kind field) case
      (is (equal (list :bad-message (format nil "missing field: ~A" field) (base-id kind))
                 (refusal (read-message kind :omit (list field))))
          "~A ~A" kind field))))

(test null-is-not-the-same-as-omitted-for-role-summary-and-refs
  (dolist (case `(("role" "\"reviewer\"" "reviewer" ,#'self-identify-role)
                  ("summary" "\"checking\"" "checking" ,#'self-identify-summary)
                  ("refs" "[\"SL-005\"]" ("SL-005") ,#'self-identify-refs)))
    (destructuring-bind (field raw value slot) case
      (let ((omitted (read-message :self-identify :omit (list field)))
            (cleared (read-message :self-identify :set (raw-fields field "null")))
            (given (read-message :self-identify :set (raw-fields field raw))))
        (is (eq :unchanged (funcall slot omitted)) "~A omitted" field)
        (is (null (funcall slot cleared)) "~A null" field)
        (is (equal value (funcall slot given)) "~A given" field)
        (is (not (nth-value 1 (gethash field (recorded-request-content omitted))))
            "~A omitted is not in the content" field)
        (multiple-value-bind (content present-p)
            (gethash field (recorded-request-content cleared))
          (is (not (null present-p)) "~A null is in the content" field)
          (is (eq 'null content) "~A null stays null: ~S" field content))
        (is (equal value (let ((content (gethash field (recorded-request-content given))))
                           (if (stringp content) content (coerce content 'list))))
            "~A given" field))))
  (let ((answer (read-message :self-identify :set (raw-fields "refs" "[]"))))
    (is (null (self-identify-refs answer)) "[] clears, as null does")
    (multiple-value-bind (content present-p) (gethash "refs" (recorded-request-content answer))
      (is (not (null present-p)))
      (is (and (vectorp content) (zerop (length content))) "[] stays []: ~S" content))))

(test the-content-is-exactly-the-fields-received-without-type-and-id
  (dolist (case `((:self-identify () ("conversation"))
                  (:self-identify ,(raw-fields "role" "null" "summary" "\"s\"" "refs" "[]")
                   ("conversation" "refs" "role" "summary"))
                  (:send () ("text" "to"))
                  (:send ,(raw-fields "quiet" "false" "follows" (json-string *message-uuid*))
                   ("follows" "quiet" "text" "to"))
                  (:reply () ("delivery" "text"))
                  (:ack () ("deliveries"))))
    (destructuring-bind (kind set keys) case
      (let ((content (content-of kind :set set)))
        (is (eq 'equal (hash-table-test content)) "~A: an EQUAL table" kind)
        (is (equal keys (content-keys content)) "~A: ~S" kind (content-keys content)))))
  (let ((content (content-of :send :set (raw-fields "quiet" "true"))))
    (is (equal *peer-launch* (gethash (copy-seq "to") content)))
    (is (equal "Please review." (gethash "text" content)))
    (is (eq t (gethash "quiet" content))))
  (let ((conversation (gethash "conversation" (content-of :self-identify))))
    (is (equal *conversation* (gethash "id" conversation)))
    (is (eql 1 (hash-table-count conversation)))))

(test send-reads-human-and-any-launch-id-as-the-recipient
  (let ((answer (read-message :send :set (raw-fields "to" "\"human\""))))
    (is (eq :human (send-to answer)))
    (is (equal "human" (gethash "to" (recorded-request-content answer)))))
  (dolist (entry *safe-launch-ids*)
    (destructuring-bind (text name pid) entry
      (let* ((answer (read-message :send :set (raw-fields "to" (json-string text))))
             (to (and (typep answer 'send) (send-to answer))))
        (is (typep to 'launch-id) "~A: ~S" text (refusal answer))
        (when (typep to 'launch-id)
          (is (equal text (launch-id-text to)))
          (is (equal name (launch-id-name to)))
          (is (eql pid (launch-id-pid to)))))))
  (let ((long (format nil "~A@1-2" (filled-string 150))))
    (is (typep (send-to (read-message :send :set (raw-fields "to" (json-string long))))
               'launch-id)
        "the length of a socket path is not asked")))

(defparameter *awkward-texts*
  (list (format nil "a~%b") (format nil "~%") " " (chars 97 13 10 98) (chars 97 9 98)
        (chars 97 27 91 48 109) (chars 97 127 98) (chars 97 133 98) (chars 8232)
        (chars #xE9 #x20AC #x1F600) "say \"hi\" \\ done" (format nil "  ~%x~%  ")
        (filled-string 3 (code-char #x1F600)))
  "Texts that a message may hold and must come back exactly.")

(test text-keeps-newlines-and-control-characters-exactly-and-refuses-nul
  (dolist (text *awkward-texts*)
    (dolist (case '((:send send send-text) (:reply reply reply-text)))
      (destructuring-bind (kind type accessor) case
        (let ((answer (read-message kind :set (raw-fields "text" (json-string text)))))
          (is (typep answer type) "~A ~S" kind text)
          (when (typep answer type)
            (is (equal text (funcall accessor answer)) "~A ~S" kind text)
            (is (equal text (gethash "text" (recorded-request-content answer)))
                "~A ~S" kind text))))))
  (dolist (kind '(:send :reply))
    (dolist (text (list (chars 0) (chars 97 0) (chars 0 97) (chars 97 0 98)))
      (is (equal (list :bad-message "bad value in field: text" *mail-id*)
                 (refusal (read-message kind :set (raw-fields "text" (json-string text)))))
          "~A ~S" kind text))))

(test an-unknown-field-is-a-bad-message-and-comes-before-any-other-problem
  (dolist (kind *mail-kinds*)
    (dolist (field '("foo" "conversation" "TYPE"))
      (unless (and (eq kind :self-identify) (string= field "conversation"))
        (is (equal (list :bad-message (format nil "unknown field: ~A" field) *mail-id*)
                   (refusal (read-message kind :set (raw-fields field "1"))))
            "~A ~A" kind field))))
  (is (equal (list :bad-message "unknown field: foo" *mail-id*)
             (refusal (read-message :send :omit '("text")
                                    :set (raw-fields "foo" "1" "to" "7"))))
      "an unknown field before a missing one and a bad one"))

(test an-earlier-problem-is-reported-before-a-later-one
  (let ((too-long (json-string (filled-string 65537)))
        (over-role (json-string (filled-string 65)))
        (over-summary (json-string (filled-string 201)))
        (control (json-string (chars 1))))
    (dolist (case
             `((:send ,(raw-fields "to" "7" "text" too-long) ()
                :bad-message ,(bad-value-text "to"))
               (:send ,(raw-fields "text" too-long "quiet" "\"yes\"") ()
                :field-too-long "field too long: text")
               (:send ,(raw-fields "text" "7" "quiet" "\"yes\"") ()
                :bad-message "bad value in field: text")
               (:send ,(raw-fields "quiet" "\"yes\"" "follows" "7") ()
                :bad-message "bad value in field: quiet")
               (:send ,(raw-fields "text" too-long) ("to")
                :bad-message "missing field: to")
               (:self-identify ,(raw-fields "conversation" "7" "role" over-role) ()
                :bad-message "bad value in field: conversation")
               (:self-identify ,(raw-fields "role" over-role "summary" control) ()
                :field-too-long "field too long: role")
               (:self-identify ,(raw-fields "role" control "summary" over-summary) ()
                :bad-message "bad value in field: role")
               (:self-identify ,(raw-fields "summary" over-summary "refs" "7") ()
                :field-too-long "field too long: summary")
               (:self-identify ,(raw-fields "role" over-role) ("conversation")
                :bad-message "missing field: conversation")
               (:reply ,(raw-fields "delivery" "7" "text" too-long) ()
                :bad-message "bad value in field: delivery")
               (:reply ,(raw-fields "text" too-long) ("delivery")
                :bad-message "missing field: delivery")))
      (destructuring-bind (kind set omit code message) case
        (is (equal (list code message *mail-id*)
                   (refusal (read-message kind :set set :omit omit)))
            "~A ~S ~S" kind set omit))))
  (is (equal (list :bad-message "bad value in field: id" nil)
             (refusal (read-message :send :set (raw-fields "id" "7" "to" "7"))))
      "type and id come before the fields of the type"))

(test every-mail-request-before-hello-is-hello-required
  (dolist (kind *mail-kinds*)
    (is (equal (list :hello-required *mail-id*)
               (answer-summary (read-message kind :role nil)))
        "~A" kind)))

;;; The reports of a turn and of a notice, and what a wake is answered with

(defparameter *new-kinds* '(:report-turn :report-notice :wake-result :wake-error)
  "The kinds of the requests that the wakes add, which are all of a greeted connection.")

(defun wake-slots-of (request)
  "The id and every slot of a request that the wakes add, in constructor order."
  (etypecase request
    (report-turn (list (request-id request) (report-conversation-conversation request)
                       (report-turn-turn request)))
    (report-notice (list (request-id request) (report-notice-deliveries request)))
    (wake-result (list (request-id request) (wake-result-outcome request)
                       (wake-result-reason request)))))

(defun outcome-raw (outcome &optional reason-raw)
  "The JSON text of a value that holds OUTCOME and, if REASON-RAW is not NIL, a reason."
  (format nil "{\"outcome\":~A~@[,\"reason\":~A~]}" (json-string outcome) reason-raw))

(defun read-outcome (outcome &optional reason-raw)
  "Read the result of a wake with OUTCOME and the reason that REASON-RAW, JSON text, says."
  (read-message :wake-result :set (raw-fields "value" (outcome-raw outcome reason-raw))))

(defun reason-of-error (code message)
  "The reason that the error CODE, MESSAGE gives, by the rules of the design: code, a
colon and a space, message, each control character replaced by a space, then the first
200 characters."
  (let ((text (map 'string
                   (lambda (character)
                     (let ((code (char-code character)))
                       (if (or (< code 32) (<= 127 code 159)) #\Space character)))
                   (concatenate 'string code ": " message))))
    (subseq text 0 (min 200 (length text)))))

(defun read-wake-error (code message)
  (read-message :wake-error
                :set (raw-fields "code" (json-string code) "message" (json-string message))))

(defun refused-as-bad-message-p (answer id)
  "True when ANSWER is a bad-message for the ID, and not a field-too-long."
  (equal (list :bad-message id) (answer-summary answer)))

(test a-valid-turn-report-notice-and-outcome-read-their-slots
  (let ((astral (filled-string 200 (code-char #x1F600)))
        (awkward (format nil "say \"~A\\~A\"" (chars #xE9) (chars #x20AC))))
    (dolist (case
             `(("turn report" :report-turn report-turn ()
                (,*report-id* ,*conversation* ,*turn-uuid*))
               ("turn of one character" :report-turn report-turn
                ,(raw-fields "turn" "\"x\"")
                (,*report-id* ,*conversation* "x"))
               ("turn of 200 astral characters" :report-turn report-turn
                ,(raw-fields "turn" (json-string astral))
                (,*report-id* ,*conversation* ,astral))
               ("turn with quotes and accents" :report-turn report-turn
                ,(raw-fields "turn" (json-string awkward))
                (,*report-id* ,*conversation* ,awkward))
               ("notice" :report-notice report-notice ()
                (,*report-id* (,*delivery-uuid* ,*message-uuid*)))
               ("notice of none" :report-notice report-notice
                ,(raw-fields "deliveries" "[]")
                (,*report-id* nil))
               ("notice with a repeat" :report-notice report-notice
                ,(raw-fields "deliveries" (json-strings (list *delivery-uuid*
                                                              *delivery-uuid*)))
                (,*report-id* (,*delivery-uuid* ,*delivery-uuid*)))
               ("notice of 100" :report-notice report-notice
                ,(raw-fields "deliveries" (json-strings (distinct-uuids 100)))
                (,*report-id* ,(distinct-uuids 100)))
               ("requested" :wake-result wake-result () (,*wake-id* :requested nil))
               ("no effect" :wake-result wake-result
                ,(raw-fields "value" (outcome-raw "no-effect"
                                                  (json-string "no such thread")))
                (,*wake-id* :no-effect "no such thread"))
               ("uncertain" :wake-result wake-result
                ,(raw-fields "value" (outcome-raw "uncertain" (json-string "no result")))
                (,*wake-id* :uncertain "no result"))
               ("an empty reason" :wake-result wake-result
                ,(raw-fields "value" (outcome-raw "no-effect" "\"\""))
                (,*wake-id* :no-effect ""))
               ("a reason of 200 characters" :wake-result wake-result
                ,(raw-fields "value" (outcome-raw "uncertain"
                                                  (json-string (filled-string 200))))
                (,*wake-id* :uncertain ,(filled-string 200)))
               ("a reason of 200 astral characters" :wake-result wake-result
                ,(raw-fields "value" (outcome-raw "no-effect" (json-string astral)))
                (,*wake-id* :no-effect ,astral))
               ("a reason with quotes and accents" :wake-result wake-result
                ,(raw-fields "value" (outcome-raw "no-effect" (json-string awkward)))
                (,*wake-id* :no-effect ,awkward))))
      (destructuring-bind (name kind type set expected) case
        (let ((answer (read-message kind :set set)))
          (is (typep answer type) "~A: ~S" name (refusal answer))
          (when (typep answer type)
            (is (equal expected (wake-slots-of answer)) "~A: ~S" name
                (wake-slots-of answer))))))))

(test report-conversation-conversation-reads-a-turn-report
  (let ((request (read-message :report-turn)))
    (is (typep request 'report-turn))
    (is (string= *conversation* (report-conversation-conversation request)))))

(test conversation-and-turn-are-clean-strings-of-one-to-200-characters
  (let ((astral (code-char #x1F600)))
    (dolist (field '("conversation" "turn"))
      (let ((slot (if (string= field "turn") #'report-turn-turn
                      #'report-conversation-conversation)))
        (dolist (value (list "x" (filled-string 200) (filled-string 200 astral)
                             (chars #xE9 #x20AC #x1F600) "a b"))
          (let ((answer (read-message :report-turn
                                      :set (raw-fields field (json-string value)))))
            (is (typep answer 'report-turn) "~A ~S" field (refusal answer))
            (when (typep answer 'report-turn)
              (is (equal value (funcall slot answer)) "~A ~S" field value))))
        (dolist (value (append (list "" (filled-string 201) (filled-string 201 astral))
                               (mapcar (lambda (code) (chars 97 code 98))
                                       '(0 1 10 31 127 159))))
          (let ((answer (read-message :report-turn
                                      :set (raw-fields field (json-string value)))))
            (is (equal (list :bad-message *report-id*) (answer-summary answer))
                "~A of length ~D: ~S" field (length value) (refusal answer))
            (is (search field (or (error-message answer) ""))
                "~A of length ~D" field (length value))))
        (dolist (raw '("1" "true" "false" "null" "[]" "{}"))
          (is (refused-as-bad-message-p
               (read-message :report-turn :set (raw-fields field raw)) *report-id*)
              "~A = ~A" field raw))
        (let ((answer (read-message :report-turn :omit (list field))))
          (is (refused-as-bad-message-p answer *report-id*))
          (is (equal (format nil "missing field: ~A" field) (error-message answer))))))))

(test deliveries-of-a-notice-are-at-most-100-lower-case-uuids
  (flet ((read-deliveries (raw)
           (read-message :report-notice :set (raw-fields "deliveries" raw))))
    (is (typep (read-deliveries (json-strings (distinct-uuids 100))) 'report-notice))
    (is (typep (read-deliveries "[]") 'report-notice))
    (let ((answer (read-deliveries (json-strings (distinct-uuids 101)))))
      (is (refused-as-bad-message-p answer *report-id*) "101 deliveries: ~S"
          (refusal answer))
      (is (search "deliveries" (or (error-message answer) ""))))
    (dolist (raw (append '("\"x\"" "1" "true" "false" "null" "{}" "[1]" "[null]" "[[]]"
                           "[\"x\"]")
                         (list (json-string *delivery-uuid*)
                               (json-strings (list *delivery-uuid*
                                                   (string-upcase *message-uuid*)))
                               (json-array (append (mapcar #'json-string
                                                           (distinct-uuids 100))
                                                   (list "1"))))))
      (is (refused-as-bad-message-p (read-deliveries raw) *report-id*) "~A" raw))
    (let ((answer (read-message :report-notice :omit '("deliveries"))))
      (is (refused-as-bad-message-p answer *report-id*))
      (is (equal "missing field: deliveries" (error-message answer))))))

(test a-turn-or-a-notice-with-an-unknown-field-is-a-bad-message
  (dolist (kind '(:report-turn :report-notice))
    (let ((answer (read-message kind :set (raw-fields "foo" "1"))))
      (is (refused-as-bad-message-p answer *report-id*) "~A" kind)
      (is (equal "unknown field: foo" (error-message answer)) "~A" kind))))

(test an-outcome-needs-a-reason-unless-requested-and-refuses-one-then
  (dolist (outcome '("no-effect" "uncertain"))
    (dolist (reason '(nil "null" "1" "true" "[]" "{}"))
      (is (refused-as-bad-message-p (read-outcome outcome reason) *wake-id*)
          "~A with reason ~A" outcome reason))
    (dolist (raw (control-strings-raw))
      (is (refused-as-bad-message-p (read-outcome outcome raw) *wake-id*)
          "~A with reason ~A" outcome raw))
    (dolist (length '(201 300))
      (dolist (character (list #\x (code-char #xE9) (code-char #x1F600)))
        (is (refused-as-bad-message-p
             (read-outcome outcome (json-string (filled-string length character)))
             *wake-id*)
            "~A with a reason of ~D characters" outcome length))))
  (dolist (reason '("\"x\"" "null" "\"\"" "1" "[]"))
    (is (refused-as-bad-message-p (read-outcome "requested" reason) *wake-id*)
        "requested with reason ~A" reason)))

(test an-outcome-is-one-of-three-words-in-a-value-that-has-nothing-else
  (dolist (raw '("null" "[]" "\"requested\"" "1" "true" "{}" "{\"reason\":\"x\"}"
                 "{\"outcome\":null}" "{\"outcome\":1}" "{\"outcome\":true}"
                 "{\"outcome\":[]}" "{\"outcome\":{}}"
                 "{\"outcome\":\"done\"}" "{\"outcome\":\"\"}"
                 "{\"outcome\":\"REQUESTED\"}" "{\"outcome\":\"No-Effect\"}"
                 "{\"outcome\":\"no_effect\"}" "{\"outcome\":\"requested \"}"
                 "{\"outcome\":\"requested\",\"foo\":1}"
                 "{\"outcome\":\"no-effect\",\"reason\":\"x\",\"foo\":1}"))
    (is (refused-as-bad-message-p
         (read-message :wake-result :set (raw-fields "value" raw)) *wake-id*)
        "value ~A" raw))
  (let ((answer (read-message :wake-result :omit '("value"))))
    (is (refused-as-bad-message-p answer *wake-id*))
    (is (equal "missing field: value" (error-message answer))))
  (let ((answer (read-message :wake-result :set (raw-fields "foo" "1"))))
    (is (refused-as-bad-message-p answer *wake-id*))
    (is (equal "unknown field: foo" (error-message answer)))))

(test a-result-or-an-error-without-a-good-id-is-a-bad-message-without-one
  (dolist (kind '(:wake-result :wake-error))
    (dolist (raw (list "null" "1" "\"1\"" (json-string (string-upcase *wake-id*))))
      (is (refused-as-bad-message-p
           (read-message kind :set (raw-fields "id" raw)) nil)
          "~A with id ~A" kind raw))
    (is (refused-as-bad-message-p (read-message kind :omit '("id")) nil)
        "~A without an id" kind)))

(test an-error-is-an-outcome-of-no-effect-with-its-code-and-message-as-the-reason
  (let ((answer (read-message :wake-error)))
    (is (typep answer 'wake-result) "~S" (refusal answer))
    (when (typep answer 'wake-result)
      (is (equal (list *wake-id* :no-effect "unknown-type: unknown type: wake")
                 (wake-slots-of answer)))))
  (dolist (case '(("code" "message" "code: message")
                  ("bad-message" "" "bad-message: ")
                  ("" "m" ": m")))
    (destructuring-bind (code message reason) case
      (let ((answer (read-wake-error code message)))
        (is (typep answer 'wake-result) "~S ~S: ~S" code message (refusal answer))
        (when (typep answer 'wake-result)
          (is (eq :no-effect (wake-result-outcome answer)))
          (is (equal reason (wake-result-reason answer)) "~S ~S" code message))))))

(test an-error-reason-is-cut-to-exactly-200-characters
  (let ((prefix-length (length "unknown-type: ")))
    (dolist (character (list #\x (code-char #xE9) (code-char #x1F600)))
      (dolist (total '(14 15 199 200 201 202 1000))
        (let* ((message (filled-string (- total prefix-length) character))
               (answer (read-wake-error "unknown-type" message))
               (expected (reason-of-error "unknown-type" message)))
          (is (typep answer 'wake-result) "~D: ~S" total (refusal answer))
          (when (typep answer 'wake-result)
            (is (= (min total 200) (length (wake-result-reason answer)))
                "a reason of ~D characters, ~S" total character)
            (is (equal expected (wake-result-reason answer))
                "a reason of ~D characters, ~S" total character)))))))

(test an-error-reason-has-its-control-characters-replaced-by-spaces
  (dolist (code '(0 1 9 10 13 27 31 127 128 133 159))
    (let ((answer (read-wake-error (chars 97 code 98) (chars 99 code 100))))
      (is (typep answer 'wake-result) "control ~D: ~S" code (refusal answer))
      (when (typep answer 'wake-result)
        (is (equal "a b: c d" (wake-result-reason answer)) "control ~D" code))))
  (dolist (code '(32 126 160 #x2028 #x20AC))
    (is (equal (chars 97 code 98 58 32 99 code 100)
               (wake-result-reason (read-wake-error (chars 97 code 98)
                                                    (chars 99 code 100))))
        "~D is not a control character" code))
  ;; Replaced first, then cut: a control character at either end of the cut.
  (dolist (message-length '(185 186 187))
    (let* ((message (concatenate 'string (filled-string (1- message-length))
                                 (chars 10) (filled-string 20)))
           (answer (read-wake-error "unknown-type" message)))
      (is (equal (reason-of-error "unknown-type" message) (wake-result-reason answer))
          "a control character at ~D" message-length)
      (is (= 200 (length (wake-result-reason answer))))
      (is (notany (lambda (character) (< (char-code character) 32))
                  (wake-result-reason answer))))))

(test an-error-with-a-field-that-breaks-a-rule-is-a-bad-message
  (dolist (set (list (raw-fields "code" "null") (raw-fields "code" "1")
                     (raw-fields "code" "[]") (raw-fields "message" "null")
                     (raw-fields "message" "1") (raw-fields "message" "{}")
                     (raw-fields "foo" "1")))
    (is (refused-as-bad-message-p (read-message :wake-error :set set) *wake-id*)
        "~S" set))
  (dolist (field '("code" "message"))
    (let ((answer (read-message :wake-error :omit (list field))))
      (is (refused-as-bad-message-p answer *wake-id*) "without ~A" field)))
  (let ((answer (read-message :wake-error :set (raw-fields "foo" "1"))))
    (is (equal "unknown field: foo" (error-message answer)))))

(test every-new-request-before-hello-is-hello-required
  (dolist (kind *new-kinds*)
    (is (equal (list :hello-required (base-id kind))
               (answer-summary (read-message kind :role nil)))
        "~A" kind)))

(test the-wake-is-a-line-of-a-fixed-form
  (let ((astral (filled-string 200 (code-char #x1F600))))
    (dolist (case `((,*conversation*
                     ,(format nil "{\"type\":\"wake\",\"id\":\"~A\",\"conversation\":\"~A\"}"
                              *wake-id* *conversation*))
                    (,astral
                     ,(format nil "{\"type\":\"wake\",\"id\":\"~A\",\"conversation\":\"~A\"}"
                              *wake-id* astral))
                    (nil
                     ,(format nil "{\"type\":\"wake\",\"id\":\"~A\"}" *wake-id*))))
      (destructuring-bind (conversation text) case
        (is (equalp (utf8-octets text)
                    (message-line (make-wake-request *wake-id* conversation)))
            "conversation ~S" conversation)))))

(test a-result-and-an-error-are-lines-as-before
  (is (equalp (utf8-octets (format nil "{\"type\":\"result\",\"id\":\"~A\",\"value\":{}}"
                                   *report-id*))
              (message-line (report-result *report-id*))))
  (is (equalp (utf8-octets
               (format nil "{\"type\":\"error\",\"id\":\"~A\",\"code\":\"cap-reached\",\"message\":\"m\"}"
                       *mail-id*))
              (message-line (make-protocol-error :cap-reached "m" *mail-id*))))
  (is (equalp (utf8-octets "{\"type\":\"error\",\"id\":null,\"code\":\"bad-json\",\"message\":\"m\"}")
              (message-line (make-protocol-error :bad-json "m"))))
  (is (equalp (utf8-octets
               (format nil
                       "{\"type\":\"result\",\"id\":\"~A\",\"value\":~A}"
                       *report-id*
                       (format nil "{\"pending\":2,\"deliveries\":[\"~A\",\"~A\"]}"
                               *delivery-uuid* *message-uuid*)))
              (message-line (turn-result *report-id* 2
                                         (list *delivery-uuid* *message-uuid*)))))
  (is (equalp (utf8-octets
               (format nil "{\"type\":\"result\",\"id\":\"~A\",\"value\":~A}"
                       *report-id*
                       "{\"pending\":0,\"deliveries\":[]}"))
              (message-line (turn-result *report-id* 0 '())))))

;;; The phase 2 protocol contract

(defun read-as-owner (owner role kind &key omit set)
  (read-message kind :owner owner :role role :omit omit :set set))

(defun read-as-human (kind &key omit set)
  (read-as-owner :human :human kind :omit omit :set set))

(defun read-as-admin (kind &key omit set)
  (read-as-owner :admin :admin kind :omit omit :set set))

(defun read-as-adapter (kind &key omit set)
  (read-as-owner *launch-owner* :adapter kind :omit omit :set set))

(defparameter *request-roles*
  '((:report :adapter :hook)
    (:report-turn :adapter :hook)
    (:report-notice :adapter :hook)
    (:wake-result :adapter :hook)
    (:wake-error :adapter :hook)
    (:self-identify :adapter :hook)
    (:list-agents :adapter :hook :human)
    (:send :adapter :hook :human)
    (:inbox :adapter :hook :human)
    (:reply :adapter :hook :human)
    (:ack :adapter :hook :human)
    (:status :adapter :hook :human)
    (:queues :human)
    (:thread :human)
    (:tail :human)
    (:cap :admin)
    (:rally-open :adapter :hook)
    (:rally-close :adapter :hook)
    (:rally-show :adapter :hook :human)
    (:stop-check :adapter :hook)
    (:report-interrupt :adapter :hook)
    (:rally-stop :human))
  "Each request kind and the roles that may send it (design §3).")

(defun owner-for-role (role)
  (ecase role
    ((:adapter :hook) *launch-owner*)
    (:human :human)
    (:admin :admin)))

(defun hello-for-role (owner role)
  "Read a hello of ROLE on the socket of OWNER, with ROLE NIL before the hello."
  (ecase role
    (:adapter (read-message :hello :owner owner :role nil))
    (:hook (read-message :hello :owner owner :role nil
                         :omit '("instance" "started" "wake")
                         :set '(("role" . "\"hook\""))))
    (:human (read-message :hello :owner owner :role nil
                          :omit '("run" "instance" "started" "wake")
                          :set '(("role" . "\"human\""))))
    (:admin (read-message :hello :owner owner :role nil
                          :omit '("run" "instance" "started" "wake")
                          :set '(("role" . "\"admin\""))))))

(test a-human-or-admin-hello-on-a-launch-socket-and-an-adapter-hello-on-the-human-socket-are-bad-message
  (dolist (case (list (list *launch-owner* '(:adapter :hook))
                      (list :human '(:human))
                      (list :admin '(:admin))))
    (destructuring-bind (owner allowed) case
      (dolist (role '(:adapter :hook :human :admin))
        (let ((answer (hello-for-role owner role)))
          (if (member role allowed)
              (progn
                (is (typep answer 'hello) "~S by ~A: ~S" owner role
                    (refusal answer))
                (when (typep answer 'hello)
                  (is (equal *hello-id* (request-id answer))
                      "~S by ~A id" owner role)
                  (is (eq role (hello-role answer))
                      "~S by ~A role" owner role)
                  (when (member role '(:human :admin))
                    (is (null (hello-run answer))
                        "~A hello has no run" role))))
              (is (equal (list :bad-message *hello-id*) (answer-summary answer))
                  "~S by ~A must be bad-message" owner role))))))
  (let ((answer (read-message :hello :owner :human :role nil
                              :omit '("instance" "started" "wake")
                              :set '(("role" . "\"human\"")))))
    (is (equal (list :bad-message *hello-id*) (answer-summary answer))
        "a human hello with a run field is bad-message")
    (is (search "run" (or (error-message answer) ""))
        "the run field is unknown to a human hello")))

(test each-type-per-role
  (dolist (row *request-roles*)
    (destructuring-bind (kind &rest allowed) row
      (let ((id (base-id kind)))
        (dolist (role '(:adapter :hook :human :admin))
          (let* ((owner (owner-for-role role))
                 (answer (read-message kind :owner owner :role role)))
            (if (member role allowed)
                (progn
                  (is (typep answer 'request)
                      "~A from ~A: ~S" kind role (refusal answer))
                  (when (typep answer 'request)
                    (is (equal id (request-id answer))
                        "~A from ~A carries its id" kind role)))
                (is (equal (list :wrong-socket id) (answer-summary answer))
                    "~A from ~A is wrong-socket" kind role))))))))

(test wrong-socket-comes-before-the-fields
  (let ((answer (read-message :cap :owner *launch-owner* :role :adapter
                              :set (raw-fields "set" "\"x\""))))
    (is (equal (list :wrong-socket *mail-id*) (answer-summary answer))
        "a bad set is not checked before the socket")))

(test a-known-type-on-the-wrong-socket-is-wrong-socket-and-does-not-close
  (let ((answer (read-message :cap :owner *launch-owner* :role :adapter)))
    (is (typep answer 'protocol-error) "~S" (refusal answer))
    (when (typep answer 'protocol-error)
      (is (eq :wrong-socket (protocol-error-code answer)))
      (is (null (closes-connection-p answer))))))

(test each-new-field-at-and-over-its-limit
  ;; thread.limit
  (dolist (limit '(1 500))
    (let ((answer (read-as-human :thread
                                 :set (raw-fields "limit" (princ-to-string limit)))))
      (is (typep answer 'thread) "thread limit ~D: ~S" limit (refusal answer))
      (when (typep answer 'thread)
        (is (eql limit (thread-limit answer)) "thread limit ~D" limit))))
  (let ((answer (read-as-human :thread :set (raw-fields "limit" "501"))))
    (is (equal (list :field-too-long *mail-id*) (answer-summary answer))
        "thread limit 501")
    (is (search "limit" (or (error-message answer) "")) "thread limit 501 field"))
  (let ((answer (read-as-human :thread :set (raw-fields "limit" "0"))))
    (is (equal (list :bad-message *mail-id*) (answer-summary answer))
        "thread limit 0")
    (is (search "limit" (or (error-message answer) "")) "thread limit 0 field"))
  (let ((answer (read-as-human :thread)))
    (is (typep answer 'thread))
    (when (typep answer 'thread)
      (is (eql 50 (thread-limit answer)) "thread default limit")
      (is (null (thread-full answer)) "thread default full")
      (is (null (thread-address answer)) "thread default address")))
  (let ((answer (read-as-human :thread :set (raw-fields "full" "true"))))
    (is (typep answer 'thread))
    (when (typep answer 'thread)
      (is (eq t (thread-full answer)) "thread full reads true")))
  ;; tail.history and tail.full
  (dolist (history '(0 500))
    (let ((answer (read-as-human :tail
                                 :set (raw-fields "history"
                                                  (princ-to-string history)))))
      (is (typep answer 'tail) "tail history ~D: ~S" history (refusal answer))
      (when (typep answer 'tail)
        (is (eql history (tail-history answer)) "tail history ~D" history))))
  (let ((answer (read-as-human :tail :set (raw-fields "history" "501"))))
    (is (equal (list :field-too-long *mail-id*) (answer-summary answer))
        "tail history 501")
    (is (search "history" (or (error-message answer) "")) "tail history 501 field"))
  (let ((answer (read-as-human :tail :set (raw-fields "history" "-1"))))
    (is (equal (list :bad-message *mail-id*) (answer-summary answer))
        "tail history -1")
    (is (search "history" (or (error-message answer) "")) "tail history -1 field"))
  (let ((answer (read-as-human :tail)))
    (is (typep answer 'tail))
    (when (typep answer 'tail)
      (is (eql 0 (tail-history answer)) "tail default history")
      (is (null (tail-full answer)) "tail default full")))
  (let ((answer (read-as-human :tail :set (raw-fields "full" "true"))))
    (is (typep answer 'tail))
    (when (typep answer 'tail)
      (is (eq t (tail-full answer)) "tail full reads true")))
  ;; cap.set
  (dolist (set '(1 1000))
    (let ((answer (read-as-admin :cap
                                 :set (raw-fields "set" (princ-to-string set)))))
      (is (typep answer 'cap) "cap set ~D: ~S" set (refusal answer))
      (when (typep answer 'cap)
        (is (eql set (cap-set answer)) "cap set ~D" set))))
  (let ((answer (read-as-admin :cap :set (raw-fields "set" "1001"))))
    (is (equal (list :field-too-long *mail-id*) (answer-summary answer))
        "cap set 1001")
    (is (search "set" (or (error-message answer) "")) "cap set 1001 field"))
  (let ((answer (read-as-admin :cap :set (raw-fields "set" "0"))))
    (is (equal (list :bad-message *mail-id*) (answer-summary answer))
        "cap set 0")
    (is (search "set" (or (error-message answer) "")) "cap set 0 field"))
  (let ((answer (read-as-admin :cap :set (raw-fields "set" "null"))))
    (is (typep answer 'cap) "cap set null: ~S" (refusal answer))
    (when (typep answer 'cap)
      (is (null (cap-set answer)) "cap set null clears it")))
  (let ((answer (read-as-admin :cap)))
    (is (typep answer 'cap) "cap absent set: ~S" (refusal answer))
    (when (typep answer 'cap)
      (is (eq :absent (cap-set answer)) "cap set absent is :absent")))
  ;; queues fields
  (let ((answer (read-as-human :queues
                               :set (raw-fields "name" (json-string "postal.14")
                                                "project" (json-string "postal")
                                                "stranded" "true"))))
    (is (typep answer 'queues) "queues: ~S" (refusal answer))
    (when (typep answer 'queues)
      (is (equal "postal.14" (queues-name answer)))
      (is (equal "postal" (queues-project answer)))
      (is (eq t (queues-stranded answer)))))
  (let ((answer (read-as-human :queues)))
    (is (typep answer 'queues) "queues defaults: ~S" (refusal answer))
    (when (typep answer 'queues)
      (is (null (queues-name answer)) "queues default name")
      (is (null (queues-project answer)) "queues default project")
      (is (null (queues-stranded answer)) "queues default stranded")))
  ;; list-agents.retired for the human
  (let ((answer (read-as-human :list-agents :set (raw-fields "retired" "true"))))
    (is (typep answer 'list-agents) "retired true: ~S" (refusal answer))
    (when (typep answer 'list-agents)
      (is (eq t (list-agents-retired answer)) "retired true")))
  (let ((answer (read-as-human :list-agents :set (raw-fields "retired" "false"))))
    (is (typep answer 'list-agents) "retired false: ~S" (refusal answer))
    (when (typep answer 'list-agents)
      (is (null (list-agents-retired answer)) "retired false")))
  (let ((answer (read-as-human :list-agents)))
    (is (typep answer 'list-agents))
    (when (typep answer 'list-agents)
      (is (null (list-agents-retired answer)) "retired default"))))

(test human-field-forms-are-refused-for-an-adapter
  (let ((prefix (subseq *delivery-uuid* 0 8)))
    (dolist (case (list
                   (list :send "to" (json-string "postal"))
                   (list :send "follows" (json-string prefix))
                   (list :reply "delivery" (json-string prefix))
                   (list :status "message" (json-string prefix))
                   (list :ack "deliveries" (json-array (list (json-string prefix))))
                   (list :list-agents "retired" "true")))
      (destructuring-bind (kind field raw) case
        (let ((answer (read-as-adapter kind :set (raw-fields field raw))))
          (is (equal (list :bad-message *mail-id*) (answer-summary answer))
              "adapter ~A ~A" kind field)
          (is (search field (or (error-message answer) ""))
              "adapter ~A ~A names the field" kind field))))
    (let ((answer (read-as-human :send :set (raw-fields "to" (json-string "postal")))))
      (is (typep answer 'send) "human send to a name: ~S" (refusal answer))
      (when (typep answer 'send)
        (is (equal "postal" (send-to answer)) "send-to is the name string")))
    (let ((answer (read-as-human :send
                                 :set (raw-fields "follows" (json-string prefix)))))
      (is (typep answer 'send) "human follows: ~S" (refusal answer))
      (when (typep answer 'send)
        (is (equal prefix (send-follows answer)) "human follows keeps the string")))
    (let ((answer (read-as-human :reply
                                 :set (raw-fields "delivery" (json-string prefix)))))
      (is (typep answer 'reply) "human reply: ~S" (refusal answer))
      (when (typep answer 'reply)
        (is (equal prefix (reply-delivery answer)) "human delivery keeps the string")))
    (let ((answer (read-as-human :status
                                 :set (raw-fields "message" (json-string prefix)))))
      (is (typep answer 'status) "human status: ~S" (refusal answer))
      (when (typep answer 'status)
        (is (equal prefix (status-message answer)) "human message keeps the string")))
    (let ((answer (read-as-human
                   :ack
                   :set (raw-fields "deliveries"
                                    (json-array (list (json-string prefix)))))))
      (is (typep answer 'ack) "human ack: ~S" (refusal answer))
      (when (typep answer 'ack)
        (is (equal (list prefix) (ack-deliveries answer))
            "human delivery keeps the string")))
    (let ((answer (read-as-human :list-agents :set (raw-fields "retired" "true"))))
      (is (typep answer 'list-agents))
      (when (typep answer 'list-agents)
        (is (eq t (list-agents-retired answer)) "human retired reads true")))))

(test send-to-human-is-refused-from-the-human
  (let ((answer (read-as-human :send :set (raw-fields "to" (json-string "human")))))
    (is (typep answer 'protocol-error))
    (is (equal (list :bad-message *mail-id*) (answer-summary answer))
        "the human does not write to itself"))
  (let ((answer (read-as-adapter :send :set (raw-fields "to" (json-string "human")))))
    (is (typep answer 'send) "adapter to human: ~S" (refusal answer))
    (when (typep answer 'send)
      (is (eq :human (send-to answer)) "an adapter still reads :human"))))

(test cap-of-human-is-bad-message
  (let* ((fields `(("type" . "\"cap\"") ("id" . ,(json-string *mail-id*))
                   ("launch" . "\"human\"")))
         (answer (read-request (utf8-octets (json-object-text fields)) :admin :admin)))
    (is (typep answer 'protocol-error) "~S" (refusal answer))
    (is (equal (list :bad-message *mail-id*) (answer-summary answer))
        "the human has no cap")))

(test a-prefix-is-6-to-36-characters-of-a-lower-case-uuid
  (dolist (prefix (list "abcdef" "b7a1f0" "aaaaaaaa-" "aaaaaaaa-bbbb"
                        *delivery-uuid*))
    (is (uuid-prefix-p prefix) "~S is a prefix" prefix))
  (dolist (bad (list "abcde"
                     (concatenate 'string *delivery-uuid* "0")
                     (string-upcase *delivery-uuid*)
                     "ABCDEF"
                     "aaaa-aaa"
                     "aaaaaaaa--"
                     "gggggg"))
    (is (not (uuid-prefix-p bad)) "~S is not a prefix" bad))
  (let ((answer (read-as-human :reply
                               :set (raw-fields "delivery" (json-string "abcde")))))
    (is (equal (list :bad-message *mail-id*) (answer-summary answer))
        "a 5-character prefix is bad-message from the human")))

(test owner-hello-result-and-the-event-line
  (is (equalp
       (utf8-octets
        (format nil "{\"type\":\"result\",\"id\":\"~A\",\"value\":{\"owner\":\"human\"}}"
                *hello-id*))
       (message-line (owner-hello-result *hello-id* :human))))
  (is (equalp
       (utf8-octets
        (format nil "{\"type\":\"result\",\"id\":\"~A\",\"value\":{\"owner\":\"admin\"}}"
                *hello-id*))
       (message-line (owner-hello-result *hello-id* :admin))))
  (is (equalp
       (utf8-octets
        "{\"type\":\"event\",\"event\":\"message\",\"at\":\"2026-12-22T10:15:02.123Z\",\"from\":\"human\",\"count\":2}")
       (message-line (make-event "message"
                                 "2026-12-22T10:15:02.123Z"
                                 '(("from" . "human") ("count" . 2)))))))

(test a-refused-hello-leaves-the-next-request-hello-required
  (let* ((hello-line
           (utf8-octets
            (json-object-text *hello-fields*
                              :omit '("instance" "started" "wake")
                              :set '(("role" . "\"human\"")))))
         (refused (read-request hello-line :human nil))
         (next (read-request
                (utf8-octets (json-object-text (base-fields :inbox)))
                :human nil)))
    (is (equal (list :bad-message *hello-id*) (answer-summary refused))
        "the human hello with a run field is refused")
    (is (equal (list :hello-required *mail-id*) (answer-summary next))
        "after a refused hello, role NIL is still hello-required")))

;;; Rally requests (SL-008 PHASE-02)

(defun rally-open-fields (&rest names-and-raws)
  "The raw fields that give rally-open a referee, with NAMES-AND-RAWS replacing its defaults."
  (let ((fields (list (cons "referee" (json-string "doctrine-rv"))
                      (cons "ref" (json-string "RV-042"))
                      (cons "mine" (json-string "responder"))
                      (cons "theirs" (json-string "raiser")))))
    (loop for (name raw) on names-and-raws by #'cddr
          do (setf (cdr (assoc name fields :test #'string=)) raw))
    fields))

(defun refused-as (code answer)
  (and (typep answer 'protocol-error) (eq code (protocol-error-code answer))))

(test rally-open-reads-its-fields-with-or-without-a-referee
  (let ((answer (read-as-adapter :rally-open)))
    (is (typep answer 'rally-open) "~S" (refusal answer))
    (when (typep answer 'rally-open)
      (is (equal *peer-launch* (launch-id-text (rally-open-with answer)))
          "with is a launch ID")
      (is (null (rally-open-limit answer)))
      (is (null (rally-open-referee answer)))))
  (let ((answer (read-as-adapter :rally-open
                                 :set (append (raw-fields "limit" "20") (rally-open-fields)))))
    (is (typep answer 'rally-open) "~S" (refusal answer))
    (when (typep answer 'rally-open)
      (is (eql 20 (rally-open-limit answer)))
      (is (equal '("doctrine-rv" "RV-042" "responder" "raiser")
                 (list (rally-open-referee answer) (rally-open-reference answer)
                       (rally-open-mine answer) (rally-open-theirs answer)))))))

(test rally-open-with-and-limit
  (dolist (bad (list "\"postal\"" "\"human\"" "7" "null"))
    (is (refused-as :bad-message
                    (read-as-adapter :rally-open :set (raw-fields "with" bad)))
        "with ~A" bad))
  (is (refused-as :bad-message (read-as-adapter :rally-open :omit '("with"))))
  (dolist (limit '(1 20))
    (let ((answer (read-as-adapter :rally-open
                                   :set (raw-fields "limit" (princ-to-string limit)))))
      (is (and (typep answer 'rally-open) (eql limit (rally-open-limit answer)))
          "limit ~D: ~S" limit (refusal answer))))
  (is (refused-as :field-too-long (read-as-adapter :rally-open :set (raw-fields "limit" "21")))
      "limit 21")
  (dolist (bad '("0" "-1" "1.5" "\"5\"" "null"))
    (is (refused-as :bad-message (read-as-adapter :rally-open :set (raw-fields "limit" bad)))
        "limit ~A" bad)))

(test the-referee-fields-come-all-four-or-none
  (loop for omitted in '("referee" "ref" "mine" "theirs")
        for fields = (remove omitted (rally-open-fields) :key #'car :test #'string=)
        do (is (equal (list :bad-message *mail-id*)
                      (answer-summary (read-as-adapter :rally-open :set fields)))
               "without ~A" omitted)
           (is (search "all four" (or (error-message
                                       (read-as-adapter :rally-open :set fields))
                                      ""))
               "without ~A says why" omitted))
  (is (typep (read-as-adapter :rally-open :set (rally-open-fields)) 'rally-open)))

(test the-referee-ref-and-label-grammars
  (flet ((open-with (&rest changes)
           (read-as-adapter :rally-open :set (apply #'rally-open-fields changes))))
    (dolist (good '("a" "0x" "doctrine-rv" "a-b-9"))
      (is (typep (open-with "referee" (json-string good)) 'rally-open) "referee ~A" good))
    (dolist (bad '("" "-a" "A" "a_b" "a.b" "a b" "é"))
      (is (refused-as :bad-message (open-with "referee" (json-string bad)))
          "referee ~S" bad))
    (dolist (good '("R" "RV-042" "a.b:c_d-e" "9"))
      (is (typep (open-with "ref" (json-string good)) 'rally-open) "ref ~A" good))
    (dolist (bad '("" "-RV" ".x" ":x" "a b" "a/b" "é"))
      (is (refused-as :bad-message (open-with "ref" (json-string bad))) "ref ~S" bad))
    (dolist (field '("mine" "theirs"))
      (let ((other (if (string= field "mine") "theirs" "mine")))
        (dolist (good '("a" "r.e-s_p" "0x"))
          (is (typep (open-with field (json-string good) other (json-string "zz"))
                     'rally-open)
              "~A ~A" field good))
        (dolist (bad '("" "R" "-a" "_a" "a:b" "a b"))
          (is (refused-as :bad-message (open-with field (json-string bad)))
              "~A ~S" field bad))))))

(test the-referee-ref-and-labels-at-and-over-64-characters
  (flet ((open-with (&rest changes)
           (read-as-adapter :rally-open :set (apply #'rally-open-fields changes))))
    (dolist (field '("referee" "ref" "mine" "theirs"))
      (is (typep (open-with field (json-string (filled-string 64 #\b))) 'rally-open)
          "~A of 64" field)
      (is (refused-as :field-too-long (open-with field (json-string (filled-string 65 #\b))))
          "~A of 65" field))))

(test equal-labels-are-refused
  (is (equal (list :bad-message *mail-id*)
             (answer-summary
              (read-as-adapter :rally-open
                               :set (rally-open-fields "mine" (json-string "same")
                                                       "theirs" (json-string "same")))))))

(test rally-open-refuses-an-unknown-field
  (is (refused-as :bad-message
                  (read-as-adapter :rally-open :set (raw-fields "conversation" "\"x\"")))))

(test rally-close-reads-a-rally-and-an-optional-text
  (let ((answer (read-as-adapter :rally-close)))
    (is (typep answer 'rally-close) "~S" (refusal answer))
    (when (typep answer 'rally-close)
      (is (equal *rally-id* (rally-close-rally answer)))
      (is (null (rally-close-text answer)))))
  (let ((answer (read-as-adapter :rally-close :set (raw-fields "text" "\"Done.\\n\""))))
    (is (and (typep answer 'rally-close) (equal (format nil "Done.~%") (rally-close-text answer)))
        "~S" (refusal answer)))
  (is (refused-as :bad-message (read-as-adapter :rally-close :set (raw-fields "text" "\"\""))))
  (is (refused-as :bad-message (read-as-adapter :rally-close :set (raw-fields "text" "null"))))
  (is (refused-as :bad-message (read-as-adapter :rally-close :omit '("rally"))))
  (is (typep (read-as-adapter :rally-close
                              :set (raw-fields "text" (json-string (filled-string 65536))))
             'rally-close))
  (is (refused-as :field-too-long
                  (read-as-adapter :rally-close
                                   :set (raw-fields "text" (json-string (filled-string 65537)))))))

(test rally-close-takes-a-uuid-and-no-prefix
  (dolist (bad (list (subseq *rally-id* 0 8) (string-upcase *rally-id*)))
    (is (refused-as :bad-message
                    (read-as-adapter :rally-close :set (raw-fields "rally" (json-string bad))))
        "~A" bad)))

(test rally-show-takes-a-uuid-on-a-launch-socket-and-a-prefix-or-uuid-for-the-human
  (let ((prefix (subseq *rally-id* 0 6)))
    (let ((answer (read-as-adapter :rally-show)))
      (is (and (typep answer 'rally-show) (null (rally-show-rally answer))) "~S" (refusal answer)))
    (is (refused-as :bad-message
                    (read-as-adapter :rally-show :set (raw-fields "rally" (json-string prefix)))))
    (is (equal *rally-id*
               (rally-show-rally (read-as-adapter :rally-show
                                                  :set (raw-fields "rally"
                                                                   (json-string *rally-id*))))))
    (dolist (good (list prefix (subseq *rally-id* 0 13) *rally-id*))
      (let ((answer (read-as-human :rally-show :set (raw-fields "rally" (json-string good)))))
        (is (and (typep answer 'rally-show) (equal good (rally-show-rally answer)))
            "human ~A: ~S" good (refusal answer))))
    (let ((answer (read-as-human :rally-show)))
      (is (and (typep answer 'rally-show) (null (rally-show-rally answer)))
          "~S" (refusal answer)))
    (dolist (bad (list (subseq *rally-id* 0 5) (string-upcase prefix) "null"))
      (is (refused-as :bad-message
                      (read-as-human :rally-show :set (raw-fields "rally" (json-string bad))))
          "human ~A" bad))))

(test rally-stop-takes-a-uuid-or-a-prefix-from-the-human
  (dolist (good (list (subseq *rally-id* 0 6) *rally-id*))
    (let ((answer (read-as-human :rally-stop :set (raw-fields "rally" (json-string good)))))
      (is (and (typep answer 'rally-stop) (equal good (rally-stop-rally answer)))
          "~A: ~S" good (refusal answer))))
  (dolist (bad (list (subseq *rally-id* 0 5) "zzzzzz"))
    (is (refused-as :bad-message
                    (read-as-human :rally-stop :set (raw-fields "rally" (json-string bad))))
        "~A" bad))
  (is (refused-as :bad-message (read-as-human :rally-stop :omit '("rally")))))

(test stop-check-and-report-interrupt-read-their-field
  (let ((answer (read-as-adapter :stop-check)))
    (is (and (typep answer 'stop-check) (equal *attempt-id* (stop-check-attempt answer)))
        "~S" (refusal answer)))
  (dolist (bad (list (subseq *attempt-id* 0 8) (string-upcase *attempt-id*) "null"))
    (is (refused-as :bad-message
                    (read-as-adapter :stop-check :set (raw-fields "attempt" (json-string bad))))
        "attempt ~A" bad))
  (is (refused-as :bad-message (read-as-adapter :stop-check :omit '("attempt"))))
  (let ((answer (read-as-adapter :report-interrupt)))
    (is (and (typep answer 'report-interrupt) (equal *turn-uuid* (report-interrupt-turn answer)))
        "~S" (refusal answer)))
  (is (typep (read-as-adapter :report-interrupt
                              :set (raw-fields "turn" (json-string (filled-string 200))))
             'report-interrupt))
  (is (refused-as :bad-message
                  (read-as-adapter :report-interrupt
                                   :set (raw-fields "turn" (json-string (filled-string 201))))))
  (dolist (bad '("\"\"" "null" "7"))
    (is (refused-as :bad-message (read-as-adapter :report-interrupt
                                                   :set (raw-fields "turn" bad)))
        "turn ~A" bad))
  (is (refused-as :bad-message (read-as-adapter :report-interrupt :omit '("turn")))))

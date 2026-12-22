;;;; The examples that this suite and the client's both read: protocol/examples/.
;;;; The directory of a file is its kind, and for an invalid request also its code.

(in-package #:postal-broker/core/tests)
(in-suite :core)

(defun error-code-named (name)
  "The error code that is printed as NAME, or NIL."
  (let ((code (find-symbol (string-upcase name) :keyword)))
    (and (typep code 'error-code)
         (string= name (string-downcase code))
         code)))

(defun example-owner (directory)
  "The owner that the subdirectory DIRECTORY names, or NIL."
  (cond ((equal directory "human") :human)
        ((equal directory "admin") :admin)))

(defun example-kind (path)
  "The kind of the example at PATH, the error code if it is an invalid request, and its
owner and role: a file directly under a kind (or an invalid code) is a launch example,
role adapter, and a subdirectory human/ or admin/ makes the owner and role the same.
Signals an error when PATH is not where an example belongs, so that none is skipped."
  (let* ((parts (uiop:split-string path :separator "/"))
         (kind (first parts))
         (rest (rest parts))
         (code nil))
    (when (equal kind "invalid-requests")
      (setf code (error-code-named (first rest))
            rest (rest rest)))
    (let ((owner :launch)
          (role :adapter))
      (when (= (length rest) 2)
        (let ((named (example-owner (first rest))))
          (when named
            (setf owner named
                  role named
                  rest (rest rest)))))
      (unless (and (uiop:string-suffix-p path ".json")
                   (= (length rest) 1)
                   (or (eq owner :launch) (member owner '(:human :admin)))
                   (if (equal kind "invalid-requests")
                       code
                       (member kind '("valid-requests" "valid-answers"
                                      "invalid-answers")
                               :test #'string=)))
        (error "Not a known kind of example: ~A" path))
      (values (intern (string-upcase kind) :keyword) code owner role))))

(defun group-examples (paths)
  "A plist from each kind to its examples. An example is a list of its path, its code (for
an invalid request), and its owner and role. Signals an error for a kind without any."
  (let ((groups (list :valid-requests '() :invalid-requests '()
                      :valid-answers '() :invalid-answers '())))
    (dolist (path paths)
      (multiple-value-bind (kind code owner role) (example-kind path)
        (push (list path code owner role) (getf groups kind))))
    (loop for (kind examples) on groups by #'cddr
          unless examples do (error "No examples of kind ~A." kind))
    groups))

(defun examples-directory ()
  (asdf:system-relative-pathname "postal-broker/core" "../protocol/examples/"))

(defun example-paths ()
  "Every file below the directory, whatever its name."
  (loop for path in (directory (merge-pathnames "**/*.*" (examples-directory)))
        when (pathname-name path)
          collect (enough-namestring path (truename (examples-directory)))))

(defun examples (kind)
  (getf (group-examples (example-paths)) kind))

(defun example-octets (path)
  (with-open-file (in (merge-pathnames path (examples-directory))
                      :element-type '(unsigned-byte 8))
    (let ((octets (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence octets in)
      octets)))

(defun read-example-request (octets owner role)
  "Read OCTETS as the example of OWNER and ROLE: the first message if it is a hello,
else as a later one."
  (let* ((object (read-object octets))
         (hello-p (and object (equal "hello" (gethash "type" object))))
         (socket-owner (if (eq owner :launch)
                           (launch-id-from "sample@1-2")
                           owner)))
    (read-request octets socket-owner (unless hello-p role))))

(defparameter *one-of-each-kind*
  '("valid-requests/a.json" "invalid-requests/bad-message/b.json"
    "valid-answers/c.json" "invalid-answers/d.json"))

(test an-empty-or-unknown-kind-is-an-error
  (is (equal '(:valid-requests (("valid-requests/a.json" nil :launch :adapter))
               :invalid-requests (("invalid-requests/bad-message/b.json" :bad-message
                                   :launch :adapter))
               :valid-answers (("valid-answers/c.json" nil :launch :adapter))
               :invalid-answers (("invalid-answers/d.json" nil :launch :adapter)))
             (group-examples *one-of-each-kind*)))
  (is (equal '(:valid-requests nil :human :human)
             (multiple-value-list (example-kind "valid-requests/human/a.json"))))
  (is (equal '(:invalid-requests :bad-message :admin :admin)
             (multiple-value-list
              (example-kind "invalid-requests/bad-message/admin/a.json"))))
  (is (refuses-p #'group-examples '(())))
  (dolist (path *one-of-each-kind*)
    (is (refuses-p #'group-examples (list (remove path *one-of-each-kind*)))
        "Accepted without ~A" path))
  (dolist (path '("other/a.json" "a.json" "valid-requests/a" "valid-requests/a.txt"
                  "valid-requests/deeper/a.json" "/valid-requests/a.json"
                  "invalid-requests/a.json" "invalid-requests/no-such-code/a.json"
                  "invalid-requests/BAD-MESSAGE/a.json"
                  "invalid-requests/bad-message/deeper/a.json"))
    (is (refuses-p #'group-examples (list (cons path *one-of-each-kind*)))
        "Accepted ~A" path)))

(defun keyword-named (string)
  (and string (intern (string-upcase string) :keyword)))

(defun json-null-p (value)
  (eq value 'null))

(defun claimed-value (object name)
  "What a self-identify slot holds for the field NAME of OBJECT: :UNCHANGED when it is
omitted, NIL for null, and else the string or the list of strings."
  (multiple-value-bind (value present-p) (gethash name object)
    (cond ((not present-p) :unchanged)
          ((json-null-p value) nil)
          ((stringp value) value)
          (t (coerce value 'list)))))

(defun claimed-conversation (object)
  "The conversation slot for the claim {\"id\": S} or {\"current\": true} of OBJECT."
  (let ((claim (gethash "conversation" object)))
    (if (gethash "current" claim) :current (gethash "id" claim))))

(defun recipient-named (name)
  "What the recipient slot holds for the text NAME: :HUMAN or the text of a launch ID."
  (if (string= name "human") :human name))

(defun content-without-type-and-id-p (object content)
  "True when the hash table CONTENT holds the fields of OBJECT but type and id."
  (let ((expected (make-hash-table :test #'equal)))
    (loop for key being the hash-keys of object using (hash-value value)
          unless (member key '("type" "id") :test #'string=)
            do (setf (gethash key expected) value))
    (and (eq 'equal (hash-table-test content))
         (json-equal expected content))))

(defun outcome-of-object (object)
  "The outcome and the reason that the JSON object OBJECT, a result or an error, says
for a wake: an error is no effect, with its own reason."
  (if (equal "error" (gethash "type" object))
      (values :no-effect (reason-of-error (gethash "code" object)
                                          (gethash "message" object)))
      (let ((value (gethash "value" object)))
        (values (keyword-named (gethash "outcome" value)) (gethash "reason" value)))))

(defun same-values-p (object request)
  "True when the slots of REQUEST, and its content when it has one, hold what the JSON
object OBJECT says. A wake-result is read from a result or an error."
  (flet ((field (name) (gethash name object)))
    (flet ((same-type-and-id-p (type)
             (and (equal type (field "type"))
                  (equal (field "id") (request-id request))))
           (same-content-p ()
             (content-without-type-and-id-p object (recorded-request-content request))))
      (etypecase request
        (hello (and (equal "hello" (field "type"))
                    (equal (field "id") (request-id request))
                    (equal (field "run") (hello-run request))
                    (eq (keyword-named (field "role")) (hello-role request))
                    (equal (field "instance") (hello-instance request))
                    (eql (field "started") (hello-started request))
                    (eq (keyword-named (field "wake")) (hello-wake request))))
        (report-turn
         (and (same-type-and-id-p "report-turn")
              (equal (field "conversation")
                     (report-conversation-conversation request))
              (equal (field "turn") (report-turn-turn request))))
        (report-conversation
         (and (same-type-and-id-p "report-conversation")
              (equal (field "conversation")
                     (report-conversation-conversation request))))
        (report-notice
         (and (same-type-and-id-p "report-notice")
              (equal (coerce (field "deliveries") 'list)
                     (report-notice-deliveries request))))
        (wake-result
         (and (member (field "type") '("result" "error") :test #'equal)
              (equal (field "id") (request-id request))
              (multiple-value-bind (outcome reason) (outcome-of-object object)
                (and (eq outcome (wake-result-outcome request))
                     (equal reason (wake-result-reason request))))))
        (list-agents
         (and (same-type-and-id-p "list-agents")
              (eq (and (field "all") t) (list-agents-all request))
              (eq (and (field "retired") t) (list-agents-retired request))))
        (self-identify
         (and (same-type-and-id-p "self-identify")
              (equal (claimed-conversation object) (self-identify-conversation request))
              (equal (claimed-value object "role") (self-identify-role request))
              (equal (claimed-value object "summary") (self-identify-summary request))
              (equal (claimed-value object "refs") (self-identify-refs request))
              (same-content-p)))
        (send
         (and (same-type-and-id-p "send")
              (let ((to (send-to request)))
                (equal (recipient-named (field "to"))
                       (if (typep to 'launch-id) (launch-id-text to) to)))
              (equal (field "text") (send-text request))
              (eq (and (field "quiet") t) (send-quiet request))
              (equal (field "follows") (send-follows request))
              (same-content-p)))
        (inbox
         (same-type-and-id-p "inbox"))
        (reply
         (and (same-type-and-id-p "reply")
              (equal (field "delivery") (reply-delivery request))
              (equal (field "text") (reply-text request))
              (same-content-p)))
        (ack
         (and (same-type-and-id-p "ack")
              (equal (coerce (field "deliveries") 'list) (ack-deliveries request))
              (same-content-p)))
        (status
         (and (same-type-and-id-p "status")
              (equal (field "message") (status-message request))))
        (queues
         (and (same-type-and-id-p "queues")
              (equal (field "name") (queues-name request))
              (equal (field "project") (queues-project request))
              (eq (and (field "stranded") t) (queues-stranded request))))
        (thread
         (and (same-type-and-id-p "thread")
              (equal (field "address") (thread-address request))
              (eql (or (field "limit") 50) (thread-limit request))
              (eq (and (field "full") t) (thread-full request))))
        (tail
         (and (same-type-and-id-p "tail")
              (eql (or (field "history") 0) (tail-history request))
              (eq (and (field "full") t) (tail-full request))))
        (cap
         (and (same-type-and-id-p "cap")
              (equal (field "launch") (cap-launch request))
              (let ((set (multiple-value-bind (value present-p)
                             (gethash "set" object)
                           (cond ((not present-p) :absent)
                                 ((json-null-p value) nil)
                                 (t value)))))
                (equal set (cap-set request)))))
        (rally-open
         (and (same-type-and-id-p "rally-open")
              (equal (field "with") (launch-id-text (rally-open-with request)))
              (eql (field "limit") (rally-open-limit request))
              (equal (field "referee") (rally-open-referee request))
              (equal (field "ref") (rally-open-reference request))
              (equal (field "mine") (rally-open-mine request))
              (equal (field "theirs") (rally-open-theirs request))
              (same-content-p)))
        (rally-close
         (and (same-type-and-id-p "rally-close")
              (equal (field "rally") (rally-close-rally request))
              (equal (field "text") (rally-close-text request))
              (same-content-p)))
        (rally-stop
         (and (same-type-and-id-p "rally-stop")
              (equal (field "rally") (rally-stop-rally request))
              (same-content-p)))
        (rally-show
         (and (same-type-and-id-p "rally-show")
              (equal (field "rally") (rally-show-rally request))))
        (stop-check
         (and (same-type-and-id-p "stop-check")
              (equal (field "attempt") (stop-check-attempt request))))
        (report-interrupt
         (and (same-type-and-id-p "report-interrupt")
              (equal (field "turn") (report-interrupt-turn request))))
        (protocol-error nil)))))

(test every-valid-request-is-accepted
  (dolist (example (examples :valid-requests))
    (destructuring-bind (path code owner role) example
      (declare (ignore code))
      (let* ((octets (example-octets path))
             (request (read-example-request octets owner role)))
        (is (same-values-p (read-object octets) request)
            "~A gave ~S" path (refusal request))))))

(test every-invalid-request-gets-its-code
  (dolist (example (examples :invalid-requests))
    (destructuring-bind (path code owner role) example
      (let ((answer (read-example-request (example-octets path) owner role)))
        (is (and (typep answer 'protocol-error)
                 (eq code (protocol-error-code answer)))
            "~A gave ~S" path (refusal answer))))))

(test the-same-cap-payload-is-valid-for-the-admin-and-wrong-socket-on-a-launch-socket
  (let ((admin (example-octets "valid-requests/admin/cap-set-10.json"))
        (launch (example-octets "invalid-requests/wrong-socket/cap-on-a-launch-socket.json")))
    (is (equalp admin launch))
    (let ((request (read-example-request admin :admin :admin))
          (refusal (read-example-request launch :launch :adapter)))
      (is (typep request 'cap))
      (is (and (typep refusal 'protocol-error)
               (eq :wrong-socket (protocol-error-code refusal)))))))

(defun event-of-object (object)
  "The event that the JSON object OBJECT describes."
  (let ((fields '()))
    (maphash (lambda (key value)
               (unless (member key '("type" "event" "at") :test #'string=)
                 (push (cons key value) fields)))
             object)
    (make-event (gethash "event" object)
                (gethash "at" object)
                (nreverse fields))))

(defun hello-result-example-p (path)
  "True for the answer example at PATH that is the result of a hello."
  (uiop:string-prefix-p "result-of-hello" (file-namestring path)))

(defun answer-with-values-of (path object)
  "The answer that the example at PATH, the JSON object OBJECT, says. A hello's and a
report's have their own makers, a wake is a request of the broker, an event goes through
the event maker, and every other result is made generically."
  (flet ((field (name) (gethash name object)))
    (let ((id (if (eq (field "id") 'null) nil (field "id"))))
      (cond ((equal (field "type") "wake")
             (make-wake-request id (field "conversation")))
            ((equal (field "type") "event")
             (event-of-object object))
            ((equal (field "type") "error")
             (make-protocol-error (error-code-named (field "code"))
                                  (field "message") id))
            ((hello-result-example-p path)
             (let ((value (field "value")))
               (if (gethash "owner" value)
                   (owner-hello-result id (keyword-named (gethash "owner" value)))
                   (hello-result id (gethash "launch" value)))))
            ((zerop (hash-table-count (field "value")))
             (report-result id))
            (t
             (make-result id (field "value")))))))

(test every-valid-answer-is-produced
  (loop for (path) in (examples :valid-answers)
        for expected = (read-object (example-octets path))
        for line = (message-line (answer-with-values-of path expected))
        do (is (json-equal expected (read-object line))
               "~A gave ~A" path (sb-ext:octets-to-string line))))

(defun valid-request-examples ()
  "A list of the path, JSON object and request of every valid request example."
  (loop for example in (examples :valid-requests)
        collect (destructuring-bind (path code owner role) example
                  (declare (ignore code))
                  (let ((octets (example-octets path)))
                    (list path (read-object octets)
                          (read-example-request octets owner role))))))

(defun reads-like-an-omitted-all-p (object request)
  "True when OBJECT and REQUEST are a list-agents that says all false, or says no all.
Those two are one request, so no slot tells them apart."
  (and (equal "list-agents" (gethash "type" object))
       (typep request 'list-agents)
       (not (gethash "all" object))
       (not (list-agents-all request))))

(test same-values-p-holds-only-for-the-request-that-the-object-says
  (let ((examples (valid-request-examples)))
    (is (< 40 (length examples)))
    (dolist (one examples)
      (dolist (other examples)
        (destructuring-bind (path-a object-a request-a) one
          (declare (ignore request-a))
          (destructuring-bind (path-b object-b request-b) other
            (declare (ignore object-b))
            (let ((same (and (same-values-p object-a request-b) t)))
              (cond ((eq one other)
                     (is (eq t same) "~A" path-a))
                    ((reads-like-an-omitted-all-p object-a request-b))
                    (t
                     (is (not same) "~A against the request of ~A" path-a path-b))))))))))

(test same-values-p-fails-on-a-wrong-content
  (loop for (path object request) in (valid-request-examples)
        when (typep request 'recorded-request)
          do (let ((content (recorded-request-content request)))
               (is (same-values-p object request) "~A" path)
               (setf (gethash "extra" content) 1)
               (is (not (same-values-p object request)) "~A with a field more" path)
               (remhash "extra" content)
               (loop for key in (loop for key being the hash-keys of content collect key)
                     do (let ((value (gethash key content)))
                          (remhash key content)
                          (is (not (same-values-p object request))
                              "~A without ~A" path key)
                          (setf (gethash key content) 'changed)
                          (is (not (same-values-p object request))
                              "~A with ~A changed" path key)
                          (setf (gethash key content) value)))
               (is (same-values-p object request) "~A restored" path))))

;;; The rally examples (SL-008 PHASE-02)

(defparameter *rally-request-types*
  '("rally-open" "rally-close" "rally-show" "stop-check" "report-interrupt" "rally-stop"))

(defun example-types (kind)
  "The type of each request in the examples of KIND that is a JSON object, a list of strings."
  (loop for (path) in (examples kind)
        for object = (read-object (example-octets path))
        when object collect (gethash "type" object)))

(test each-rally-request-has-a-valid-and-an-invalid-example
  (dolist (kind '(:valid-requests :invalid-requests))
    (let ((types (example-types kind)))
      (dolist (type *rally-request-types*)
        (is (member type types :test #'equal) "~A has an example in ~A" type kind)))))

(test an-inbox-answer-holds-a-turn-notice-and-a-rally-notice
  (let* ((value (gethash "value"
                         (read-object
                          (example-octets
                           "valid-answers/result-of-inbox-with-rally-notices.json"))))
         (entries (coerce (gethash "deliveries" value) 'list)))
    (is (equal '("turn-notice" "rally-notice")
               (mapcar (lambda (entry) (gethash "kind" entry)) entries)))
    (dolist (entry entries)
      (is (null (set-exclusive-or '("kind" "delivery" "message" "rally" "text" "sent_at")
                                  (loop for key being the hash-keys of entry collect key)
                                  :test #'string=))
          "an inbox notice has these fields and no sender"))))

(test a-stop-check-answer-says-hold-pending-allowed-or-expired
  (flet ((value (name)
           (gethash "value" (read-object
                             (example-octets (format nil "valid-answers/result-of-stop-check-~A.json"
                                                     name))))))
    (is (eq t (gethash "hold" (value "hold"))))
    (is (eq t (gethash "pending" (value "pending"))))
    (is (not (nth-value 1 (gethash "rally" (value "allowed")))) "no rally, no words")
    (is (stringp (gethash "words" (value "allowed-in-a-rally"))))
    (is (eq t (gethash "expired" (value "expired"))))))

;;;; The socket protocol: read one request, print one answer.

(defpackage #:postal-broker/core/protocol
  (:use #:cl)
  (:local-nicknames (#:jzon #:com.inuoe.jzon))
  (:import-from #:postal-broker/core/json #:read-object)
  (:import-from #:postal-broker/core/fields
                #:field-problem #:unknown-field-problem
                #:uuid-p #:uuid #:clean-string-p)
  (:export #:request #:request-id
           #:hello #:hello-run #:hello-role #:hello-instance
           #:hello-started #:hello-wake
           #:report-conversation #:report-conversation-conversation
           #:protocol-error #:make-protocol-error #:protocol-error-id
           #:protocol-error-code #:protocol-error-message
           #:hello-result #:report-result
           #:error-code #:read-request #:closes-connection-p #:answer-line))

(in-package #:postal-broker/core/protocol)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defparameter *error-codes*
    '((:hello-required . t)
      (:unsupported-version . t)
      (:too-long . t)
      (:bad-json . t)
      (:unknown-type . nil)
      (:bad-message . nil)
      (:old-run . nil)
      (:retired . t)
      (:too-many-connections . t)
      (:internal . nil))
    "Every code that an error can have, and whether it closes the connection."))

(deftype error-code ()
  `(member ,@(mapcar #'car *error-codes*)))

;;; Requests

(defstruct (request (:constructor nil) (:predicate nil) (:copier nil))
  (id nil :type uuid :read-only t))

(defstruct (hello
            (:include request)
            (:constructor make-hello (id run role instance started wake))
            (:predicate nil)
            (:copier nil))
  "INSTANCE and STARTED are NIL for a hook. WAKE is NIL for a client that cannot be woken."
  (run nil :type uuid :read-only t)
  (role nil :type (member :adapter :hook) :read-only t)
  (instance nil :type (or null uuid) :read-only t)
  (started nil :type (or null (integer 0)) :read-only t)
  (wake nil :type (member :any :conversation nil) :read-only t))

(defstruct (report-conversation
            (:include request)
            (:constructor make-report-conversation (id conversation))
            (:predicate nil)
            (:copier nil))
  (conversation nil :type string :read-only t))

;;; Answers

(defstruct (protocol-error
            (:constructor make-protocol-error (code message &optional id))
            (:predicate nil)
            (:copier nil))
  "ID is NIL when the message had no valid one."
  (code nil :type error-code :read-only t)
  (message nil :type string :read-only t)
  (id nil :type (or null uuid) :read-only t))

(defun closes-connection-p (protocol-error)
  (cdr (assoc (protocol-error-code protocol-error) *error-codes*)))

(defstruct (result
            (:constructor make-result (id value))
            (:predicate nil)
            (:copier nil))
  "VALUE is a JSON object, as a hash table."
  (id nil :type uuid :read-only t)
  (value nil :type hash-table :read-only t))

(defun hello-result (id launch)
  "Tells the client the text of the ID of the launch that it belongs to."
  (let ((value (make-hash-table :test #'equal)))
    (setf (gethash "launch" value) launch)
    (make-result id value)))

(defun report-result (id)
  "Accepts a report. There is nothing to tell, so the value is an empty object."
  (make-result id (make-hash-table :test #'equal)))

(defun answer-line (answer)
  "ANSWER as one line of JSON in UTF-8, without a line ending."
  (sb-ext:string-to-octets
   (with-output-to-string (stream)
     (jzon:with-writer (writer :stream stream)
       (etypecase answer
         (result
          (jzon:write-object writer
                             "type" "result"
                             "id" (result-id answer)
                             "value" (result-value answer)))
         (protocol-error
          (jzon:write-object writer
                             "type" "error"
                             "id" (or (protocol-error-id answer) 'null)
                             "code" (string-downcase (protocol-error-code answer))
                             "message" (protocol-error-message answer))))))
   :external-format :utf-8))

;;; Field rules

(defconstant +version+ 1)

(defun type-p (value)
  "True for any type, known or not. PostgreSQL cannot store U+0000, so no string
may hold it. The rules of the other strings already refuse it."
  (and (stringp value)
       (not (find (code-char 0) value))))

(defun version-p (value)
  (eql value +version+))

(defun start-time-p (value)
  (typep value '(integer 0)))

(defun role-named (value)
  (cdr (assoc value '(("adapter" . :adapter) ("hook" . :hook)) :test #'equal)))

(defun wake-named (value)
  (cdr (assoc value '(("any" . :any) ("conversation" . :conversation)) :test #'equal)))

(defun conversation-p (value)
  (and (clean-string-p value)
       (<= 1 (length value) 200)))

(defparameter *common-rules*
  '(("type" type-p)
    ("id" uuid-p))
  "The fields of every request.")

(defparameter *hook-hello-rules*
  (append *common-rules*
          '(("version" version-p)
            ("run" uuid-p)
            ("role" role-named))))

(defparameter *adapter-hello-rules*
  (append *hook-hello-rules*
          '(("instance" uuid-p)
            ("started" start-time-p)
            ("wake" wake-named :optional))))

(defparameter *report-rules*
  (append *common-rules*
          '(("conversation" conversation-p))))

;;; Reading

(defun valid-id (object)
  (let ((id (gethash "id" object)))
    (and (uuid-p id) id)))

(defun hello-rules (object)
  "A hook may send fewer fields. A bad role breaks either set of rules."
  (if (eq (role-named (gethash "role" object)) :hook)
      *hook-hello-rules*
      *adapter-hello-rules*))

(defun read-fields (object rules make)
  "What MAKE returns for OBJECT, or a protocol-error when OBJECT breaks RULES."
  (let ((problem (or (unknown-field-problem object rules)
                     (field-problem object rules))))
    (if problem
        (make-protocol-error :bad-message problem (valid-id object))
        (funcall make object))))

(defun hello-from (object)
  (make-hello (gethash "id" object)
              (gethash "run" object)
              (role-named (gethash "role" object))
              (gethash "instance" object)
              (gethash "started" object)
              (wake-named (gethash "wake" object))))

(defun report-from (object)
  (make-report-conversation (gethash "id" object)
                            (gethash "conversation" object)))

(defun another-version-p (version)
  "True for a version that a client of another age could send."
  (and (integerp version) (/= version +version+)))

(defun read-message (object greeted-p)
  (let* ((type (gethash "type" object))
         (hello-p (equal type "hello")))
    (flet ((refuse (code message)
             (make-protocol-error code message (valid-id object))))
      (cond ((not (or greeted-p hello-p))
             (refuse :hello-required "the first message must be hello"))
            ((and greeted-p hello-p)
             (refuse :bad-message "this connection has already said hello"))
            ;; Before the fields, because another version may have others.
            ((and hello-p (another-version-p (gethash "version" object)))
             (refuse :unsupported-version
                     (format nil "this broker speaks version ~D" +version+)))
            (hello-p
             (read-fields object (hello-rules object) #'hello-from))
            ((equal type "report-conversation")
             (read-fields object *report-rules* #'report-from))
            ((not (type-p type))
             (refuse :bad-message (field-problem object *common-rules*)))
            (t
             (refuse :unknown-type (format nil "unknown type: ~A" type)))))))

(defun read-request (octets greeted-p)
  "The request in the line OCTETS, or the protocol-error that answers it. GREETED-P
tells whether this connection has had a hello accepted."
  (let ((object (read-object octets)))
    (if object
        (read-message object greeted-p)
        (make-protocol-error :bad-json "not a JSON object in valid UTF-8"))))

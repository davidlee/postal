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

(defun example-kind (path)
  "The kind of the example at PATH, and the error code if it is an invalid request.
Signals an error when PATH is not where an example belongs, so that none is skipped."
  (destructuring-bind (kind &optional code-or-file file &rest deeper)
      (uiop:split-string path :separator "/")
    (let ((code (and file (error-code-named code-or-file))))
      (unless (and (uiop:string-suffix-p path ".json")
                   (null deeper)
                   (if (string= kind "invalid-requests")
                       code
                       (and (null file)
                            (member kind '("valid-requests" "valid-answers"
                                           "invalid-answers")
                                    :test #'string=))))
        (error "Not a known kind of example: ~A" path))
      (values (intern (string-upcase kind) :keyword) code))))

(defun group-examples (paths)
  "A plist from each kind to its examples. An example is a list of its path and, for an
invalid request, its code. Signals an error for a kind without any."
  (let ((groups (list :valid-requests '() :invalid-requests '()
                      :valid-answers '() :invalid-answers '())))
    (dolist (path paths)
      (multiple-value-bind (kind code) (example-kind path)
        (push (list path code) (getf groups kind))))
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

(defun read-example-request (octets)
  "Read OCTETS as the first message if it is a hello, else as a later one."
  (let ((object (read-object octets)))
    (read-request octets
                  (not (and object (equal "hello" (gethash "type" object)))))))

(defun json-equal (a b)
  "True when A and B are the same JSON value. EQUALP would ignore the case of strings."
  (cond ((and (hash-table-p a) (hash-table-p b))
         (and (= (hash-table-count a) (hash-table-count b))
              (loop for key being the hash-keys of a using (hash-value value)
                    always (multiple-value-bind (other present-p) (gethash key b)
                             (and present-p (json-equal value other))))))
        ((and (simple-vector-p a) (simple-vector-p b))
         (and (= (length a) (length b))
              (every #'json-equal a b)))
        ((and (realp a) (realp b))
         (= a b))
        (t (equal a b))))

(defun json-value (raw)
  "The JSON value of raw JSON text, for comparing values."
  (gethash "v" (read-object (utf8-octets (format nil "{\"v\":~A}" raw)))))

(test json-equal-compares-json-values
  (is (json-equal (read-object (utf8-octets "{\"a\":1,\"b\":[true,null,\"x\"]}"))
                  (read-object (utf8-octets "{\"b\":[true,null,\"x\"],\"a\":1}"))))
  (is (not (json-equal (json-value "\"x\"") (json-value "\"X\""))))
  (dolist (pair '(("null" "false") ("null" "[]") ("null" "0")
                  ("false" "[]") ("false" "0") ("[]" "0")
                  ("false" "\"\"") ("0" "\"\"")))
    (is (not (json-equal (json-value (first pair)) (json-value (second pair))))
        "~A and ~A" (first pair) (second pair))))

(defparameter *one-of-each-kind*
  '("valid-requests/a.json" "invalid-requests/bad-message/b.json"
    "valid-answers/c.json" "invalid-answers/d.json"))

(test an-empty-or-unknown-kind-is-an-error
  (is (equal '(:valid-requests (("valid-requests/a.json" nil))
               :invalid-requests (("invalid-requests/bad-message/b.json" :bad-message))
               :valid-answers (("valid-answers/c.json" nil))
               :invalid-answers (("invalid-answers/d.json" nil)))
             (group-examples *one-of-each-kind*)))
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

(defun same-values-p (object request)
  "True when the slots of REQUEST hold what the JSON object OBJECT says."
  (flet ((field (name) (gethash name object)))
    (etypecase request
      (hello (and (equal "hello" (field "type"))
                  (equal (field "id") (request-id request))
                  (equal (field "run") (hello-run request))
                  (eq (keyword-named (field "role")) (hello-role request))
                  (equal (field "instance") (hello-instance request))
                  (eql (field "started") (hello-started request))
                  (eq (keyword-named (field "wake")) (hello-wake request))))
      (report-conversation
       (and (equal "report-conversation" (field "type"))
            (equal (field "id") (request-id request))
            (equal (field "conversation")
                   (report-conversation-conversation request))))
      (protocol-error nil))))

(test every-valid-request-is-accepted
  (loop for (path) in (examples :valid-requests)
        for octets = (example-octets path)
        for request = (read-example-request octets)
        do (is (same-values-p (read-object octets) request)
               "~A gave ~S" path request)))

(test every-invalid-request-gets-its-code
  (loop for (path code) in (examples :invalid-requests)
        for answer = (read-example-request (example-octets path))
        do (is (and (typep answer 'protocol-error)
                    (eq code (protocol-error-code answer)))
               "~A gave ~S" path answer)))

(defun answer-with-values-of (object)
  "The answer that the core makes from the values in the JSON object OBJECT."
  (flet ((field (name) (gethash name object)))
    (let ((id (if (eq (field "id") 'null) nil (field "id"))))
      (cond ((equal (field "type") "error")
             (make-protocol-error (error-code-named (field "code"))
                                  (field "message") id))
            ((gethash "launch" (field "value"))
             (hello-result id (gethash "launch" (field "value"))))
            (t
             (report-result id))))))

(test every-valid-answer-is-produced
  (loop for (path) in (examples :valid-answers)
        for expected = (read-object (example-octets path))
        for line = (answer-line (answer-with-values-of expected))
        do (is (json-equal expected (read-object line))
               "~A gave ~A" path (sb-ext:octets-to-string line))))

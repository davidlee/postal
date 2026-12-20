(in-package #:postal-broker/core/tests)
(in-suite :core)

(test uuid-p-refuses-upper-case-and-wrong-shapes
  (is (uuid-p *run-uuid*))
  (is (not (uuid-p (string-upcase *run-uuid*))))
  (is (not (uuid-p "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5")))
  (is (not (uuid-p "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e0")))
  (is (not (uuid-p "5f0c6a52x8f0e-4b7e-9a55-0d5b7c1f2f5e")))
  (is (not (uuid-p "5f0c6a52-8f0e4b7e--9a55-0d5b7c1f2f5e")))
  (is (not (uuid-p "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5g")))
  (is (not (uuid-p nil)))
  (is (not (uuid-p 1)))
  (is (typep *run-uuid* 'uuid))
  (is (not (typep (string-upcase *run-uuid*) 'uuid))))

(test clean-strings-have-no-control-characters
  (dolist (code '(0 31 127 159))
    (is (not (clean-string-p (chars 97 code 98)))))
  (dolist (code '(32 126 160 233))
    (is (clean-string-p (chars 97 code 98))))
  (is (clean-string-p ""))
  (is (not (clean-string-p nil))))

(test field-problem-names-the-first-problem
  (let* ((object (make-hash-table :test #'equal))
         (rules (list (list "run" (lambda (value) (stringp value)))
                      (list "boot" (lambda (value) (stringp value))))))
    (setf (gethash "run" object) "x")
    (setf (gethash "boot" object) "y")
    (is (null (field-problem object rules)))
    (remhash "boot" object)
    (is (equal "missing field: boot" (field-problem object rules)))
    (setf (gethash "boot" object) nil)
    (is (equal "bad value in field: boot" (field-problem object rules)))
    (setf (gethash "boot" object) 'null)
    (is (equal "bad value in field: boot" (field-problem object rules)))
    (remhash "run" object)
    (is (equal "missing field: run" (field-problem object rules)))))

(test a-rule-may-say-what-a-bad-value-must-be
  (let ((object (make-hash-table :test #'equal))
        (rules (list (list "to" #'stringp nil nil "a launch ID"))))
    (setf (gethash "to" object) 1)
    (is (equal "bad value in field: to: a launch ID" (field-problem object rules)))
    (remhash "to" object)
    (is (equal "missing field: to" (field-problem object rules)))))

(test the-optional-rule-allows-missing-but-checks-present
  (let* ((object (make-hash-table :test #'equal))
         (rules (list (list "run" (lambda (value) (stringp value)))
                      (list "wake"
                            (lambda (value) (member value '("any" "conversation")
                                                     :test #'equal))
                            :optional))))
    (setf (gethash "run" object) "x")
    (is (null (field-problem object rules)))
    (setf (gethash "wake" object) "any")
    (is (null (field-problem object rules)))
    (setf (gethash "wake" object) "never")
    (is (equal "bad value in field: wake" (field-problem object rules)))
    (setf (gethash "wake" object) nil)
    (is (equal "bad value in field: wake" (field-problem object rules)))
    (setf (gethash "wake" object) 'null)
    (is (equal "bad value in field: wake" (field-problem object rules)))
    (remhash "run" object)
    (is (equal "missing field: run" (field-problem object rules)))))

(test unknown-field-problem-names-an-unknown-field
  (let ((rules (list (list "run" (lambda (value) (stringp value)))
                     (list "wake" (lambda (value) (stringp value)) :optional)))
        (object (make-hash-table :test #'equal)))
    (setf (gethash "run" object) "x")
    (is (null (unknown-field-problem object rules)))
    (setf (gethash "wake" object) "any")
    (is (null (unknown-field-problem object rules)))
    (remhash "wake" object)
    (is (null (unknown-field-problem object rules)))
    (setf (gethash "foo" object) 1)
    (is (equal "unknown field: foo" (unknown-field-problem object rules)))
    (setf (gethash "bar" object) 2)
    (is (search "unknown field: " (unknown-field-problem object rules)))))

;;; Limits: a rule is (NAME PREDICATE [:optional [LIMIT]]), and NIL for the third place is required.

(defparameter *limit-calls* '()
  "The values that the limit functions of these tests were asked about, newest first.")

(defun at-most-three-characters-p (value)
  (push value *limit-calls*)
  (<= (length value) 3))

(defun at-most-four-bytes-p (value)
  (push value *limit-calls*)
  (<= (length (utf8-octets value)) 4))

(defun problem-and-code (object rules)
  "The message and the code that FIELD-PROBLEM returns for OBJECT, as a list."
  (multiple-value-list (field-problem object rules)))

(defun object-with (&rest names-and-values)
  "A JSON object of the NAMES-AND-VALUES."
  (let ((object (make-hash-table :test #'equal)))
    (loop for (name value) on names-and-values by #'cddr
          do (setf (gethash name object) value))
    object))

(defparameter *limit-rules*
  (list (list "name" #'stringp nil 'at-most-three-characters-p)
        (list "note" #'stringp :optional 'at-most-four-bytes-p))
  "A required field limited in characters, and an optional one limited in bytes.")

(test a-value-over-its-limit-is-field-too-long-and-any-other-problem-bad-message
  (is (null (first (problem-and-code (object-with "name" "abc") *limit-rules*))))
  (is (equal '("field too long: name" :field-too-long)
             (problem-and-code (object-with "name" "abcd") *limit-rules*)))
  (is (equal '("field too long: note" :field-too-long)
             (problem-and-code (object-with "name" "abc" "note" "abcde") *limit-rules*)))
  (is (equal '("missing field: name" :bad-message)
             (problem-and-code (object-with) *limit-rules*)))
  (is (equal '("bad value in field: name" :bad-message)
             (problem-and-code (object-with "name" 5) *limit-rules*)))
  (is (equal '("bad value in field: note" :bad-message)
             (problem-and-code (object-with "name" "abc" "note" nil) *limit-rules*)))
  (is (equal '("bad value in field: note" :bad-message)
             (problem-and-code (object-with "name" "abc" "note" 'null) *limit-rules*))))

(test the-limit-is-asked-only-about-a-value-that-satisfies-the-predicate
  (let ((*limit-calls* '()))
    (field-problem (object-with "name" 5) *limit-rules*)
    (field-problem (object-with) *limit-rules*)
    (is (equal '() *limit-calls*) "asked about ~S" *limit-calls*))
  (let ((*limit-calls* '()))
    (field-problem (object-with "name" "abc" "note" 5) *limit-rules*)
    (is (equal '("abc") *limit-calls*) "not asked about the bad note: ~S" *limit-calls*)
    (setf *limit-calls* '())
    (field-problem (object-with "name" "abc") *limit-rules*)
    (is (equal '("abc") *limit-calls*) "the absent optional field is not asked about")
    (setf *limit-calls* '())
    (field-problem (object-with "name" "abc" "note" "xy") *limit-rules*)
    (is (equal '("xy" "abc") *limit-calls*))))

(test an-earlier-rule-wins-in-both-directions
  (let ((rules (list (list "first" #'stringp nil 'at-most-three-characters-p)
                     (list "second" #'stringp nil 'at-most-three-characters-p)
                     (list "third" #'integerp))))
    (is (equal '("field too long: first" :field-too-long)
               (problem-and-code (object-with "first" "abcd" "second" 5 "third" "x")
                                 rules))
        "a limit before a bad value")
    (is (equal '("bad value in field: first" :bad-message)
               (problem-and-code (object-with "first" 5 "second" "abcd" "third" 1)
                                 rules))
        "a bad value before a limit")
    (is (equal '("field too long: second" :field-too-long)
               (problem-and-code (object-with "first" "abc" "second" "abcd" "third" "x")
                                 rules))
        "a limit before a later bad value")
    (is (equal '("missing field: second" :bad-message)
               (problem-and-code (object-with "first" "abc" "third" "x") rules))
        "a missing field before a later bad value")
    (is (equal '("bad value in field: third" :bad-message)
               (problem-and-code (object-with "first" "abc" "second" "abc" "third" "x")
                                 rules)))))

(test an-optional-field-with-a-limit-may-be-absent-and-is-limited-when-present
  (let ((rules (list (list "note" #'stringp :optional 'at-most-four-bytes-p))))
    (is (null (first (problem-and-code (object-with) rules))))
    (is (null (first (problem-and-code (object-with "note" "") rules))))
    (is (null (first (problem-and-code (object-with "note" "abcd") rules))))
    (is (equal '("field too long: note" :field-too-long)
               (problem-and-code (object-with "note" "abcde") rules)))))

(defun string-made-of (&rest characters)
  (coerce characters 'string))

(defun limit-problem-message (&rest names-and-values)
  "The message about an object of NAMES-AND-VALUES under *LIMIT-RULES*, or NIL."
  (first (problem-and-code (apply #'object-with names-and-values) *limit-rules*)))

(test a-limit-counts-what-its-function-counts-astral-characters-included
  (let ((astral (code-char #x1F600))
        (accent (code-char #xE9)))
    ;; Three astral characters are 3 characters but 12 bytes.
    (is (null (limit-problem-message "name" (string-made-of astral astral astral))))
    (is (equal "field too long: name"
               (limit-problem-message "name" (string-made-of astral astral astral astral))))
    (is (null (limit-problem-message "name" (string-made-of accent accent accent))))
    (is (null (limit-problem-message "name" "a" "note" (string-made-of astral)))
        "one astral character is 4 bytes")
    (is (equal "field too long: note"
               (limit-problem-message "name" "a" "note" (string-made-of astral astral))))
    (is (null (limit-problem-message "name" "a" "note" (string-made-of accent accent)))
        "two two-byte characters are 4 bytes")
    (is (equal "field too long: note"
               (limit-problem-message "name" "a" "note"
                                      (string-made-of accent accent accent))))))

(test an-unknown-field-is-found-by-rules-that-carry-limits
  (let ((object (object-with "name" "abc" "foo" 1)))
    (is (equal "unknown field: foo" (unknown-field-problem object *limit-rules*)))
    (is (null (unknown-field-problem (object-with "name" "abc" "note" "x") *limit-rules*)))))

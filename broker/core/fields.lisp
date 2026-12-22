;;;; Field rules and character classes shared by the core modules.

(defpackage #:postal-broker/core/fields
  (:use #:cl)
  (:export #:field-problem #:unknown-field-problem #:uuid-p #:uuid-prefix-p #:uuid
           #:clean-string-p #:control-character-p #:ascii-digit-p #:ascii-letter-p
           #:ascii-lower-case-p #:digits-p #:short-id))

(in-package #:postal-broker/core/fields)

(defun short-id (id)
  "The first 8 characters of the ID text ID."
  (subseq id 0 (min 8 (length id))))

(defun ascii-digit-p (character)
  "DIGIT-CHAR-P would also accept the digits of other scripts."
  (char<= #\0 character #\9))

(defun ascii-lower-case-p (character)
  (char<= #\a character #\z))

(defun ascii-letter-p (character)
  "ALPHA-CHAR-P would also accept the letters of other scripts."
  (or (ascii-lower-case-p character)
      (char<= #\A character #\Z)))

(defun digits-p (string)
  "True for one or more ASCII digits and nothing else."
  (and (plusp (length string))
       (every #'ascii-digit-p string)))

(defun lower-case-hex-p (character)
  (or (ascii-digit-p character)
      (char<= #\a character #\f)))

(defun uuid-p (value)
  "Lower case only: PostgreSQL returns lower case, and one UUID must never look
like two."
  (and (stringp value)
       (= (length value) 36)
       (loop for character across value
             for index from 0
             always (if (member index '(8 13 18 23))
                        (char= character #\-)
                        (lower-case-hex-p character)))))

(defun uuid-prefix-p (value)
  "True for 6 to 36 characters that begin some lower-case UUID: hex digits, with
hyphens only at the positions of a UUID. A full UUID is one."
  (and (stringp value)
       (<= 6 (length value) 36)
       (loop for character across value
             for index from 0
             always (if (member index '(8 13 18 23))
                        (char= character #\-)
                        (lower-case-hex-p character)))))

(deftype uuid ()
  '(satisfies uuid-p))

(defun control-character-p (character)
  "True for the characters of Unicode's category Cc."
  (let ((code (char-code character)))
    (or (< code 32) (<= 127 code 159))))

(defun clean-string-p (value)
  "True for a string without control characters."
  (and (stringp value)
       (notany #'control-character-p value)))

(defun field-problem (object rules)
  "The first problem with the JSON object OBJECT, as a message and the code
:BAD-MESSAGE or :FIELD-TOO-LONG, or NIL and NIL. Each rule is a list of a
field's name, the predicate that its value must satisfy, NIL or :OPTIONAL, an
optional limit function on its value, called after the predicate holds, and an
optional text that says what a bad value should have been."
  (loop for (name predicate optional limit expected) in rules
        do (multiple-value-bind (value present-p) (gethash name object)
             (cond ((not present-p)
                    (unless optional
                      (return (values (format nil "missing field: ~A" name)
                                      :bad-message))))
                   ((not (funcall predicate value))
                    (return (values (format nil "bad value in field: ~A~@[: ~A~]"
                                            name expected)
                                    :bad-message)))
                   ((and limit (not (funcall limit value)))
                    (return (values (format nil "field too long: ~A" name)
                                    :field-too-long)))))
        finally (return (values nil nil))))

(defun unknown-field-problem (object rules)
  "Like FIELD-PROBLEM, for a field that no rule names."
  (loop for name being the hash-keys of object
        unless (assoc name rules :test #'string=)
          do (return (format nil "unknown field: ~A" name))))

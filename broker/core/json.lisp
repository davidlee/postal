;;;; Reading a JSON object from octets.

(defpackage #:postal-broker/core/json
  (:use #:cl)
  (:local-nicknames (#:jzon #:com.inuoe.jzon))
  (:export #:read-object #:json-equal #:json-object))

(in-package #:postal-broker/core/json)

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

(defun json-object (&rest keys-and-values)
  "The JSON object with KEYS-AND-VALUES as alternating keys and values."
  (let ((object (make-hash-table :test #'equal)))
    (loop for (key value) on keys-and-values by #'cddr
          do (setf (gethash key object) value))
    object))

(defun surrogate-p (character)
  (<= #xD800 (char-code character) #xDFFF))

(defun valid-text-p (value)
  "True when no string in the JSON value VALUE, keys included, holds half of a
surrogate pair. jzon refuses a lone first half, but not a lone second half."
  (typecase value
    (string (notany #'surrogate-p value))
    (vector (every #'valid-text-p value))
    (hash-table (loop for key being the hash-keys of value using (hash-value item)
                      always (and (valid-text-p key) (valid-text-p item))))
    (t t)))

(defun exponent-length (octets start)
  "The digits of the exponent that starts at START, less its sign and leading zeros."
  (flet ((skip (position bytes)
           (or (position-if-not (lambda (byte) (find byte bytes)) octets :start position)
               (length octets))))
    (let ((first (skip start #.(map 'vector #'char-code "+-0"))))
      (- (skip first #.(map 'vector #'char-code "0123456789")) first))))

(defun huge-exponent-p (octets)
  "True when a number in the JSON text OCTETS has an exponent of four digits or more.
None of our fields can hold one, but jzon computes the power of ten before it finds
that out, which can take minutes and all of the memory. Outside strings, only a number has a
digit after an e."
  (loop with in-string = nil
        with index = 0
        while (< index (length octets))
        do (case (code-char (aref octets index))
             (#\" (setf in-string (not in-string)))
             (#\\ (incf index))
             ((#\e #\E) (when (and (not in-string)
                                 (> (exponent-length octets (1+ index)) 3))
                        (return t))))
           (incf index)))

(defun read-object (octets)
  "The JSON object that OCTETS hold, as an EQUAL hash table, or NIL when they are
anything but one object in valid UTF-8. Any condition raised by the reader counts:
jzon raises an arithmetic error for 1e400."
  (let ((value (handler-case (unless (huge-exponent-p octets) (jzon:parse octets))
                 (serious-condition () nil))))
    (and (hash-table-p value)
         (valid-text-p value)
         value)))

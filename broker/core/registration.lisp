;;;; Registration files: their content to a registration, or why it is bad.

(defpackage #:postal-broker/core/registration
  (:use #:cl)
  (:import-from #:postal-broker/core/json #:read-object)
  (:import-from #:postal-broker/core/fields
                #:field-problem #:uuid-p #:clean-string-p
                #:ascii-digit-p #:ascii-lower-case-p)
  (:export #:parse-registration #:registration
           #:registration-run #:registration-boot
           #:registration-pid-namespace #:registration-start-ticks
           #:registration-project #:registration-worktree
           #:registration-harness #:registration-confinement
           #:registration-send-cap))

(in-package #:postal-broker/core/registration)

(defstruct (registration
            (:constructor make-registration
                (run boot pid-namespace start-ticks
                 project worktree harness confinement send-cap))
            (:predicate nil)
            (:copier nil))
  "What a launcher wrote, checked by PARSE-REGISTRATION."
  (run nil :read-only t)
  (boot nil :read-only t)
  (pid-namespace nil :read-only t)
  (start-ticks nil :read-only t)
  (project nil :read-only t)
  (worktree nil :read-only t)
  (harness nil :read-only t)
  (confinement nil :read-only t)
  (send-cap nil :type (or null (integer 1 1000)) :read-only t))

(defconstant +version+ 1)

(defun version-p (value)
  (eql value +version+))

(defun bigint-p (value)
  "True for what a bigint column can store, from 0."
  (typep value '(integer 0 #.(1- (expt 2 63)))))

(defun project-p (value)
  (and (clean-string-p value)
       (<= (length value) 200)))

(defun worktree-p (value)
  "True for an absolute path."
  (and (clean-string-p value)
       (plusp (length value))
       (char= (char value 0) #\/)))

(defun harness-p (value)
  (and (stringp value)
       (<= 1 (length value) 32)
       (ascii-lower-case-p (char value 0))
       (every (lambda (character)
                (or (ascii-lower-case-p character)
                    (ascii-digit-p character)
                    (char= character #\-)))
              value)))

(defun confinement-p (value)
  (member value '("jailed" "unjailed") :test #'equal))

(defun send-cap-p (value)
  "True for a whole number from 1 to 1000."
  (typep value '(integer 1 1000)))

(defparameter *field-rules*
  '(("version" version-p)
    ("run" uuid-p)
    ("boot" uuid-p)
    ("pid_namespace" bigint-p)
    ("start_ticks" bigint-p)
    ("project" project-p)
    ("worktree" worktree-p)
    ("harness" harness-p)
    ("confinement" confinement-p)
    ("send_cap" send-cap-p :optional))
  "The version, then the fields in the order of a registration's slots.")

(defun newer-version-problem (object)
  "Says so when a newer launcher wrote OBJECT. Its other fields may follow other rules."
  (let ((version (gethash "version" object)))
    (when (and (integerp version) (> version +version+))
      (format nil "newer version: ~D" version))))

(defun parse-registration (octets)
  "The registration in the content of a file, or NIL and the reason that it is bad.
Fields that this version does not know are ignored."
  (let* ((object (read-object octets))
         (problem (if object
                      (or (newer-version-problem object)
                          (field-problem object *field-rules*))
                      "not a JSON object in valid UTF-8")))
    (if problem
        (values nil problem)
        (apply #'make-registration
               (loop for (name) in (rest *field-rules*)
                     collect (gethash name object))))))

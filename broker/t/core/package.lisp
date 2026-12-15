(defpackage #:postal-broker/core/tests
  (:use #:cl #:fiveam)
  (:import-from #:postal-broker/core/json
                #:read-object)
  (:import-from #:postal-broker/core/fields
                #:field-problem #:uuid-p #:uuid #:clean-string-p)
  (:import-from #:postal-broker/core/launch-id
                #:parse-launch-id #:socket-path #:launch-id
                #:launch-id-text #:launch-id-name #:launch-id-pid)
  (:import-from #:postal-broker/core/process
                #:make-process-identity #:make-observation
                #:stat-start-ticks #:conclude)
  (:import-from #:postal-broker/core/registration
                #:parse-registration #:registration
                #:registration-run #:registration-boot
                #:registration-pid-namespace #:registration-start-ticks
                #:registration-project #:registration-worktree
                #:registration-harness #:registration-confinement)
  (:export #:run-suite-or-fail))

(in-package #:postal-broker/core/tests)

(def-suite :core)

(defun run-suite-or-fail (suite)
  "Run every test in SUITE; signal an error when a check fails, so scripts
exit non-zero."
  (unless (run! suite)
    (error "Tests failed in suite ~A." suite)))

(defparameter *run-uuid* "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e")
(defparameter *boot-uuid* "c1d7e0a4-3b52-4f0e-8a86-2f4f0b7d9e11")
(defparameter *other-boot-uuid* "00000000-0000-4000-8000-000000000001")

(defun utf8-octets (string)
  (sb-ext:string-to-octets string :external-format :utf-8))

(defun concatenated-octets (&rest parts)
  "The octets of PARTS: strings, as UTF-8, and lists of octets."
  (apply #'concatenate '(vector (unsigned-byte 8))
         (mapcar (lambda (part) (if (stringp part) (utf8-octets part) part))
                 parts)))

(defun chars (&rest codes)
  "A string of the characters with the given character codes."
  (coerce (mapcar #'code-char codes) 'string))

(defun json-string (string)
  "STRING as JSON text, in quotes."
  (com.inuoe.jzon:stringify string))

(defun stat-line (&key (name "postal") (state "S") (start-ticks 48211734))
  "A realistic /proc/PID/stat line of 52 fields. Every numeric field has a
different value, so reading a neighbouring field fails a test."
  (let ((fields
          (append (list "1707857" (format nil "(~A)" name) state)
                  (loop for field from 4 to 52
                        collect (princ-to-string
                                 (if (= field 22)
                                     start-ticks
                                     (+ 1000 field)))))))
    (format nil "~{~A~^ ~}" fields)))

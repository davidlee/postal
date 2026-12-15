;;;; Compile the broker, the core and their tests from scratch and load them;
;;;; exit non-zero on any compiler warning, style warnings included, in our own
;;;; files. Dependencies are built first and not counted, nor are load-time
;;;; redefinition notices. Adapted from orrery's scripts/lint.lisp.
;;;; Undefined names are reported after the whole compilation, so they are listed
;;;; under "whole build". FiveAM compiles a test body when its fasl loads, so load comes before
;;;; the compilation from scratch.

(defvar *warnings* '())

(defvar *this-script* *load-truename*)

(defparameter *own-systems*
  '("postal-broker/core" "postal-broker/core/tests"
    "postal-broker" "postal-broker/tests"))

(defun dependencies (system)
  (asdf:system-depends-on (asdf:find-system system)))

(defun warning-source ()
  "The file being compiled or loaded, else the build as a whole."
  (or *compile-file-truename*
      (and (not (equal *load-truename* *this-script*)) *load-truename*)
      "whole build"))

(defun record-warning (condition)
  (unless (typep condition 'sb-kernel:redefinition-warning)
    (pushnew (format nil "~A: ~A" (warning-source) condition)
             *warnings*
             :test #'string=)))

(apply #'asdf:load-systems
       (set-difference (mapcan (lambda (system) (copy-list (dependencies system)))
                               *own-systems*)
                       *own-systems*
                       :test #'equal))

(handler-bind ((warning #'record-warning))
  (dolist (system *own-systems*)
    (asdf:load-system system))
  (dolist (system *own-systems*)
    (asdf:compile-system system :force t)))

(format t "~&~{~A~%~}lint: ~D warning~:P~%" (reverse *warnings*) (length *warnings*))
(uiop:quit (if *warnings* 1 0))

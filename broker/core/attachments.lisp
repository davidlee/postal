;;;; The set of attachments: the connections of a launch's adapters. It is a list, newest
;;;; first, and never modified.

(defpackage #:postal-broker/core/attachments
  (:use #:cl)
  (:import-from #:postal-broker/core/protocol
                #:hello #:hello-role #:hello-run #:hello-started)
  (:export #:attachment-connection #:attachment-hello
           #:attach #:detach #:connected-p #:preferred-adapter))

(in-package #:postal-broker/core/attachments)

(defstruct (attachment
            (:constructor make-attachment (connection hello))
            (:predicate nil)
            (:copier nil))
  "CONNECTION is whatever the broker uses to name it, compared with EQL."
  (connection nil :read-only t)
  (hello nil :type hello :read-only t))

(defun attach (attachments connection hello)
  "A hook's connection is no attachment, so its hello changes nothing."
  (if (eq (hello-role hello) :adapter)
      (cons (make-attachment connection hello) attachments)
      attachments))

(defun detach (attachments connection)
  (remove connection attachments :key #'attachment-connection))

(defun connected-p (attachments)
  "True when an adapter of any run is connected."
  (consp attachments))

(defun preferred-adapter (attachments run)
  "The attachment of RUN whose adapter started last, and between equals the one that
connected last, or NIL. An earlier run's harness may be suspended in its shell."
  (flet ((of-run-p (attachment)
           (string= (hello-run (attachment-hello attachment)) run))
         (later (best next)
           (if (> (hello-started (attachment-hello next))
                  (hello-started (attachment-hello best)))
               next
               best)))
    (let ((candidates (remove-if-not #'of-run-p attachments)))
      (and candidates (reduce #'later candidates)))))

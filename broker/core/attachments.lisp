;;;; The set of attachments: the connections of a launch's adapters. It is a list, newest
;;;; first, and never modified.

(defpackage #:postal-broker/core/attachments
  (:use #:cl)
  (:import-from #:postal-broker/core/protocol
                #:hello #:hello-role #:hello-run #:hello-started #:hello-wake)
  (:export #:attachment-connection #:attachment-hello
           #:attach #:detach #:connected-p #:preferred-adapter
           #:carry-hint #:forget-hint #:hint-carrier))

(in-package #:postal-broker/core/attachments)

(defstruct (attachment
            (:constructor make-attachment (connection hello hint))
            (:predicate nil)
            (:copier nil))
  "CONNECTION is whatever the broker uses to name it, compared with EQL.
HINT is the ID of the hint that it carries, or NIL."
  (connection nil :read-only t)
  (hello nil :type hello :read-only t)
  (hint nil :type (or null string) :read-only t))

(defun attach (attachments connection hello)
  "A hook's connection is no attachment, so its hello changes nothing."
  (if (eq (hello-role hello) :adapter)
      (cons (make-attachment connection hello nil) attachments)
      attachments))

(defun detach (attachments connection)
  (remove connection attachments :key #'attachment-connection))

(defun connected-p (attachments)
  "True when an adapter of any run is connected."
  (consp attachments))

(defun preferred-adapter (attachments run)
  "Of the adapters of RUN that can be woken, the attachment of the one that started last, and
between equals of the one that connected last, or NIL. An earlier run's harness may be
suspended in its shell."
  (flet ((candidate-p (attachment)
           (let ((hello (attachment-hello attachment)))
             (and (string= (hello-run hello) run)
                  (hello-wake hello))))
         (later (best next)
           (if (> (hello-started (attachment-hello next))
                  (hello-started (attachment-hello best)))
               next
               best)))
    (let ((candidates (remove-if-not #'candidate-p attachments)))
      (and candidates (reduce #'later candidates)))))

(defun carry-hint (attachments connection hint)
  "The attachment of CONNECTION now carries HINT, in place of any other."
  (loop for attachment in attachments
        collect (if (eql (attachment-connection attachment) connection)
                    (make-attachment connection (attachment-hello attachment) hint)
                    attachment)))

(defun carrying (attachments hint)
  "The attachment that carries HINT, or NIL."
  (find hint attachments :key #'attachment-hint :test #'equal))

(defun forget-hint (attachments hint)
  "Nobody carries HINT any more."
  (let ((carrier (carrying attachments hint)))
    (if carrier
        (carry-hint attachments (attachment-connection carrier) nil)
        attachments)))

(defun hint-carrier (attachments hint)
  "The connection that carries HINT, of whatever run, or NIL. A result of HINT counts only
from this connection."
  (let ((carrier (carrying attachments hint)))
    (and carrier (attachment-connection carrier))))

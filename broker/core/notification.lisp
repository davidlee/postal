;;;; The desktop notification text: safe pieces, titles, bodies and arguments.

(defpackage #:postal-broker/core/notification
  (:use #:cl)
  (:import-from #:postal-broker/core/fields #:short-id)
  (:export #:notification-text #:notification #:notify-arguments #:+preview-limit+))

(in-package #:postal-broker/core/notification)

(defconstant +preview-limit+ 120
  "The most code points of a message that a notification shows.")

(defun notification-control-p (character)
  "True for the controls that notification text turns into a space."
  (let ((code (char-code character)))
    (or (member (sb-unicode:general-category character) '(:cc :zl :zp))
        (<= #x202A code #x202E)
        (<= #x2066 code #x2069))))

(defun notification-text (text &optional limit)
  "TEXT as notification text: cut to LIMIT code points, safe for markup, and escaped."
  (let ((cut (if limit (subseq text 0 (min limit (length text))) text)))
    (with-output-to-string (out)
      (loop for character across cut
            do (cond ((notification-control-p character)
                      (write-char #\Space out))
                     ((char= character #\&)
                      (write-string "&amp;" out))
                     ((char= character #\<)
                      (write-string "&lt;" out))
                     ((char= character #\>)
                      (write-string "&gt;" out))
                     (t
                      (write-char character out)))))))

(defun notification (fact name project)
  "The title and body of the notification for FACT, of the launch NAME in PROJECT. A message from
postal (:LAUNCH NIL) has postal's own words for its title and needs no launch."
  (destructuring-bind (kind &key delivery text notice-of (launch nil launch-p) &allow-other-keys)
      fact
    (let ((shown-name (notification-text (or name "")))
          (shown-project (notification-text (or project ""))))
      (ecase kind
        (:message-sent
         (values (if (and launch-p (null launch))
                     "postal: rally notice" ; a notice from postal has no sender to name
                     (format nil "postal: ~A (~A)" shown-name shown-project))
                 (format nil "d:~A ~A"
                         (short-id delivery)
                         (notification-text text +preview-limit+))))
        (:notice-sent
         (values (format nil "postal: ~A retired (~A)" shown-name shown-project)
                 (format nil "d:~A your message m:~A was not acknowledged"
                         (short-id delivery) (short-id notice-of))))))))

(defun notify-arguments (title body)
  "The argument list of the notification program for TITLE and BODY."
  (list "-u" "critical" "-a" "postal" "--" title body))

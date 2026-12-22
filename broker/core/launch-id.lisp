;;;; The launch ID rule: parse, print, check.

(defpackage #:postal-broker/core/launch-id
  (:use #:cl)
  (:import-from #:postal-broker/core/fields
                #:ascii-digit-p #:ascii-letter-p #:digits-p)
  (:export #:parse-launch-id #:launch-id-from #:socket-path #:launch-directory
           #:*socket-name* #:launch-id #:launch-id-text #:launch-id-name
           #:launch-id-pid #:name-p))

(in-package #:postal-broker/core/launch-id)

(defconstant +socket-path-limit+ 107
  "The bytes that Linux allows in the path of a Unix socket.")

(defstruct (launch-id
            (:constructor %make-launch-id (text name pid))
            (:predicate nil)
            (:copier nil))
  "TEXT is the ID as it was parsed, and is how an ID is printed."
  (text nil :type string :read-only t)
  (name nil :type string :read-only t)
  (pid nil :type (integer 0) :read-only t))

(defun name-p (string)
  (and (plusp (length string))
       (char/= (char string 0) #\.)
       (every (lambda (character)
                (or (ascii-letter-p character)
                    (ascii-digit-p character)
                    (find character "._-")))
              string)))

(defparameter *socket-name* "postal.sock"
  "The socket's name in its launch's directory.")

(defun launch-directory (id runtime-directory)
  "The directory that a jail mounts, with one slash after RUNTIME-DIRECTORY."
  (format nil "~A/launches/~A"
          (string-right-trim "/" runtime-directory)
          (launch-id-text id)))

(defun socket-path (id runtime-directory)
  (format nil "~A/~A" (launch-directory id runtime-directory) *socket-name*))

(defun socket-path-fits-p (id runtime-directory)
  (<= (length (sb-ext:string-to-octets (socket-path id runtime-directory)
                                       :external-format :utf-8))
      +socket-path-limit+))

(defun split-launch-id (text)
  "The name, pid and creation time in TEXT, unchecked, or NIL without an @ and
a later hyphen."
  (let* ((at (position #\@ text))
         (hyphen (and at (position #\- text :start at))))
    (and hyphen
         (list (subseq text 0 at)
               (subseq text (1+ at) hyphen)
               (subseq text (1+ hyphen))))))

(defun launch-id-from (text)
  "The launch ID that TEXT has the shape of, or NIL, without a runtime directory."
  (destructuring-bind (&optional name pid created) (split-launch-id text)
    (and name (name-p name) (digits-p pid) (digits-p created)
         (%make-launch-id text name (parse-integer pid)))))

(defun parse-launch-id (text runtime-directory)
  "The launch ID in TEXT, or NIL and the reason that it is bad. RUNTIME-DIRECTORY
decides whether the path of its socket is too long."
  (let ((id (launch-id-from text)))
    (if id
        (if (socket-path-fits-p id runtime-directory)
            id
            (values nil (format nil "its socket path is over ~D bytes"
                                +socket-path-limit+)))
        (values nil "it is not a safe name, @, pid, - and creation time"))))

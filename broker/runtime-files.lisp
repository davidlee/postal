;;;; The runtime directory: its lock, the registration files, and the deletion of a
;;;; launch's files. Paths are native strings, because a name may hold any character that
;;;; a Lisp pathname would interpret.

(defpackage #:postal-broker/runtime-files
  (:use #:cl)
  (:import-from #:postal-broker/core/launch-id
                #:parse-launch-id #:launch-id-text #:launch-directory #:*socket-name*)
  (:import-from #:postal-broker/core/registration #:parse-registration)
  (:import-from #:postal-broker/condition-text #:condition-text)
  (:export #:runtime-directory #:create-runtime-directories
           #:take-directory-lock #:directory-in-use
           #:registered-launches #:read-registration
           #:bad-file-path #:bad-file-inode #:bad-file-modified #:bad-file-reason
           #:reject-registration #:delete-launch-files))

(in-package #:postal-broker/runtime-files)

;;; System calls

(defmacro with-descriptor ((descriptor path &rest flags) &body body)
  "Evaluate BODY with PATH open, never through a link in its last part."
  `(let ((,descriptor (sb-posix:open ,path (logior sb-posix:o-nofollow ,@flags))))
     (unwind-protect (progn ,@body)
       (sb-posix:close ,descriptor))))

(defmacro unless-errno ((&rest errnos) &body body)
  "The values of BODY, or NIL when a system call in it fails with one of ERRNOS."
  `(handler-case (progn ,@body)
     (sb-posix:syscall-error (condition)
       (unless (member (sb-posix:syscall-errno condition) (list ,@errnos))
         (error condition)))))

;;; The directory

(defun runtime-directory (&optional (getenv #'sb-posix:getenv))
  "POSTAL_RUNTIME_DIR, or else postal in XDG_RUNTIME_DIR, without a last slash. The other
functions take it as DIRECTORY. An empty variable counts as unset, and there is no fallback."
  (flet ((value (name)
           (let ((value (funcall getenv name)))
             (and (string/= (or value "") "") value))))
    (let* ((postal (value "POSTAL_RUNTIME_DIR"))
           (xdg (value "XDG_RUNTIME_DIR"))
           (directory (cond (postal postal)
                            (xdg (format nil "~A/postal" (string-right-trim "/" xdg)))
                            (t (error "Neither POSTAL_RUNTIME_DIR nor XDG_RUNTIME_DIR is set.")))))
      (unless (char= (char directory 0) #\/)
        (error "The runtime directory ~A is not an absolute path." directory))
      (string-right-trim "/" directory))))

(defun registrations-directory (directory)
  (format nil "~A/registrations" directory))

(defun create-runtime-directories (directory)
  "Create what is missing of DIRECTORY and the two directories in it. A launch's own
directory is never created here: a jail that mounted an earlier one would not see it."
  (dolist (path (list directory
                      (registrations-directory directory)
                      (format nil "~A/launches" directory)))
    (unless-errno (sb-posix:eexist)
      (sb-posix:mkdir path #o700)
      (sb-posix:chmod path #o700))))    ; the umask does not apply to it

;;; The lock

(define-condition directory-in-use (error) ()
  (:report "Another broker uses this runtime directory."))

(defun lock-descriptor (descriptor)
  (unless (unless-errno (sb-posix:eagain sb-posix:eacces)
            (sb-posix:fcntl descriptor sb-posix:f-setlk
                            (make-instance 'sb-posix:flock
                                           :type sb-posix:f-wrlck :whence sb-posix:seek-set
                                           :start 0 :len 0)))
    (error 'directory-in-use)))

(defun take-directory-lock (directory)
  "Take broker.lock, and return its descriptor. The lock lasts until that is closed or the
process ends. Closing any other descriptor of the file frees it too, so nothing else in the
broker may open it. Within one process such locks never conflict."
  (let ((descriptor (sb-posix:open (format nil "~A/broker.lock" directory)
                                   (logior sb-posix:o-rdwr sb-posix:o-creat sb-posix:o-nofollow)
                                   #o600))
        (locked nil))
    (unwind-protect (progn (sb-posix:fchmod descriptor #o600) ; the umask does not apply to it
                           (lock-descriptor descriptor)
                           (setf locked t)
                           descriptor)
      (unless locked
        (sb-posix:close descriptor)))))

;;; Registration files

(defstruct (bad-file (:predicate nil) (:copier nil))
  "Why a file in registrations/ is no good. The same PATH, INODE and MODIFIED mean the same
lasting problem. INODE and MODIFIED are NIL when they cannot be found out."
  (path nil :type string :read-only t)
  (inode nil :type (or null integer) :read-only t)
  (modified nil :type (or null integer) :read-only t)
  (reason nil :type string :read-only t))

(defun bad-file (path stat reason)
  (make-bad-file :path path :reason reason
                 :inode (sb-posix:stat-ino stat) :modified (sb-posix:stat-mtime stat)))

(defparameter *registration-type* ".json")

(defun registration-path (directory launch-id)
  (format nil "~A/~A~A" (registrations-directory directory)
          (launch-id-text launch-id) *registration-type*))

(defun launch-id-of-file (name directory)
  "The launch ID in the file name NAME, or NIL and the reason that there is none."
  (let ((end (- (length name) (length *registration-type*))))
    (if (and (plusp end) (string= *registration-type* name :start2 end))
        (parse-launch-id (subseq name 0 end) directory)
        (values nil (format nil "its name does not end in ~A" *registration-type*)))))

(defun directory-entries (path)
  "A list of (name . inode) for what PATH holds. A name that is not valid UTF-8 is NIL."
  (let ((stream (sb-posix:opendir path)))
    (unwind-protect
         (loop for entry = (sb-posix:readdir stream)
               until (sb-alien:null-alien entry)
               collect (cons (ignore-errors (sb-posix:dirent-name entry))
                             (sb-posix:dirent-ino entry)))
      (sb-posix:closedir stream))))

(defun registered-launches (directory)
  "The launch IDs that have a file in registrations/, and a list of bad files for the other
names there. Names that start with a dot are still being written, and are in neither."
  (loop with registrations = (registrations-directory directory)
        for (name . inode) in (directory-entries registrations)
        for path = (format nil "~A/~A" registrations (or name "(not valid UTF-8)"))
        for (launch-id reason) = (and name
                                      (multiple-value-list (launch-id-of-file name directory)))
        if launch-id
          collect launch-id into launch-ids
        else if (null name)
          collect (make-bad-file :path path :inode inode :reason "its name is not valid UTF-8")
            into bad-files
        else unless (char= (char name 0) #\.)
          append (unless-errno (sb-posix:enoent)
                   (list (bad-file path (sb-posix:lstat path) reason)))
            into bad-files
        finally (return (values launch-ids bad-files))))

(defconstant +registration-limit+ (* 16 1024))

(defun read-octets (descriptor limit)
  "At most LIMIT octets from DESCRIPTOR. One read may return fewer than it was asked for."
  (let ((buffer (make-array limit :element-type '(unsigned-byte 8)))
        (end 0))
    (sb-sys:with-pinned-objects (buffer)
      (loop for count = (sb-posix:read descriptor
                                       (sb-sys:sap+ (sb-sys:vector-sap buffer) end)
                                       (- limit end))
            do (incf end count)
            until (or (zerop count) (= end limit))))
    (subseq buffer 0 end)))

(defun parse-open-file (descriptor stat)
  "Like PARSE-REGISTRATION, for an open file. Only a regular one is read."
  (if (sb-posix:s-isreg (sb-posix:stat-mode stat))
      (let ((octets (read-octets descriptor (1+ +registration-limit+))))
        (if (> (length octets) +registration-limit+)
            (values nil (format nil "it is over ~D octets" +registration-limit+))
            (parse-registration octets)))
      (values nil "it is not a regular file")))

(defun unreadable-file (path condition)
  "The bad file for a PATH that cannot be opened or read, or NIL when nothing is there."
  (unless (eql (sb-posix:syscall-errno condition) sb-posix:enoent)
    (let ((reason (condition-text condition)))
      (handler-case (bad-file path (sb-posix:lstat path) reason)
        (sb-posix:syscall-error (lstat-condition)
          (unless (eql (sb-posix:syscall-errno lstat-condition) sb-posix:enoent)
            (make-bad-file :path path :reason reason)))))))

(defun read-registration (directory launch-id)
  "The launch's registration, or NIL and a bad file, or NIL alone when it has no file.
The open does not wait for the other end of a named pipe, and the kind is that of the open
file, so nothing can change between a check and the reading."
  (let ((path (registration-path directory launch-id)))
    (handler-case
        (with-descriptor (descriptor path sb-posix:o-rdonly sb-posix:o-nonblock)
          (let ((stat (sb-posix:fstat descriptor)))
            (multiple-value-bind (registration reason) (parse-open-file descriptor stat)
              (or registration
                  (values nil (bad-file path stat reason))))))
      (sb-posix:syscall-error (condition)
        (values nil (unreadable-file path condition))))))

(defun reject-registration (directory launch-id reason)
  "The bad file for the launch's registration, which could be read but is bad for REASON, or NIL
when it has gone since."
  (let ((path (registration-path directory launch-id)))
    (unless-errno (sb-posix:enoent)
      (bad-file path (sb-posix:lstat path) reason))))

;;; Deletion. It cannot be undone. It names three things, lists nothing and follows no link.

(defun unlink-in (descriptor name)
  "Unlink NAME in the open directory DESCRIPTOR."
  (when (minusp (sb-alien:alien-funcall
                 (sb-alien:extern-alien "unlinkat" (function sb-alien:int sb-alien:int
                                                             sb-alien:c-string sb-alien:int))
                 descriptor name 0))
    (sb-posix:syscall-error 'unlinkat)))

(defun delete-launch-files (directory launch-id)
  "Delete the launch's socket, then its directory if that is empty, and last its registration
file. Return NIL when all three are gone, or the reason that something remains. Any failure
ends it there, so the registration stays as long as the directory does. What is gone
already is no failure, so it can be repeated."
  (let ((launch-directory (launch-directory launch-id directory)))
    (handler-case
        (progn
          (unless-errno (sb-posix:enoent)
            (with-descriptor (descriptor launch-directory sb-posix:o-directory)
              (unlink-in descriptor *socket-name*)))
          (unless-errno (sb-posix:enoent)
            (sb-posix:rmdir launch-directory))
          (unless-errno (sb-posix:enoent)
            (sb-posix:unlink (registration-path directory launch-id)))
          nil)
      (sb-posix:syscall-error (condition)
        (condition-text condition)))))

(in-package #:postal-broker/tests)
(in-suite :broker)

;;; Files. Paths are native strings, as in the module. The runtime directory's name holds
;;; characters that mean something in a Lisp pathname.

(defmacro with-runtime-directory ((directory) &body body)
  "Evaluate BODY with DIRECTORY bound to a new runtime directory below /tmp."
  (let ((parent (gensym "PARENT")))
    `(with-temporary-directory (,parent)
       (let ((,directory (format nil "~A/r[*" ,parent)))
         (create-runtime-directories ,directory)
         ,@body))))

(defun path (&rest parts)
  (format nil "~{~A~^/~}" parts))

(defun exists-p (path)
  "True for a link too, wherever it leads."
  (handler-case (sb-posix:lstat path)
    (sb-posix:syscall-error () nil)))

(defun mode (path)
  (logand #o7777 (sb-posix:stat-mode (sb-posix:lstat path))))

(defun write-file (path &optional (content ""))
  (with-open-file (stream (sb-ext:parse-native-namestring path)
                          :direction :output :if-exists :supersede)
    (write-string content stream)))

(defparameter *registration*
  "{\"version\": 1,
    \"run\": \"5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e\",
    \"boot\": \"c1d7e0a4-3b52-4f0e-8a86-2f4f0b7d9e11\",
    \"pid_namespace\": 4026531836,
    \"start_ticks\": 48211734,
    \"project\": \"postal\",
    \"worktree\": \"/home/david/dev/postal\",
    \"harness\": \"claude\",
    \"confinement\": \"jailed\"}")

(defun registration-path (directory id)
  (path directory "registrations" (format nil "~A.json" (launch-id-text id))))

(defun make-launch (directory text)
  "Make a launch's three files, and return its ID."
  (let ((id (parse-launch-id text directory)))
    (write-file (registration-path directory id) *registration*)
    (sb-posix:mkdir (launch-directory id directory) #o700)
    (write-file (socket-path id directory))
    id))

(defun remaining-files (directory id)
  "Which of the launch's three files exist."
  (loop for (name path) in `((:socket ,(socket-path id directory))
                             (:directory ,(launch-directory id directory))
                             (:registration ,(registration-path directory id)))
        when (exists-p path)
          collect name))

;;; The directory

(test there-is-no-fallback-directory
  (flet ((directory-for (&rest variables)
           (runtime-directory (lambda (name)
                                (second (assoc name variables :test #'string=))))))
    (let ((postal '("POSTAL_RUNTIME_DIR" "/tmp/a/"))
          (xdg '("XDG_RUNTIME_DIR" "/tmp/b")))
      (is (equal "/tmp/a" (directory-for postal xdg)))
      (is (equal "/tmp/a" (directory-for postal)))
      (is (equal "/tmp/b/postal" (directory-for xdg)))
      (is (equal "/postal" (directory-for '("POSTAL_RUNTIME_DIR" "/postal"))))
      (is (equal "/tmp/b/postal" (directory-for '("POSTAL_RUNTIME_DIR" "") xdg)))
      (signals error (directory-for))
      (signals error (directory-for '("XDG_RUNTIME_DIR" "")))
      (signals error (directory-for '("XDG_RUNTIME_DIR" "b")))
      (signals error (directory-for '("POSTAL_RUNTIME_DIR" "a") xdg)))))

(defmacro with-umask ((mask) &body body)
  (let ((old (gensym "OLD")))
    `(let ((,old (sb-posix:umask ,mask)))
       (unwind-protect (progn ,@body)
         (sb-posix:umask ,old)))))

(defun take-and-free-lock (directory)
  (sb-posix:close (take-directory-lock directory)))

(test modes-ignore-the-umask
  (dolist (mask '(0 #o777))
    (with-temporary-directory (parent)
      (let ((directory (path parent "postal")))
        (with-umask (mask)
          (create-runtime-directories directory)
          (take-and-free-lock directory))
        (is (= #o700 (mode directory)))
        (is (= #o700 (mode (path directory "registrations"))))
        (is (= #o700 (mode (path directory "launches"))))
        (is (= #o600 (mode (path directory "broker.lock"))))))))

(test existing-directories-are-left-alone
  (with-runtime-directory (directory)
    (let ((id (make-launch directory "a@1-2")))
      (sb-posix:chmod directory #o750)
      (create-runtime-directories directory)
      (is (= #o750 (mode directory)))
      (is (equal '(:socket :directory :registration) (remaining-files directory id))))))

(test a-missing-parent-is-an-error
  (with-temporary-directory (parent)
    (signals error (create-runtime-directories (path parent "missing" "postal")))
    (is (not (exists-p (path parent "missing"))))))

(test one-broker-for-each-directory
  (with-runtime-directory (directory)
    (with-lisp-process (other (format nil "(postal-broker/runtime-files:take-directory-lock ~S)"
                                      directory))
      (is (integerp (parse-integer (hear other))))
      (signals directory-in-use (take-directory-lock directory))
      (end-process other)
      (finishes (take-and-free-lock directory)))))

(test a-linked-lock-file-is-refused
  (with-runtime-directory (directory)
    (sb-posix:symlink (path directory "target") (path directory "broker.lock"))
    (signals error (take-directory-lock directory))
    (is (not (exists-p (path directory "target"))))))

;;; Registrations

(defun check-bad-file (directory id &optional reason)
  "Check that the launch's registration is bad, and that the report names that very file."
  (let* ((path (registration-path directory id))
         (stat (sb-posix:lstat path)))
    (multiple-value-bind (registration bad-file) (read-registration directory id)
      (is (null registration))
      (is (equal path (bad-file-path bad-file)))
      (is (eql (sb-posix:stat-ino stat) (bad-file-inode bad-file)))
      (is (eql (sb-posix:stat-mtime stat) (bad-file-modified bad-file)))
      (is (stringp (bad-file-reason bad-file)))
      (when reason
        (is (equal reason (bad-file-reason bad-file)))))))

(test a-registration-is-read
  (with-runtime-directory (directory)
    (let ((id (make-launch directory "a@1-2")))
      (is (equal "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e"
                 (registration-run (read-registration directory id))))
      (is (equal '(nil nil)
                 (multiple-value-list
                  (read-registration directory (parse-launch-id "b@1-2" directory))))))))

(test a-bad-registration-gives-its-reason
  (with-runtime-directory (directory)
    (let ((id (make-launch directory "a@1-2")))
      (write-file (registration-path directory id) "{}")
      (check-bad-file directory id
                      (nth-value 1 (parse-registration (sb-ext:string-to-octets "{}")))))))

(test a-large-file-is-refused
  (with-runtime-directory (directory)
    (let* ((id (make-launch directory "a@1-2"))
           (longest (format nil "~VA" (* 16 1024) *registration*)))
      (write-file (registration-path directory id) longest)
      (is (registration-run (read-registration directory id)))
      (write-file (registration-path directory id) (format nil "~A " longest))
      (check-bad-file directory id))))

(test a-named-pipe-is-skipped
  (with-runtime-directory (directory)
    (let ((id (parse-launch-id "a@1-2" directory)))
      (sb-posix:mkfifo (registration-path directory id) #o600)
      (handler-case (sb-ext:with-timeout 5
                      (check-bad-file directory id "it is not a regular file"))
        (sb-ext:timeout () (fail "Reading the pipe blocked."))))))

(test a-directory-is-no-registration
  (with-runtime-directory (directory)
    (let ((id (parse-launch-id "a@1-2" directory)))
      (sb-posix:mkdir (registration-path directory id) #o700)
      (check-bad-file directory id "it is not a regular file"))))

(test a-link-is-not-followed
  (with-runtime-directory (directory)
    (let ((good (make-launch directory "good@1-2"))
          (link (parse-launch-id "link@1-2" directory))
          (dangling (parse-launch-id "dangling@1-2" directory)))
      (sb-posix:symlink (registration-path directory good) (registration-path directory link))
      (sb-posix:symlink "/nowhere" (registration-path directory dangling))
      (check-bad-file directory link)
      (check-bad-file directory dangling))))

(test registered-launches-are-listed
  (with-runtime-directory (directory)
    (let ((registrations (path directory "registrations")))
      (dolist (name '("a@1-2.json" "b@1-2.json" ".c@1-2.json" "d@1-2.txt" "e f@1-2.json"))
        (write-file (path registrations name)))
      ;; Lisp cannot write a name that is not valid UTF-8.
      (uiop:run-program (list "sh" "-c" "cd \"$1\" && : > \"$(printf 'g\\377@1-2.json')\""
                              "sh" registrations))
      (multiple-value-bind (ids bad-files) (registered-launches directory)
        (is (equal '("a@1-2" "b@1-2") (sort (mapcar #'launch-id-text ids) #'string<)))
        (is (= 3 (length bad-files)))
        (is (every #'integerp (mapcar #'bad-file-inode bad-files)))
        (is (every #'stringp (mapcar #'bad-file-reason bad-files)))
        (flet ((bad-file (name)
                 (find (path registrations name) bad-files
                       :key #'bad-file-path :test #'string=)))
          (is (integerp (bad-file-modified (bad-file "d@1-2.txt"))))
          (is (equal (nth-value 1 (parse-launch-id "e f@1-2" directory))
                     (bad-file-reason (bad-file "e f@1-2.json")))))))))

;;; Deletion

(test only-known-files-are-deleted
  (with-runtime-directory (directory)
    (take-and-free-lock directory)
    (let ((id (make-launch directory "a@1-2"))
          (neighbour (make-launch directory "a@1-22")))
      (is (null (delete-launch-files directory id)))
      (is (null (remaining-files directory id)))
      (is (equal '(:socket :directory :registration) (remaining-files directory neighbour)))
      (is (exists-p (path directory "broker.lock"))))))

(test a-links-target-is-not-deleted
  (with-runtime-directory (directory)
    (let ((id (make-launch directory "a@1-2"))
          (target (path directory "target")))
      (write-file target)
      (dolist (path (list (socket-path id directory) (registration-path directory id)))
        (sb-posix:unlink path)
        (sb-posix:symlink target path))
      (is (null (delete-launch-files directory id)))
      (is (null (remaining-files directory id)))
      (is (exists-p target)))))

(test a-linked-launch-directory-is-not-followed
  (with-runtime-directory (directory)
    (let ((target (make-launch directory "target@1-2"))
          (id (parse-launch-id "a@1-2" directory)))
      (write-file (registration-path directory id))
      (sb-posix:symlink (launch-directory target directory) (launch-directory id directory))
      (is (stringp (delete-launch-files directory id)))
      (is (equal '(:socket :directory :registration) (remaining-files directory target)))
      (is (equal '(:socket :directory :registration) (remaining-files directory id))))))

(test an-occupied-directory-keeps-its-registration
  (with-runtime-directory (directory)
    (let* ((id (make-launch directory "a@1-2"))
           (extra (path (launch-directory id directory) "extra")))
      (write-file extra)
      (is (stringp (delete-launch-files directory id)))
      (is (equal '(:directory :registration) (remaining-files directory id)))
      (is (exists-p extra))
      (sb-posix:unlink extra)
      (is (null (delete-launch-files directory id)))
      (is (null (remaining-files directory id))))))

(test an-interrupted-deletion-is-finished
  (with-runtime-directory (directory)
    (let ((id (make-launch directory "a@1-2")))
      (sb-posix:unlink (socket-path id directory))
      (sb-posix:rmdir (launch-directory id directory))
      (is (null (delete-launch-files directory id)))
      (is (null (remaining-files directory id)))
      (is (null (delete-launch-files directory id)) "nothing is left to delete"))))

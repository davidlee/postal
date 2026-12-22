(in-package #:postal-broker/tests)

;;;; A recorder program for the notifier tests. It records its arguments and can hang.

(defparameter *recorder-separator* "---8<---"
  "The line that ends one recorded call of a recorder script.")

(defun recorder-path (directory name suffix)
  (path directory (format nil "~A~A" name suffix)))

(defun recorder-output (directory &optional (name "rec"))
  (recorder-path directory name ".out"))

(defun recorder-pid-file (directory &optional (name "rec"))
  (recorder-path directory name ".pid"))

(defun make-recorder (directory &key (name "rec") (exit-code 0) hang hang-first-only)
  "Write an executable recorder script, and return its path. It appends each argument as a line,
then a separator line, to its output. With HANG it records its PID and becomes sleep 30; with
HANG-FIRST-ONLY only its first call does. With EXIT-CODE it exits with that status."
  (let ((script (recorder-path directory name ""))
        (output (recorder-output directory name))
        (pid-file (recorder-pid-file directory name))
        (marker (recorder-path directory name ".mark")))
    (write-file
     script
     (with-output-to-string (stream)
       (format stream "#!/bin/sh~%")
       (format stream "printf '%s\\n' \"$@\" >> '~A'~%" output)
       (format stream "printf '%s\\n' '~A' >> '~A'~%" *recorder-separator* output)
       (cond (hang-first-only
              (format stream "if [ ! -e '~A' ]; then~%" marker)
              (format stream "  touch '~A'~%" marker)
              (format stream "  echo $$ > '~A'~%" pid-file)
              (format stream "  trap '' TERM~%")
              (format stream "  exec sleep 30~%")
              (format stream "fi~%"))
             (hang
              (format stream "echo $$ > '~A'~%" pid-file)
              (format stream "trap '' TERM~%")
              (format stream "exec sleep 30~%")))
       (when (plusp exit-code)
         (format stream "exit ~D~%" exit-code))))
    (sb-posix:chmod script #o755)
    script))

(defun recorder-calls (output)
  "The completed calls recorded in OUTPUT, each the list of its arguments."
  (when (exists-p output)
    (let ((calls '()) (current '()))
      (dolist (line (uiop:read-file-lines output))
        (if (string= line *recorder-separator*)
            (progn (push (nreverse current) calls)
                   (setf current '()))
            (push line current)))
      (nreverse calls))))

(defun await-recorder (output &optional (count 1))
  "Wait until OUTPUT has at least COUNT completed calls, and return all of them."
  (wait-until (lambda ()
                (let ((calls (recorder-calls output)))
                  (and (>= (length calls) count) calls)))))

(defun await-recorder-pid (pid-file)
  (wait-until (lambda ()
                (when (exists-p pid-file)
                  (let ((text (string-trim '(#\Space #\Newline #\Return)
                                           (uiop:read-file-string pid-file))))
                    (when (plusp (length text))
                      (parse-integer text :junk-allowed t)))))))

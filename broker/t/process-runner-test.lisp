(in-package #:postal-broker/tests)
(in-suite :rally)

;;;; The process runner (SL-008 PHASE-06, RV-042 F-22). Each run is a /bin/sh script, because the
;;;; runner itself starts no shell. Limits are small: a fault test ends at its deadline, so a deadline
;;;; is the time the test takes. A script that leaves a descendant writes its pid, so that a test can
;;;; see that the whole group is gone.

(defun run-script (script &rest options &key (limit 5) &allow-other-keys)
  "Run SCRIPT with /bin/sh. The values are those of RUN-PROGRAM-WITH-DEADLINE, and the seconds that it took."
  (let ((start (get-internal-real-time)))
    (multiple-value-bind (outcome stdout stderr)
        (apply #'run-program-with-deadline "/bin/sh" (list "-c" script)
               :limit limit (loop for (key value) on options by #'cddr
                                  unless (eq key :limit) collect key and collect value))
      (values outcome stdout stderr
              (/ (- (get-internal-real-time) start) internal-time-units-per-second)))))

(defun octets-text (octets)
  (sb-ext:octets-to-string octets :external-format :utf-8))

(defun process-gone-p (pid)
  "Whether the process PID no longer runs: it has no entry, or only a zombie's."
  (let ((stat (ignore-errors (uiop:read-file-string (format nil "/proc/~D/stat" pid)))))
    (or (null stat)
        (char= #\Z (char stat (+ 2 (position #\) stat :from-end t)))))))

(defun descendant-pid (scratch)
  "The pid that a script wrote to SCRATCH's file \"pid\"."
  (parse-integer (string-trim '(#\Newline) (uiop:read-file-string (format nil "~A/pid" scratch)))))

(defparameter *leave-a-sleeper* "sleep 60 & echo $! > pid"
  "A script's start: a descendant of the leader, that holds its pipes open.")

(test run-program-with-deadline-reports-the-exit-code-the-output-and-the-argument-list
  (with-temporary-directory (scratch)
    (multiple-value-bind (outcome stdout stderr)
        (run-program-with-deadline "/bin/sh"
                                   '("-c" "pwd; printf '[%s]' \"$@\"; echo oops >&2; exit 3" "sh"
                                     "a b" "" "$HOME *")
                                   :directory scratch :limit 5 :capture t)
      (is (eql 3 outcome))
      (is (string= (format nil "~A~%[a b][][$HOME *]"
                           scratch)
                   (octets-text stdout)))
      (is (string= (format nil "oops~%") stderr)))))

(test run-program-with-deadline-keeps-an-exit-15-and-a-sigterm-apart
  (is (eql 15 (run-script "exit 15")))
  (is (equal '(:signal 15) (run-script "kill -TERM $$")))
  (is (eql 0 (run-script "exit 0"))))

(test run-program-with-deadline-cannot-start-a-program-that-is-not-there
  (is (eq :start-failed
          (run-program-with-deadline "/tmp/postal-no-such-program" '() :limit 5 :capture t)))
  (with-temporary-directory (scratch)
    (is (eq :start-failed
            (run-program-with-deadline "/bin/sh" '("-c" "exit 0")
                                       :directory (format nil "~A/missing" scratch)
                                       :limit 5 :capture t)))))

(test run-program-with-deadline-ends-a-sleeper-at-the-deadline-and-kills-its-group
  (with-temporary-directory (scratch)
    (multiple-value-bind (outcome stdout stderr seconds)
        (run-script (format nil "~A; sleep 60" *leave-a-sleeper*)
                    :limit 0.3 :capture t :directory scratch)
      (declare (ignore stdout stderr))
      (is (eq :timeout outcome))
      (is (< seconds 2) "the run took ~A s" seconds)
      (is (wait-until (lambda () (process-gone-p (descendant-pid scratch))) 2)))))

(test run-program-with-deadline-is-not-held-by-a-descendant-that-keeps-a-pipe-open
  (with-temporary-directory (scratch)
    (multiple-value-bind (outcome stdout stderr seconds)
        (run-script (format nil "~A; echo done" *leave-a-sleeper*)
                    :limit 5 :capture t :directory scratch)
      (declare (ignore stderr))
      (is (eql 0 outcome) "the leader's exit ends the run, not an end of file")
      (is (string= (format nil "done~%") (octets-text stdout)))
      (is (< seconds 2) "the run took ~A s" seconds)
      (is (wait-until (lambda () (process-gone-p (descendant-pid scratch))) 2)
          "the group is killed although the leader has exited"))))

(test run-program-with-deadline-cuts-off-more-than-64-KiB-of-stdout-at-once
  (with-temporary-directory (scratch)
    (multiple-value-bind (outcome stdout stderr seconds)
        (run-script (format nil "~A; yes" *leave-a-sleeper*)
                    :limit 5 :capture t :directory scratch)
      (declare (ignore stderr))
      (is (eq :too-long outcome))
      (is (<= (length stdout) (* 64 1024)))
      (is (< seconds 2) "the run took ~A s" seconds)
      (is (wait-until (lambda () (process-gone-p (descendant-pid scratch))) 2)))))

(test run-program-with-deadline-takes-exactly-64-KiB-of-stdout
  (multiple-value-bind (outcome stdout)
      (run-script "head -c 65536 /dev/zero" :capture t)
    (is (eql 0 outcome))
    (is (= 65536 (length stdout)))))

(test run-program-with-deadline-drains-a-stderr-flood-while-stdout-is-idle-and-keeps-its-head
  (multiple-value-bind (outcome stdout stderr seconds)
      (run-script "yes err | head -c 300000 >&2; echo done" :limit 5 :capture t)
    (is (eql 0 outcome))
    (is (string= (format nil "done~%") (octets-text stdout)))
    (is (= 200 (length stderr)))
    (is (string= (subseq (format nil "~{~A~%~}" (make-list 100 :initial-element "err")) 0 200)
                 stderr))
    (is (< seconds 4) "the run took ~A s" seconds)))

(test run-program-with-deadline-without-capture-drains-and-discards
  (multiple-value-bind (outcome stdout stderr)
      (run-script "head -c 200000 /dev/zero; head -c 200000 /dev/zero >&2" :limit 5)
    (is (eql 0 outcome) "over 64 KiB of stdout is not :too-long without capture")
    (is (zerop (length stdout)))
    (is (string= "" stderr))))

(test run-program-with-deadline-ends-at-a-stop-and-kills-its-group
  (with-temporary-directory (scratch)
    (let ((polls 0))
      (multiple-value-bind (outcome stdout stderr seconds)
          (run-script (format nil "~A; sleep 60" *leave-a-sleeper*)
                      :limit 30 :capture t :directory scratch
                      :stop-p (lambda () (> (incf polls) 3)))
        (declare (ignore stdout stderr))
        (is (eq :stopped outcome))
        (is (< seconds 2) "the run took ~A s" seconds)
        (is (wait-until (lambda () (process-gone-p (descendant-pid scratch))) 2))))))

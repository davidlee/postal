(in-package #:postal-broker/core/tests)
(in-suite :core)

(defun conclusion (&key (boot *boot-uuid*) (pid-namespace 4026531836)
                     (signal-result :delivered) (stat (stat-line)))
  "The conclusion and its evidence, as a list, for one launch's process and what
the broker found. The defaults describe a process that is running."
  (multiple-value-list
   (conclude (make-process-identity :pid 1707857 :boot *boot-uuid*
                                    :pid-namespace 4026531836
                                    :start-ticks 48211734)
             (make-observation :boot boot :pid-namespace pid-namespace
                               :signal-result signal-result :stat stat))))

;;; The rows of the retirement table (design section 2), in order.

(test another-pid-namespace-is-unknown
  (is (equal '(:unknown) (conclusion :pid-namespace 4026531837)))
  (is (equal '(:unknown)
             (conclusion :pid-namespace 4026531837 :boot *other-boot-uuid*
                         :signal-result :no-process
                         :stat (stat-line :start-ticks 99999999)))))

(test another-boot-is-gone
  (is (equal '(:gone :rebooted) (conclusion :boot *other-boot-uuid*)))
  (is (equal '(:gone :rebooted)
             (conclusion :boot *other-boot-uuid* :signal-result :no-process
                         :stat nil))))

(test a-missing-process-is-gone
  (is (equal '(:gone :process-ended) (conclusion :signal-result :no-process)))
  (is (equal '(:gone :process-ended)
             (conclusion :signal-result :no-process :stat nil))))

(test an-unreadable-stat-is-unknown
  (is (equal '(:unknown) (conclusion :stat nil)))
  (dolist (stat (list "" "1707857 (postal) S" "1707857 postal S 1004"
                      "1707857 (postal) S 1004 1005"
                      ;; Cut off in the start time: 4821 is another number.
                      (subseq (stat-line) 0 (+ 5 (search " 48211734" (stat-line))))
                      (subseq (stat-line) 0 (search " 48211734" (stat-line)))
                      ;; Spacing that would shift the count to another field.
                      "1707857 (postal)S 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24"
                      (stat-line :state "") (stat-line :state "S ")
                      (stat-line :start-ticks "x") (stat-line :start-ticks "-5")
                      (stat-line :start-ticks "")
                      (stat-line :start-ticks (chars 1633))))
    (is (null (stat-start-ticks stat)))
    (is (equal '(:unknown) (conclusion :stat stat)))))

(test another-start-time-is-gone
  (is (equal '(:gone :process-ended)
             (conclusion :stat (stat-line :start-ticks 48211735)))))

(test anything-else-is-present
  (is (equal '(:present) (conclusion))))

;;; What the table does not use.

(test an-ended-process-not-cleared-away-is-present
  (is (equal '(:present) (conclusion :stat (stat-line :state "Z")))))

(test a-signal-that-failed-otherwise-is-not-gone
  (is (equal '(:present) (conclusion :signal-result :failed)))
  (is (equal '(:unknown) (conclusion :signal-result :failed :stat nil))))

;;; The stat line.

(test the-start-time-is-field-22
  (is (eql 48211734 (stat-start-ticks (stat-line))))
  (is (eql 7 (stat-start-ticks (stat-line :start-ticks 7))))
  (is (eql 7 (stat-start-ticks
              (concatenate 'string (stat-line :start-ticks 7) (chars 10))))))

(test a-process-name-may-hold-parentheses
  (let ((stat (stat-line :name "a) S 1 (b c) d")))
    (is (eql 48211734 (stat-start-ticks stat)))
    (is (equal '(:present) (conclusion :stat stat)))))

;;; Whose pids /proc shows.

(defun status-line (label &rest values)
  "A line of /proc/PID/status, without its end."
  (format nil "~A:~{~C~A~}" label (loop for value in values append (list (code-char 9) value))))

(defun status (&rest lines)
  (format nil "~{~A~%~}" `(,(status-line "Name" "sbcl") ,@lines ,(status-line "VmPeak" "1234 kB"))))

(test one-pid-means-the-readers-own-namespace
  (flet ((own-p (&rest lines)
           (own-pid-namespace-p (apply #'status lines))))
    (is (own-p (status-line "NStgid" 8 9) (status-line "NSpid" 4711) (status-line "NSpgid" 8 9)))
    (is (not (own-p (status-line "NStgid" 8) (status-line "NSpid" 4711 2) (status-line "NSpgid" 8))))
    (is (not (own-p (status-line "NSpid" 4711 2 1))))
    (is (not (own-p (status-line "Pid" 4711) (status-line "NStgid" 4711)))
        "no such line")
    (dolist (broken (list (status-line "NSpid") (status-line "NSpid" "") (status-line "NSpid" "x")
                          (status-line "NSpid" -1) (status-line "NSpid" "47 2")
                          (status-line "NSpid" 4711 "") (status-line "xNSpid" 4711)
                          "NSpid: 4711" "NSpid 4711"))
      (is (not (own-p broken)) "~S" broken))
    (is (not (own-pid-namespace-p "")))
    (is (not (own-pid-namespace-p (format nil "~A~%~A" (status-line "Name" "sbcl")
                                          (status-line "NSpid" 4711))))
        "cut off: another pid may have followed")))

;;; A caller's mistake signals an error. It never ends as "gone".

(defun needs-every-argument-p (constructor arguments)
  "True when leaving out any one of ARGUMENTS is an error."
  (loop for (key) on arguments by #'cddr
        always (refuses-p constructor
                          (loop for (other value) on arguments by #'cddr
                                unless (eq other key) append (list other value)))))

(test a-malformed-observation-signals
  (let ((good (list :boot *boot-uuid* :pid-namespace 1
                    :signal-result :delivered :stat nil)))
    (is (not (refuses-p #'make-observation good)))
    (is (needs-every-argument-p #'make-observation good))
    (loop for (key value) in `((:boot nil) (:boot "")
                               (:boot ,(format nil "~A~%" *boot-uuid*))
                               (:boot ,(string-upcase *boot-uuid*))
                               (:pid-namespace nil) (:pid-namespace -1)
                               (:signal-result nil) (:signal-result :other)
                               (:stat 1))
          do (is (refuses-p #'make-observation good key value)
                 "~S ~S was accepted" key value))))

(test a-malformed-process-identity-signals
  (let ((good (list :pid 1 :boot *boot-uuid* :pid-namespace 1 :start-ticks 1)))
    (is (not (refuses-p #'make-process-identity good)))
    (is (needs-every-argument-p #'make-process-identity good))
    (loop for (key value) in '((:pid nil) (:pid -1) (:boot "") (:pid-namespace -1)
                               (:start-ticks -1) (:start-ticks nil))
          do (is (refuses-p #'make-process-identity good key value)
                 "~S ~S was accepted" key value))))

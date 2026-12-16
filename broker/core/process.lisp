;;;; What /proc says, and whether the process that a launch names has gone.

(defpackage #:postal-broker/core/process
  (:use #:cl)
  (:import-from #:postal-broker/core/fields #:uuid #:digits-p)
  (:export #:make-process-identity #:process-identity-pid #:make-observation
           #:stat-start-ticks #:own-pid-namespace-p #:conclude))

(in-package #:postal-broker/core/process)

;;; Every slot is required and typed, so that a caller's mistake signals an error
;;; and can never look like a process that has gone.

(defstruct (process-identity (:predicate nil) (:copier nil))
  "The process that a launch names, for good."
  (pid (error "PID is required.") :type (integer 0) :read-only t)
  (boot (error "BOOT is required.") :type uuid :read-only t)
  (pid-namespace (error "PID-NAMESPACE is required.") :type (integer 0) :read-only t)
  (start-ticks (error "START-TICKS is required.") :type (integer 0) :read-only t))

(defstruct (observation (:predicate nil) (:copier nil))
  "What the broker found. BOOT and PID-NAMESPACE are its own. SIGNAL-RESULT tells how
signal 0 to the pid went: :NO-PROCESS means ESRCH and nothing else. STAT is the
content of /proc/PID/stat, or NIL when it could not be read."
  (boot (error "BOOT is required.") :type uuid :read-only t)
  (pid-namespace (error "PID-NAMESPACE is required.") :type (integer 0) :read-only t)
  (signal-result (error "SIGNAL-RESULT is required.")
   :type (member :delivered :no-process :failed) :read-only t)
  (stat (error "STAT is required.") :type (or null string) :read-only t))

(defun stat-start-ticks (stat)
  "Field 22 of STAT, or NIL when STAT does not have the expected form. Fields are
counted from the last closing parenthesis, because a process chooses its own name.
One space separates them. A text that ends in field 22 may have been cut off there,
so another field must follow."
  (loop with start = (position #\) stat :from-end t)
        for field from 2 to 22
        for end = (and start (position #\Space stat :start start))
        while (and end (if (= field 2)
                           (= end (1+ start)) ; the parenthesis alone
                           (> end start)))
        when (= field 22)
          do (let ((text (subseq stat start end)))
               (return (and (digits-p text) (parse-integer text))))
        do (setf start (1+ end))))

(defun own-pid-namespace-p (status)
  "Whether the /proc that STATUS comes from belongs to the reader's own PID namespace. STATUS is the
content of /proc/self/status. Its line NSpid has the reader's pid in each namespace from that of
/proc inward to its own, so one number means that the two are the same. Without such a line the
answer is no."
  (let* ((label (format nil "~%NSpid:~C" #\Tab))
         (label-start (search label status))
         (start (and label-start (+ label-start (length label))))
         (end (and start (position #\Newline status :start start))))
    (and end (digits-p (subseq status start end)))))

(defun conclude (identity observation)
  "Whether the process has gone: :PRESENT, :GONE or :UNKNOWN. With :GONE, also the
evidence, :REBOOTED or :PROCESS-ENDED. The clauses are the rows of the table in
SL-003's design, section 2, and their order matters: the first one protects every
launch from a broker that sees another set of processes."
  (let* ((stat (observation-stat observation))
         (start-ticks (and stat (stat-start-ticks stat))))
    (cond ((/= (observation-pid-namespace observation)
               (process-identity-pid-namespace identity))
           :unknown)
          ((string/= (observation-boot observation)
                     (process-identity-boot identity))
           (values :gone :rebooted))
          ((eq (observation-signal-result observation) :no-process)
           (values :gone :process-ended))
          ((null start-ticks)
           :unknown)
          ((/= start-ticks (process-identity-start-ticks identity))
           (values :gone :process-ended))
          (t
           :present))))

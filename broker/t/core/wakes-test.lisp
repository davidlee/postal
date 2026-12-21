(in-package #:postal-broker/core/tests)
(in-suite :core)

;;; Fixtures and comparisons. Expected bodies are written out, never computed.

(defun hint-uuid (number)
  "A new hint's ID goes into a wake-request, which takes only UUIDs."
  (format nil "00000000-0000-4000-8000-~12,'0D" number))

(defparameter *new-hint* (hint-uuid 0))

(defun wake-fixture (delivery &key (status :waiting) (attempts 0) seen-p)
  (make-wake :delivery delivery :status status :attempts attempts :seen-p seen-p))

(defun hint-fixture (id &key outcome (age 0) seen-p)
  (make-hint :id id :outcome outcome :age age :seen-p seen-p))

(defun wake-reads-fixture (open &key hint new-hint)
  (make-wake-reads :open open :hint hint :new-hint new-hint))

(defun next-step-result (reads attachments &key (run *run-uuid*) conversation)
  (multiple-value-list (next-step reads attachments run conversation)))

(defun broker-reason-p (reason word)
  (and (stringp reason)
       (clean-string-p reason)
       (<= (length reason) 200)
       (search word reason)))

(defun body-value (body key)
  "The value after KEY in BODY, whose first element is its name."
  (getf (rest body) key))

(defun hint-ended-reason (bodies)
  (body-value (find :hint-ended bodies :key #'first) :reason))

(defun bodies-with-hint-reason (bodies reason)
  "BODIES with the REASON of each :HINT-ENDED body replaced by REASON."
  (mapcar (lambda (body)
            (if (eq (first body) :hint-ended)
                (let ((copy (copy-list body)))
                  (setf (getf (rest copy) :reason) reason)
                  copy)
                body))
          bodies))

(defun expect-broker-end-bodies (actual expected word)
  "Check ACTUAL whole, with the broker's own reason WORD in its :HINT-ENDED body.
Return that reason."
  (let ((reason (hint-ended-reason actual)))
    (is (broker-reason-p reason word) "reason ~S should hold ~S" reason word)
    (is (equal (bodies-with-hint-reason expected reason) actual))
    reason))

(defun step-request-parts (request)
  "The connection, request ID and conversation of a step's request, or NIL."
  (when request
    (let ((message (cdr request)))
      (list (car request)
            (wake-request-id message)
            (wake-request-conversation message)))))

(defun wake-entry (delivery &key (status :waiting) (attempts 0) seen-p)
  (list :delivery delivery :status status :attempts attempts :seen-p seen-p))

(defun plain-wakes (entries)
  (mapcar (lambda (entry)
            (make-wake :delivery (getf entry :delivery)
                       :status (getf entry :status)
                       :attempts (getf entry :attempts)
                       :seen-p (getf entry :seen-p)))
          entries))

(defun apply-wake-bodies (entries bodies)
  "ENTRIES after the :WAKES-CHANGED, :MAIL-SEEN and :HINT-STARTED bodies."
  (let ((state (copy-tree entries)))
    (dolist (body bodies state)
      (ecase (first body)
        (:hint-ended nil)
        (:mail-seen
         (let ((ids (body-value body :deliveries)))
           (dolist (entry state)
             (when (member (getf entry :delivery) ids :test #'string=)
               (setf (getf entry :seen-p) t)))))
        (:wakes-changed
         (let ((status (body-value body :status))
               (ids (body-value body :deliveries)))
           (dolist (entry state)
             (when (member (getf entry :delivery) ids :test #'string=)
               (setf (getf entry :status) status)))))
        (:hint-started
         (let ((ids (body-value body :deliveries)))
           (dolist (entry state)
             (when (member (getf entry :delivery) ids :test #'string=)
               (setf (getf entry :status) :attempting)
               (incf (getf entry :attempts))))))))))

;;; Seeing

(test seeing-marks-exactly-the-deliveries-concerned
  (dolist (case (list (list :waiting t)
                      (list :attempting nil)
                      (list :requested nil)
                      (list :failed nil)
                      (list :uncertain nil)
                      (list :unneeded nil)))
    (destructuring-bind (status waiting-p) case
      (let* ((open (list (wake-fixture "d1" :status status)))
             (expected (append '((:mail-seen :deliveries ("d1")))
                               (when waiting-p
                                 '((:wakes-changed :status :unneeded
                                    :deliveries ("d1")))))))
        (is (equal expected (see open '("d1"))) "~A" status)
        (is (equal expected (see open '("d1" "d1" "stranger")))
            "~A, repeated and with a stranger" status))))
  (let* ((open (list (wake-fixture "waiting")
                     (wake-fixture "attempting" :status :attempting :attempts 1)
                     (wake-fixture "requested" :status :requested :attempts 1)
                     (wake-fixture "failed" :status :failed :attempts 3)
                     (wake-fixture "uncertain" :status :uncertain :attempts 1)
                     (wake-fixture "unneeded" :status :unneeded)
                     (wake-fixture "seen" :status :attempting :attempts 1 :seen-p t)
                     (wake-fixture "beside"))))
    (is (equal '((:mail-seen :deliveries
                             ("waiting" "attempting" "requested" "failed"
                              "uncertain" "unneeded"))
                 (:wakes-changed :status :unneeded :deliveries ("waiting")))
               (see open '("waiting" "attempting" "requested" "failed" "uncertain"
                           "unneeded" "seen" "stranger" "waiting")))))
  (let ((open (list (wake-fixture "waiting")
                    (wake-fixture "seen" :status :requested :seen-p t))))
    (is (null (see open '("seen"))))
    (is (null (see open '("stranger"))))
    (is (null (see '() '("d1" "d1"))))))

;;; A result of the attempt

(test a-result-after-the-read
  (let ((unseen (wake-fixture "d1" :status :attempting :attempts 1))
        (seen (wake-fixture "d1" :status :attempting :attempts 1 :seen-p t)))
    (dolist (one (list unseen seen))
      (is (equal '((:hint-ended :hint "h1" :outcome :requested :reason nil)
                   (:wakes-changed :status :requested :deliveries ("d1")))
                 (end-hint (list one) (hint-fixture "h1") :requested nil))))
    (dolist (attempts '(1 2))
      (is (equal '((:hint-ended :hint "h1" :outcome :no-effect
                     :reason "no effect")
                   (:wakes-changed :status :waiting :deliveries ("d1")))
                 (end-hint (list (wake-fixture "d1" :status :attempting
                                               :attempts attempts))
                           (hint-fixture "h1") :no-effect "no effect"))))
    (is (equal '((:hint-ended :hint "h1" :outcome :no-effect
                   :reason "no effect")
                 (:wakes-changed :status :failed :deliveries ("d1")))
               (end-hint (list (wake-fixture "d1" :status :attempting
                                             :attempts 3))
                         (hint-fixture "h1") :no-effect "no effect")))
    (dolist (attempts '(1 2 3))
      (is (equal '((:hint-ended :hint "h1" :outcome :no-effect
                     :reason "no effect")
                   (:wakes-changed :status :unneeded :deliveries ("d1")))
                 (end-hint (list (wake-fixture "d1" :status :attempting
                                               :attempts attempts :seen-p t))
                           (hint-fixture "h1") :no-effect "no effect"))))
    (dolist (one (list unseen seen))
      (is (equal '((:hint-ended :hint "h1" :outcome :uncertain :reason "unsure")
                   (:wakes-changed :status :uncertain :deliveries ("d1")))
                 (end-hint (list one) (hint-fixture "h1") :uncertain "unsure")))))
  (let* ((hint (hint-fixture "h1"))
         (open (list (wake-fixture "attempting" :status :attempting :attempts 1)
                     (wake-fixture "waiting")
                     (wake-fixture "requested" :status :requested :attempts 1)
                     (wake-fixture "failed" :status :failed :attempts 3)
                     (wake-fixture "uncertain" :status :uncertain :attempts 1)
                     (wake-fixture "unneeded" :status :unneeded))))
    (is (equal '((:hint-ended :hint "h1" :outcome :requested :reason nil)
                 (:wakes-changed :status :requested :deliveries ("attempting")))
               (end-hint open hint :requested nil)))
    (is (equal '((:hint-ended :hint "h1" :outcome :uncertain :reason "unsure")
                 (:wakes-changed :status :uncertain :deliveries ("attempting")))
               (end-hint open hint :uncertain "unsure")))
    (is (equal '((:hint-ended :hint "h1" :outcome :no-effect
                   :reason "no effect")
                 (:wakes-changed :status :waiting :deliveries ("attempting")))
               (end-hint open hint :no-effect "no effect"))))
  (is (equal '((:hint-ended :hint "h1" :outcome :requested :reason nil))
             (end-hint (list (wake-fixture "d1")) (hint-fixture "h1")
                       :requested nil)))
  (let ((open (list (wake-fixture "a1" :status :attempting :attempts 1)
                    (wake-fixture "a2" :status :attempting :attempts 1 :seen-p t)
                    (wake-fixture "a3" :status :attempting :attempts 3)
                    (wake-fixture "a4" :status :attempting :attempts 3 :seen-p t)
                    (wake-fixture "a5" :status :attempting :attempts 2 :seen-p t))))
    (is (equal '((:hint-ended :hint "h1" :outcome :no-effect
                   :reason "no effect")
                 (:wakes-changed :status :unneeded
                  :deliveries ("a2" "a4" "a5"))
                 (:wakes-changed :status :failed :deliveries ("a3"))
                 (:wakes-changed :status :waiting :deliveries ("a1")))
               (end-hint open (hint-fixture "h1") :no-effect "no effect")))))

(test one-attempt-ends-differently-for-each-delivery
  (let* ((open (list (wake-fixture "one" :status :attempting :attempts 1)
                     (wake-fixture "seen" :status :attempting :attempts 3 :seen-p t)
                     (wake-fixture "two" :status :attempting :attempts 2)
                     (wake-fixture "three" :status :attempting :attempts 3)))
         (expected '((:hint-ended :hint "h1" :outcome :no-effect
                      :reason "no effect")
                     (:wakes-changed :status :unneeded :deliveries ("seen"))
                     (:wakes-changed :status :failed :deliveries ("three"))
                     (:wakes-changed :status :waiting
                      :deliveries ("one" "two")))))
    (is (equal expected
               (end-hint open (hint-fixture "h1") :no-effect "no effect")))))

(test settle-retired-turns-waiting-and-attempts-into-facts
  (is (equal '((:wakes-changed :status :unneeded :deliveries ("w1" "w2")))
             (settle-retired
              (wake-reads-fixture (list (wake-fixture "w1")
                                        (wake-fixture "w2"))
                                  :hint nil :new-hint *new-hint*))))
  (let* ((open (list (wake-fixture "a1" :status :attempting :attempts 1)
                     (wake-fixture "w1")
                     (wake-fixture "a2" :status :attempting :attempts 1 :seen-p t)
                     (wake-fixture "w2")))
         (reads (wake-reads-fixture
                 open :hint (hint-fixture "h1" :outcome nil :age 5)
                 :new-hint *new-hint*))
         (bodies (settle-retired reads))
         (reason (hint-ended-reason bodies)))
    (is (broker-reason-p reason "retired"))
    (is (equal (bodies-with-hint-reason
                '((:hint-ended :hint "h1" :outcome :uncertain :reason "x")
                  (:wakes-changed :status :uncertain :deliveries ("a1" "a2"))
                  (:wakes-changed :status :unneeded :deliveries ("w1" "w2")))
                reason)
               bodies)))
  (let* ((open (list (wake-fixture "w1")
                     (wake-fixture "r1" :status :requested :attempts 1)))
         (reads (wake-reads-fixture
                 open :hint (hint-fixture "h1" :outcome :requested :age 0)
                 :new-hint *new-hint*)))
    (is (equal '((:wakes-changed :status :unneeded :deliveries ("w1")))
               (settle-retired reads))))
  (is (null (settle-retired
             (wake-reads-fixture '() :hint nil :new-hint nil)))))

;;; A result of the attempt

(test take-result-ends-the-hint-from-its-carrier
  (let* ((open (list (wake-fixture "one" :status :attempting :attempts 1)
                     (wake-fixture "three" :status :attempting :attempts 3)
                     (wake-fixture "seen" :status :attempting :attempts 1 :seen-p t)
                     (wake-fixture "waiting")))
         (base (attached '(:a :started 100 :wake :any)
                         '(:b :started 200 :wake :any)
                         '(:c :started 50 :wake :any)))
         (attachments (carry-hint (carry-hint base :a "h1") :b "other"))
         (b-before (find :b attachments :key #'attachment-connection))
         (c-before (find :c attachments :key #'attachment-connection))
         (reads (wake-reads-fixture
                 open :hint (hint-fixture "h1" :age 0) :new-hint *new-hint*)))
    (loop for (outcome reason expected)
            in (list
                (list :requested nil
                      '((:hint-ended :hint "h1" :outcome :requested :reason nil)
                        (:wakes-changed :status :requested
                                        :deliveries ("one" "three" "seen"))))
                (list :no-effect "no effect"
                      '((:hint-ended :hint "h1" :outcome :no-effect
                                     :reason "no effect")
                        (:wakes-changed :status :unneeded :deliveries ("seen"))
                        (:wakes-changed :status :failed :deliveries ("three"))
                        (:wakes-changed :status :waiting :deliveries ("one"))))
                (list :uncertain "unsure"
                      '((:hint-ended :hint "h1" :outcome :uncertain :reason "unsure")
                        (:wakes-changed :status :uncertain
                                        :deliveries ("one" "three" "seen")))))
          do (multiple-value-bind (bodies after)
                 (take-result reads attachments :a "h1" outcome reason)
               (is (equal expected bodies) "~A" outcome)
               (is (equal '(:c :b :a) (mapcar #'attachment-connection after)))
               (is (null (hint-carrier after "h1")))
               (is (eq :b (hint-carrier after "other")))
               (is (eq b-before (find :b after :key #'attachment-connection)))
               (is (eq c-before (find :c after :key #'attachment-connection)))
               (is (eq :a (hint-carrier attachments "h1")))))
    (let* ((attachments (carry-hint
                         (attached (list :a :run *earlier-run-uuid* :wake :any))
                         :a "h1"))
           (reads (wake-reads-fixture
                   open :hint (hint-fixture "h1" :age 0) :new-hint *new-hint*)))
      (multiple-value-bind (bodies after)
          (take-result reads attachments :a "h1" :requested nil)
        (is (equal '((:hint-ended :hint "h1" :outcome :requested :reason nil)
                     (:wakes-changed :status :requested
                                     :deliveries ("one" "three" "seen")))
                   bodies))
        (is (equal '(:a) (mapcar #'attachment-connection after)))
        (is (null (hint-carrier after "h1")))))))

(test take-result-changes-nothing-when-it-does-not-count
  (let* ((open (list (wake-fixture "one" :status :attempting :attempts 1)))
         (base (attached '(:a :started 100 :wake :any)
                         '(:b :started 200 :wake :any)))
         (carrier (carry-hint base :a "h1"))
         (reads (wake-reads-fixture
                 open :hint (hint-fixture "h1" :age 0) :new-hint *new-hint*))
         (reads-with-outcome
           (wake-reads-fixture
            open :hint (hint-fixture "h1" :outcome :requested :age 0)
            :new-hint *new-hint*))
         (reads-without-hint
           (wake-reads-fixture open :hint nil :new-hint *new-hint*))
         (earlier-reads
           (wake-reads-fixture
            open :hint (hint-fixture "earlier" :age 0) :new-hint *new-hint*)))
    (flet ((unchanged (attachments reads connection id label)
             (multiple-value-bind (bodies after)
                 (take-result reads attachments connection id :uncertain "late")
               (is (null bodies) "~A" label)
               (is (equal attachments after) "~A" label))))
      (unchanged carrier reads :b "h1"
                 "another connection of the launch that carries nothing")
      (unchanged carrier reads :ghost "h1" "a connection that is not attached")
      (unchanged carrier reads :a "unknown" "an unknown ID from the carrier")
      (unchanged (carry-hint base :a "newer") earlier-reads :a "earlier"
                 "the ID of an earlier hint than the one the connection carries")
      (unchanged carrier reads-with-outcome :a "h1"
                 "a hint in the reads that already has an outcome")
      (unchanged carrier reads-without-hint :a "h1" "reads without a hint")
      (unchanged carrier reads :b "h1"
                 "another connection that carries nothing with the right ID"))
    (let* ((attachments (carry-hint base :a "h1"))
           (reads (wake-reads-fixture
                   (list (wake-fixture "one" :status :attempting :attempts 1)
                         (wake-fixture "two" :status :attempting :attempts 1))
                   :hint (hint-fixture "h1" :age 0) :new-hint *new-hint*))
           (first (multiple-value-list
                   (take-result reads attachments :a "h1" :requested nil)))
           (after (second first)))
      (is (equal '((:hint-ended :hint "h1" :outcome :requested :reason nil)
                   (:wakes-changed :status :requested :deliveries ("one" "two")))
                 (first first)))
      (multiple-value-bind (bodies again)
          (take-result reads after :a "h1" :no-effect "no effect")
        (is (null bodies))
        (is (equal after again))))))

;;; The check's next step, row by row

(test a-hint-that-no-connection-carries-is-uncertain
  (let* ((open (list (wake-fixture "a1" :status :attempting :attempts 1)
                     (wake-fixture "w1")))
         (expected '((:hint-ended :hint "h1" :outcome :uncertain :reason "x")
                     (:wakes-changed :status :uncertain :deliveries ("a1")))))
    (dolist (age '(0 31))
      (let* ((reads (wake-reads-fixture
                     open :hint (hint-fixture "h1" :age age) :new-hint *new-hint*))
             (outcome (next-step-result reads '())))
        (is (null (second outcome)) "age ~A" age)
        (is (null (third outcome)) "age ~A" age)
        (expect-broker-end-bodies (first outcome) expected "connection")))
    (let* ((attachments (carry-hint (attached '(:a :wake :any)) :a "other"))
           (reads (wake-reads-fixture
                   open :hint (hint-fixture "h1" :age 0) :new-hint *new-hint*))
           (outcome (next-step-result reads attachments))
           (after (second outcome)))
      (is (eq (first attachments) (first after)))
      (is (eq :a (hint-carrier after "other")))
      (is (null (third outcome)))
      (expect-broker-end-bodies (first outcome) expected "connection"))
    (let* ((attachments (carry-hint
                         (attached (list :a :run *earlier-run-uuid* :wake :any))
                         :a "h1"))
           (reads (wake-reads-fixture
                   open :hint (hint-fixture "h1" :age 0) :new-hint *new-hint*))
           (outcome (next-step-result reads attachments)))
      (is (equal (list nil attachments nil) outcome))
      (is (eq attachments (second outcome))))
    (let* ((base (attached '(:a :wake :any)))
           (row1-reads (wake-reads-fixture
                        open :hint (hint-fixture "h1" :age 31)
                        :new-hint *new-hint*))
           (row1 (expect-broker-end-bodies
                  (first (next-step-result row1-reads base)) expected "connection"))
           (row2 (expect-broker-end-bodies
                  (first (next-step-result
                          row1-reads (carry-hint base :a "h1")))
                  expected "30 s")))
      (is (not (equal row1 row2))))))

(test a-hint-without-a-result-ends-after-30-seconds
  (let* ((open (list (wake-fixture "a1" :status :attempting :attempts 1)
                     (wake-fixture "w1")))
         (expected '((:hint-ended :hint "h1" :outcome :uncertain :reason "x")
                     (:wakes-changed :status :uncertain :deliveries ("a1")))))
    (dolist (age '(29 29.9))
      (let* ((reads (wake-reads-fixture
                     open :hint (hint-fixture "h1" :age age) :new-hint *new-hint*))
             (attachments (carry-hint (attached '(:a :wake :any)) :a "h1"))
             (outcome (next-step-result reads attachments)))
        (is (equal (list nil attachments nil) outcome) "age ~A" age)
        (is (eq attachments (second outcome)) "age ~A" age)))
    (dolist (age '(30 31))
      (let* ((base (attached '(:c :started 25 :wake :any)
                             '(:b :started 50 :wake :any)
                             '(:a :started 100 :wake :conversation)))
             (attachments (carry-hint (carry-hint base :a "h1") :b "other"))
             (b-before (find :b attachments :key #'attachment-connection))
             (c-before (find :c attachments :key #'attachment-connection))
             (reads (wake-reads-fixture
                     open :hint (hint-fixture "h1" :age age) :new-hint *new-hint*))
             (outcome (next-step-result reads attachments))
             (after (second outcome)))
        (is (null (third outcome)) "age ~A" age)
        (expect-broker-end-bodies (first outcome) expected "30 s")
        (is (equal '(:a :b :c) (mapcar #'attachment-connection after)))
        (is (null (hint-carrier after "h1")))
        (is (eq :b (hint-carrier after "other")))
        (is (eq b-before (find :b after :key #'attachment-connection)))
        (is (eq c-before (find :c after :key #'attachment-connection)))
        (is (eq :a (hint-carrier attachments "h1")))))))

(test one-hint-at-a-time
  (let* ((open (list (wake-fixture "a1" :status :attempting :attempts 1)
                     (wake-fixture "w1")))
         (reads (wake-reads-fixture
                 open
                 :hint (hint-fixture "h1" :outcome nil :age 5 :seen-p t)
                 :new-hint *new-hint*))
         (attachments (carry-hint (attached '(:a :wake :any)) :a "h1"))
         (outcome (next-step-result reads attachments :conversation "conv")))
    (is (equal (list nil attachments nil) outcome))
    (is (eq attachments (second outcome)))))

(test without-waiting-mail-nothing-happens
  (let ((attachments (attached '(:a :wake :any))))
    (let ((outcome (next-step-result
                    (wake-reads-fixture '() :hint nil :new-hint nil)
                    attachments)))
      (is (equal (list nil attachments nil) outcome))
      (is (eq attachments (second outcome))))
    (let ((open (list (wake-fixture "r1" :status :requested :attempts 1)
                      (wake-fixture "f1" :status :failed :attempts 3)
                      (wake-fixture "u1" :status :uncertain :attempts 1)))
          (hints (list nil
                       (hint-fixture "h1" :outcome :requested :age 0)
                       (hint-fixture "h1" :outcome :requested :age 599.9)
                       (hint-fixture "h1" :outcome :requested :age 600 :seen-p t)
                       (hint-fixture "h1" :outcome :no-effect :age 0)
                       (hint-fixture "h1" :outcome :no-effect :age 9.9)
                       (hint-fixture "h1" :outcome :no-effect :age 10 :seen-p t)
                       (hint-fixture "h1" :outcome :uncertain :age 0)
                       (hint-fixture "h1" :outcome :uncertain :age 1000))))
      (dolist (hint hints)
        (let* ((reads (wake-reads-fixture open :hint hint :new-hint *new-hint*))
               (outcome (next-step-result reads attachments :conversation "conv")))
          (is (equal (list nil attachments nil) outcome) "hint ~S" hint)
          (is (eq attachments (second outcome)) "hint ~S" hint))))))

(test an-unseen-hint-holds-later-mail-for-ten-minutes-and-no-longer
  (let* ((open (list (wake-fixture "old" :status :requested :attempts 1)
                     (wake-fixture "later" :status :waiting :attempts 0)))
         (attachments (attached '(:a :started 100 :wake :any)))
         (conversation "conv-9")
         (expected-start `((:hint-started :hint ,*new-hint* :deliveries ("later")))))
    (dolist (age '(0 599 599.9 -5))
      (let* ((reads (wake-reads-fixture
                     open
                     :hint (hint-fixture "old-hint" :outcome :requested :age age)
                     :new-hint *new-hint*))
             (outcome (next-step-result reads attachments
                                        :conversation conversation)))
        (is (equal (list nil attachments nil) outcome) "age ~A" age)
        (is (eq attachments (second outcome)) "age ~A" age)))
    (dolist (case (list (list 600 nil) (list 601 nil) (list 0 t)))
      (destructuring-bind (age seen-p) case
        (let* ((reads (wake-reads-fixture
                       open
                       :hint (hint-fixture "old-hint" :outcome :requested
                                           :age age :seen-p seen-p)
                       :new-hint *new-hint*))
               (outcome (next-step-result reads attachments
                                          :conversation conversation))
               (after (second outcome)))
          (is (equal expected-start (first outcome)) "age ~A seen ~A" age seen-p)
          (is (eq :a (hint-carrier after *new-hint*)))
          (is (equal `(:a ,*new-hint* "conv-9")
                     (step-request-parts (third outcome)))))))))

(test three-attempts-without-effect-fail-with-a-pause-between
  (let* ((open (list (wake-fixture "old" :status :waiting :attempts 1)
                     (wake-fixture "later" :status :waiting :attempts 0)))
         (attachments (attached '(:a :wake :any)))
         (expected-start `((:hint-started :hint ,*new-hint*
                            :deliveries ("old" "later")))))
    (dolist (case '((0 nil) (9 nil) (9.9 nil) (0 t) (9.9 t)))
      (destructuring-bind (age seen-p) case
        (let* ((reads (wake-reads-fixture
                       open
                       :hint (hint-fixture "h1" :outcome :no-effect
                                           :age age :seen-p seen-p)
                       :new-hint *new-hint*))
               (outcome (next-step-result reads attachments :conversation "conv")))
          (is (equal (list nil attachments nil) outcome)
              "age ~A seen ~A" age seen-p))))
    (dolist (case '((10 nil) (11 nil) (10 t)))
      (destructuring-bind (age seen-p) case
        (let* ((reads (wake-reads-fixture
                       open
                       :hint (hint-fixture "h1" :outcome :no-effect
                                           :age age :seen-p seen-p)
                       :new-hint *new-hint*))
               (outcome (next-step-result reads attachments :conversation "conv"))
               (after (second outcome)))
          (is (equal expected-start (first outcome)) "age ~A seen ~A" age seen-p)
          (is (eq :a (hint-carrier after *new-hint*)))
          (is (equal `(:a ,*new-hint* "conv")
                     (step-request-parts (third outcome)))))))
    (let* ((attachments (attached '(:a :wake :any)))
           (state (list (wake-entry "first")))
           (hint nil))
      (loop for attempt from 1 to 3
            for hint-id in (list (hint-uuid 1) (hint-uuid 2) (hint-uuid 3))
            for ending in '(:waiting :waiting :failed)
            do (let* ((reads (wake-reads-fixture
                              (plain-wakes state) :hint hint :new-hint hint-id))
                      (outcome (next-step-result reads attachments
                                                 :conversation "conv")))
                 (is (equal (list (list :hint-started :hint hint-id
                                        :deliveries '("first")))
                            (first outcome)))
                 (setf state (apply-wake-bodies state (first outcome)))
                 (is (equal (list (list :delivery "first" :status :attempting
                                        :attempts attempt :seen-p nil))
                            state))
                 (let ((bodies (end-hint (plain-wakes state)
                                         (hint-fixture hint-id :outcome nil)
                                         :no-effect "no effect")))
                   (is (equal (list (list :hint-ended :hint hint-id
                                          :outcome :no-effect
                                          :reason "no effect")
                                    (list :wakes-changed :status ending
                                          :deliveries '("first")))
                              bodies))
                   (setf state (apply-wake-bodies state bodies)))
                 (setf hint (hint-fixture hint-id :outcome :no-effect :age 10))))
      (setf state (append state (list (wake-entry "later"))))
      (let* ((reads (wake-reads-fixture
                     (plain-wakes state)
                     :hint (hint-fixture (hint-uuid 3) :outcome :no-effect :age 10)
                     :new-hint (hint-uuid 4)))
             (outcome (next-step-result reads attachments :conversation "conv")))
        (is (equal `((:hint-started :hint ,(hint-uuid 4) :deliveries ("later")))
                   (first outcome)))
        (setf state (apply-wake-bodies state (first outcome)))
        (is (equal '((:delivery "first" :status :failed
                     :attempts 3 :seen-p nil)
                     (:delivery "later" :status :attempting
                      :attempts 1 :seen-p nil))
                   state))))))

(test after-an-uncertain-hint-later-mail-is-hinted-at-once
  (let* ((open (list (wake-fixture "uncertain" :status :uncertain :attempts 1)
                     (wake-fixture "later")))
         (reads (wake-reads-fixture
                 open
                 :hint (hint-fixture "h1" :outcome :uncertain :age 0)
                 :new-hint *new-hint*))
         (attachments (attached '(:a :wake :any)))
         (outcome (next-step-result reads attachments :conversation "conv"))
         (after (second outcome)))
    (is (equal `((:hint-started :hint ,*new-hint* :deliveries ("later")))
               (first outcome)))
    (is (eq :a (hint-carrier after *new-hint*)))
    (is (equal `(:a ,*new-hint* "conv")
               (step-request-parts (third outcome))))))

(test without-an-adapter-that-can-be-woken-no-attempt-is-used
  (let* ((open (list (wake-fixture "waiting")))
         (reads (wake-reads-fixture open :hint nil :new-hint *new-hint*)))
    (dolist (case (list
                   (list "no adapter" '())
                   (list "earlier run"
                         (attached (list :a :run *earlier-run-uuid* :wake :any)))
                   (list "without wake"
                         (attached '(:a :wake nil)))
                   (list "needs conversation"
                         (attached '(:a :wake :conversation)))
                   (list "preferred needs conversation"
                         (attached '(:b :started 100 :wake :any)
                                   '(:a :started 200 :wake :conversation)))))
      (destructuring-bind (label attachments) case
        (let ((outcome (next-step-result reads attachments :conversation nil)))
          (is (equal (list nil attachments nil) outcome) "~A" label)
          (is (eq attachments (second outcome)) "~A" label))))))

(test a-new-hint-covers-all-waiting-mail
  (let* ((open (list (wake-fixture "first-waiting")
                     (wake-fixture "requested" :status :requested :attempts 1)
                     (wake-fixture "second-waiting" :attempts 2)
                     (wake-fixture "failed" :status :failed :attempts 3)
                     (wake-fixture "uncertain" :status :uncertain :attempts 1)
                     (wake-fixture "unneeded" :status :unneeded)))
         (reads (wake-reads-fixture
                 open
                 :hint (hint-fixture "last-hint" :outcome :uncertain :age 0)
                 :new-hint *new-hint*))
         (expected-bodies
           `((:hint-started :hint ,*new-hint*
                            :deliveries ("first-waiting" "second-waiting"))))
         (expected-connections '(:a :b :old)))
    (labels ((check (attachments conversation request-conversation)
               (let* ((outcome (next-step-result reads attachments
                                                 :conversation conversation))
                      (after (second outcome)))
                 (is (equal expected-bodies (first outcome)))
                 (is (equal expected-connections
                            (mapcar #'attachment-connection after)))
                 (is (eq :a (hint-carrier after *new-hint*)))
                 (is (eq :b (hint-carrier after "other-hint")))
                 (is (null (hint-carrier after "last-hint")))
                 (is (equal (list :a *new-hint* request-conversation)
                            (step-request-parts (third outcome))))
                 after)))
      (let* ((base (attached '(:old :started 50 :wake :any)
                             '(:b :started 90 :wake :conversation)
                             '(:a :started 100 :wake :any)))
             (attachments (carry-hint base :b "other-hint"))
             (copy (copy-list attachments))
             (after (check attachments "conv-8" "conv-8")))
        (is (equal copy attachments))
        (is (null (hint-carrier attachments *new-hint*)))
        (is (eq :b (hint-carrier attachments "other-hint")))
        (is (equal expected-connections
                   (mapcar #'attachment-connection attachments)))
        (dolist (connection '(:b :old))
          (is (eq (find connection attachments :key #'attachment-connection)
                  (find connection after :key #'attachment-connection)))))
      (let* ((base (attached '(:old :started 50 :wake :any)
                             '(:b :started 90 :wake :conversation)
                             '(:a :started 100 :wake :any)))
             (attachments (carry-hint base :b "other-hint")))
        (check attachments nil nil))
      (let* ((base (attached '(:old :started 50 :wake :any)
                             '(:b :started 90 :wake :any)
                             '(:a :started 100 :wake :conversation)))
             (attachments (carry-hint base :b "other-hint")))
        (check attachments "conv-b" "conv-b")))))

(test the-earlier-row-decides-between-neighbours
  (let* ((open (list (wake-fixture "attempting" :status :attempting :attempts 1)
                     (wake-fixture "waiting")))
         (expected '((:hint-ended :hint "h1" :outcome :uncertain :reason "x")
                     (:wakes-changed :status :uncertain :deliveries ("attempting")))))
    (let* ((reads (wake-reads-fixture
                   open :hint (hint-fixture "h1" :age 31) :new-hint *new-hint*))
           (row1 (expect-broker-end-bodies
                  (first (next-step-result reads '())) expected "connection"))
           (row2 (expect-broker-end-bodies
                  (first (next-step-result
                          reads (carry-hint (attached '(:a :wake :any)) :a "h1")))
                  expected "30 s"))
           (retired (expect-broker-end-bodies
                     (settle-retired
                      (wake-reads-fixture
                       open :hint (hint-fixture "h1" :outcome nil :age 5)
                       :new-hint *new-hint*))
                     '((:hint-ended :hint "h1" :outcome :uncertain :reason "x")
                       (:wakes-changed :status :uncertain :deliveries ("attempting"))
                       (:wakes-changed :status :unneeded :deliveries ("waiting")))
                     "retired")))
      (is (not (equal row1 row2)))
      (is (not (equal row1 retired)))
      (is (not (equal row2 retired))))
    (let ((outcome (next-step-result
                    (wake-reads-fixture
                     open :hint (hint-fixture "h1" :age 30) :new-hint *new-hint*)
                    (carry-hint (attached '(:a :wake :any)) :a "h1"))))
      (expect-broker-end-bodies (first outcome) expected "30 s"))
    (let* ((reads (wake-reads-fixture
                   open :hint (hint-fixture "h1" :age 0) :new-hint *new-hint*))
           (attachments (carry-hint (attached '(:a :wake :any)) :a "h1"))
           (outcome (next-step-result reads attachments :conversation "conv")))
      (is (equal (list nil attachments nil) outcome))
      (is (eq attachments (second outcome))))
    (let* ((open (list (wake-fixture "requested" :status :requested :attempts 1)))
           (reads (wake-reads-fixture
                   open
                   :hint (hint-fixture "h1" :outcome :requested :age 0)
                   :new-hint *new-hint*))
           (attachments (attached '(:a :wake :any)))
           (outcome (next-step-result reads attachments :conversation "conv")))
      (is (equal (list nil attachments nil) outcome))
      (is (eq attachments (second outcome))))
    (let* ((reads (wake-reads-fixture
                   open
                   :hint (hint-fixture "h1" :outcome :requested :age 0)
                   :new-hint *new-hint*))
           (outcome (next-step-result reads '() :conversation "conv")))
      (is (equal (list nil nil nil) outcome)))
    (let* ((reads (wake-reads-fixture
                   open
                   :hint (hint-fixture "h1" :outcome :no-effect :age 0)
                   :new-hint *new-hint*))
           (outcome (next-step-result reads '() :conversation "conv")))
      (is (equal (list nil nil nil) outcome)))))

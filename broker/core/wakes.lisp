;;;; The wake rules: what happens to a wake now. Pure, without a clock: ages come as numbers.
;;;; Each rule returns bodies, which are facts without their launch, as the mail rules do.

(defpackage #:postal-broker/core/wakes
  (:use #:cl)
  (:import-from #:postal-broker/core/attachments
                #:attachment-connection #:attachment-hello
                #:carry-hint #:forget-hint #:hint-carrier #:preferred-adapter)
  (:import-from #:postal-broker/core/protocol
                #:hello-wake #:make-wake-request)
  (:export #:wake-status #:wake-reads #:make-wake #:make-hint #:make-wake-reads
           #:see #:end-hint #:settle-retired #:take-result #:next-step
           #:wake-reads-hint #:hint-id))

(in-package #:postal-broker/core/wakes)

(defconstant +result-limit+ 30
  "The seconds after which a hint without a result ends as :UNCERTAIN.")
(defconstant +requested-hold+ 600
  "The seconds for which a :REQUESTED hint holds back later mail, while none of its own is seen.")
(defconstant +no-effect-hold+ 10
  "The seconds between a :NO-EFFECT hint and the next attempt.")
(defconstant +attempt-limit+ 3
  "The attempts for each delivery.")

(defparameter *no-connection-reason*
  "the hint has no result and no live connection carries it")
(defparameter *result-limit-reason*
  "the hint has no result after 30 s")
(defparameter *retired-reason*
  "the launch retired before the hint had a result")

(deftype wake-status ()
  "The status of a row of wakes."
  '(member :waiting :attempting :requested :failed :uncertain :unneeded))

(defstruct (wake (:predicate nil) (:copier nil))
  "An open wake: unseen, or :ATTEMPTING. ATTEMPTS includes the running attempt."
  (delivery (error "DELIVERY is required.") :type string :read-only t)
  (status (error "STATUS is required.") :type wake-status :read-only t)
  (attempts (error "ATTEMPTS is required.") :type (integer 0) :read-only t)
  (seen-p (error "SEEN-P is required.") :type boolean :read-only t))

(defstruct (hint (:predicate nil) (:copier nil))
  "The launch's last hint. OUTCOME is NIL while there is no result. AGE is in seconds, since its
end or else its start, and negative when the clock went back. SEEN-P: some of its mail has been
seen."
  (id (error "ID is required.") :type string :read-only t)
  (outcome (error "OUTCOME is required.")
           :type (or null (member :requested :no-effect :uncertain)) :read-only t)
  (age (error "AGE is required.") :type real :read-only t)
  (seen-p (error "SEEN-P is required.") :type boolean :read-only t))

(defstruct (wake-reads (:predicate nil) (:copier nil))
  "OPEN is a list of open wakes in the store's order. HINT and NEW-HINT are NIL
when OPEN is empty."
  (open (error "OPEN is required.") :type list :read-only t)
  (hint (error "HINT is required.") :type (or null hint) :read-only t)
  (new-hint (error "NEW-HINT is required.")
            :type (or null string) :read-only t))

(defun having-status (status open)
  "The wakes of OPEN that have STATUS."
  (remove status open :key #'wake-status :test-not #'eq))

(defun deliveries-of (wakes)
  (mapcar #'wake-delivery wakes))

(defun wakes-changed (status wakes)
  "The bodies, one or none, that give WAKES the new STATUS."
  (and wakes
       (list (list :wakes-changed :status status :deliveries (deliveries-of wakes)))))

(defun see (open deliveries)
  "The bodies that record that the agent has seen DELIVERIES, as far as they are unseen in OPEN."
  (let ((concerned (remove-if-not (lambda (wake)
                                    (and (not (wake-seen-p wake))
                                         (member (wake-delivery wake) deliveries
                                                 :test #'string=)))
                                  open)))
    (and concerned
         (cons (list :mail-seen :deliveries (deliveries-of concerned))
               (wakes-changed :unneeded (having-status :waiting concerned))))))

(defun status-after (outcome wake)
  "The status of WAKE, which was :ATTEMPTING, when its hint ends with OUTCOME."
  (cond ((not (eq outcome :no-effect)) outcome)
        ((wake-seen-p wake) :unneeded)
        ((>= (wake-attempts wake) +attempt-limit+) :failed)
        (t :waiting)))

(defun end-hint (open hint outcome reason)
  "The bodies that end HINT and settle the wakes that it covers."
  (cons (list :hint-ended :hint (hint-id hint) :outcome outcome :reason reason)
        (loop with attempting = (having-status :attempting open)
              for status in '(:requested :uncertain :unneeded :failed :waiting)
              append (wakes-changed status
                                    (remove status attempting
                                            :key (lambda (wake) (status-after outcome wake))
                                            :test-not #'eq)))))

(defun without-result-p (hint)
  "True when HINT is an attempt that has not ended. HINT may be NIL."
  (and hint (null (hint-outcome hint))))

(defun settle-retired (reads)
  "The bodies that settle the open wakes of a launch that retires."
  (let ((open (wake-reads-open reads))
        (hint (wake-reads-hint reads)))
    (append (and (without-result-p hint)
                 (end-hint open hint :uncertain *retired-reason*))
            (wakes-changed :unneeded (having-status :waiting open)))))

(defun end-carried-hint (open hint attachments outcome reason)
  "The bodies that end HINT, and the attachments, in which nobody carries it any more."
  (values (end-hint open hint outcome reason)
          (forget-hint attachments (hint-id hint))))

(defun take-result (reads attachments connection id outcome reason)
  "The bodies and the attachments after CONNECTION has given a result for the hint ID. It counts
only while the hint runs and CONNECTION carries it. Any other result changes nothing."
  (let ((hint (wake-reads-hint reads)))
    (if (and (without-result-p hint)
             (string= id (hint-id hint))
             (eql connection (hint-carrier attachments id)))
        (end-carried-hint (wake-reads-open reads) hint attachments outcome reason)
        (values '() attachments))))

(defun ended-within-p (hint outcome limit)
  "True when HINT ended with OUTCOME less than LIMIT seconds ago. HINT may be NIL."
  (and hint
       (eq (hint-outcome hint) outcome)
       (< (hint-age hint) limit)))

(defun can-wake-p (adapter conversation)
  "True when ADAPTER, an attachment or NIL, can be woken with CONVERSATION, which may be NIL."
  (and adapter
       (or conversation
           (eq (hello-wake (attachment-hello adapter)) :any))))

(defun next-step (reads attachments run conversation)
  "The one step that a check takes for a live launch, as three values: the bodies, the
attachments after it, and what to send, as (CONNECTION . WAKE-REQUEST) or NIL. The clauses are the
rows of the table \"What a check does\" in SL-006's design, section 2, and their order matters."
  (let* ((open (wake-reads-open reads))
         (hint (wake-reads-hint reads))
         (waiting (having-status :waiting open))
         (adapter (preferred-adapter attachments run)))
    (flet ((nothing ()
             (values '() attachments nil))
           (end-uncertain (reason)
             (multiple-value-bind (bodies after)
                 (end-carried-hint open hint attachments :uncertain reason)
               (values bodies after nil))))
      (cond ((and (without-result-p hint)
                  (null (hint-carrier attachments (hint-id hint))))
             (end-uncertain *no-connection-reason*))
            ((and (without-result-p hint)
                  (>= (hint-age hint) +result-limit+))
             (end-uncertain *result-limit-reason*))
            ((without-result-p hint) (nothing))
            ((null waiting) (nothing))
            ((and (ended-within-p hint :requested +requested-hold+)
                  (not (hint-seen-p hint)))
             (nothing))
            ((ended-within-p hint :no-effect +no-effect-hold+) (nothing))
            ((not (can-wake-p adapter conversation)) (nothing))
            (t
             (let ((new-hint (wake-reads-new-hint reads))
                   (connection (attachment-connection adapter)))
               (values (list (list :hint-started :hint new-hint
                                   :deliveries (deliveries-of waiting)))
                       (carry-hint attachments connection new-hint)
                       (cons connection (make-wake-request new-hint conversation)))))))))

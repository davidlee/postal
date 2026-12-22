;;;; The notifier: one thread and one bounded queue for the desktop notifications.

(defpackage #:postal-broker/notifier
  (:use #:cl)
  (:import-from #:postal-broker/condition-text #:condition-text)
  (:import-from #:postal-broker/core/notification #:notify-arguments)
  (:import-from #:postal-broker/process-runner #:run-program-with-deadline #:+poll-interval+)
  (:export #:make-notifier #:notify #:stop-notifier
           #:+queue-limit+ #:+run-limit+ #:+poll-interval+ #:+join-limit+))

(in-package #:postal-broker/notifier)

(defconstant +queue-limit+ 100
  "The most notifications that wait for the notifier thread.")

(defconstant +run-limit+ 5
  "The seconds a notification program may run before it is killed.")

(defconstant +join-limit+ 2
  "The most seconds STOP-NOTIFIER waits for its thread.")

(defstruct (notifier (:constructor %make-notifier (program log queue-limit run-limit join-limit))
                     (:predicate nil)
                     (:copier nil))
  (program "" :type string :read-only t)
  (log #'identity :type function :read-only t)
  (queue-limit +queue-limit+ :type integer :read-only t)
  (run-limit +run-limit+ :read-only t)
  (join-limit +join-limit+ :read-only t)
  (mutex (sb-thread:make-mutex :name "postal notifier") :read-only t)
  (condition (sb-thread:make-waitqueue :name "postal notifier") :read-only t)
  (queue '() :type list)
  (stopped nil :type boolean)
  (thread nil))

(defun delivery-prefix (delivery)
  "The first eight characters of DELIVERY."
  (subseq delivery 0 (min 8 (length delivery))))

(defun log-notification (notifier text)
  "Log TEXT through NOTIFIER's log. A log that fails changes nothing."
  (ignore-errors (funcall (notifier-log notifier) text)))

(defun notify (notifier title body delivery)
  "Queue a notification for DELIVERY, or drop it and log when the queue is full. Return at once."
  (let ((dropped nil))
    (sb-thread:with-mutex ((notifier-mutex notifier))
      (cond ((notifier-stopped notifier))
            ((>= (length (notifier-queue notifier)) (notifier-queue-limit notifier))
             (setf dropped t))
            (t
             (setf (notifier-queue notifier)
                   (append (notifier-queue notifier)
                           (list (list title body delivery))))
             (sb-thread:condition-notify (notifier-condition notifier)))))
    (when dropped
      (log-notification
       notifier
       (format nil "notification d:~A dropped: the queue is full"
               (delivery-prefix delivery)))))
  nil)

(defun stop-requested-p (notifier)
  "Whether a stop has been asked for."
  (sb-thread:with-mutex ((notifier-mutex notifier))
    (notifier-stopped notifier)))

(defun take-entry (notifier)
  "The oldest queued entry, or NIL when NOTIFIER is stopping."
  (sb-thread:with-mutex ((notifier-mutex notifier))
    (loop
      (cond ((notifier-stopped notifier)
             (setf (notifier-queue notifier) '())
             (return nil))
            ((notifier-queue notifier)
             (return (pop (notifier-queue notifier))))
            (t
             (sb-thread:condition-wait (notifier-condition notifier)
                                       (notifier-mutex notifier)))))))

(defun outcome-text (notifier outcome)
  "The log's words for OUTCOME, the outcome of a notification program that did not exit with 0."
  (cond ((eq outcome :timeout)
         (format nil "killed after ~A s" (notifier-run-limit notifier)))
        ((eq outcome :stopped) "killed: the notifier stopped")
        ((eq outcome :start-failed) "failed: the program could not start")
        ((consp outcome) (format nil "failed: killed by signal ~D" (second outcome)))
        (t (format nil "failed: exit status ~D" outcome))))

(defun run-entry (notifier entry)
  "Run one queued ENTRY, killing its process group at the end. Log a failure and go on."
  (destructuring-bind (title body delivery) entry
    (handler-case
        (let ((outcome (run-program-with-deadline
                        (notifier-program notifier) (notify-arguments title body)
                        :limit (notifier-run-limit notifier)
                        :stop-p (lambda () (stop-requested-p notifier)))))
          (unless (eql outcome 0)
            (log-notification notifier
                              (format nil "notification d:~A ~A" (delivery-prefix delivery)
                                      (outcome-text notifier outcome)))))
      (error (condition)
        (log-notification
         notifier
         (format nil "notification d:~A failed: ~A"
                 (delivery-prefix delivery)
                 (condition-text condition)))))))

(defun notifier-loop (notifier)
  "Take and run the queued notifications of NOTIFIER until it stops."
  (loop for entry = (take-entry notifier)
        while entry
        do (run-entry notifier entry)))

(defun make-notifier (program log &key (queue-limit +queue-limit+)
                                       (run-limit +run-limit+)
                                       (join-limit +join-limit+))
  "Start a thread that runs PROGRAM for each notification pushed by NOTIFY. LOG takes one line.
QUEUE-LIMIT, RUN-LIMIT and JOIN-LIMIT bound the queue, a program's run and the stop's join."
  (let ((notifier (%make-notifier program log queue-limit run-limit join-limit)))
    (setf (notifier-thread notifier)
          (sb-thread:make-thread (lambda () (notifier-loop notifier))
                                 :name "postal notifier"))
    notifier))

(defun stop-notifier (notifier)
  "Ask NOTIFIER to stop and join its thread for at most JOIN-LIMIT. Idempotent."
  (sb-thread:with-mutex ((notifier-mutex notifier))
    (setf (notifier-stopped notifier) t)
    (sb-thread:condition-notify (notifier-condition notifier)))
  (let ((thread (notifier-thread notifier)))
    (when thread
      (multiple-value-bind (value status)
          (sb-thread:join-thread thread :timeout (notifier-join-limit notifier)
                                 :default nil)
        (declare (ignore value))
        (when (eq status :timeout)
          (log-notification
           notifier
           (format nil "the notifier did not stop within ~A s"
                   (notifier-join-limit notifier)))))))
  nil)

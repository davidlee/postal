;;;; The broker: the one path for every change to a launch, and the check, its first user.
;;;;
;;;; The state lock covers the store's connection and the memory, so changes happen one after
;;;; another. Nothing under it waits for a client, opens or closes a socket, or deletes a file. Each
;;;; fact is logged under it, so that the lines keep the order of the facts.

(defpackage #:postal-broker/broker
  (:use #:cl)
  (:import-from #:postal-broker/core/fields #:control-character-p)
  (:import-from #:postal-broker/core/launch-id #:launch-id-text #:parse-launch-id)
  (:import-from #:postal-broker/core/process #:process-identity-pid #:conclude)
  (:import-from #:postal-broker/core/decide
                #:make-state #:make-check #:decide #:process-to-check #:names-another-process-p)
  (:import-from #:postal-broker/store
                #:with-store-transaction #:live-launches #:read-launch #:store-fact #:usable-p)
  (:import-from #:postal-broker/runtime-files
                #:registered-launches #:read-registration #:reject-registration
                #:bad-file-path #:bad-file-inode #:bad-file-modified #:bad-file-reason
                #:delete-launch-files)
  (:import-from #:postal-broker/processes #:observe)
  (:import-from #:postal-broker/socket-server
                #:make-socket-server #:socket-open-p #:open-launch-socket #:close-launch-socket)
  (:export #:make-broker #:change-launch #:check-launches))

(in-package #:postal-broker/broker)

(defun make-table ()
  (make-hash-table :test #'equal))

(defstruct (broker (:constructor %make-broker (store directory log)) (:predicate nil) (:copier nil))
  "MEMORY maps the text of a launch ID to the launch's attachments, if it has any. PROBLEMS holds
the keys of what the last check found wrong; only the check uses it."
  (store nil :read-only t)
  (directory nil :type string :read-only t)
  (log nil :type function :read-only t)
  (server nil)
  (lock (sb-thread:make-mutex :name "postal state") :read-only t)
  (log-lock (sb-thread:make-mutex :name "postal log") :read-only t)
  (memory (make-table) :type hash-table :read-only t)
  (problems (make-table) :type hash-table))

(defmacro with-state-lock ((broker) &body body)
  `(sb-thread:with-mutex ((broker-lock ,broker)) ,@body))

;;; The log

(defun log-line (broker text)
  "Log TEXT as one line. A log that fails changes nothing: there is nobody left to tell."
  (sb-thread:with-mutex ((broker-log-lock broker))
    (ignore-errors
     (funcall (broker-log broker) (substitute-if #\Space #'control-character-p text)))))

(defun log-value (value)
  (typecase value
    (null "null")
    (string (format nil "~S" value))
    (t (format nil "~(~A~)" value))))

(defun fact-line (fact)
  "The fact's name, its launch, and key=value for each other value that it carries."
  (destructuring-bind (name &key launch &allow-other-keys) fact
    (format nil "~(~A~) ~A~{ ~(~A~)=~A~}" name launch
            (loop for (key value) on (rest fact) by #'cddr
                  unless (eq key :launch)
                    collect key and collect (log-value value)))))

(defun make-broker (store directory handler log &key (hello-limit 5) (answer-limit 5))
  "A broker on STORE and the runtime directory DIRECTORY, without any open socket. HANDLER is
called with the broker, a launch ID and a connection, in that connection's own thread. LOG is
called with one line of text, from any thread, but never twice at once. A change that logs a
fact calls it with the state lock held, so it should not wait. See MAKE-SOCKET-SERVER for the
limits."
  (let ((broker (%make-broker store directory log)))
    (setf (broker-server broker)
          (make-socket-server directory
                              (lambda (launch-id connection)
                                (funcall handler broker launch-id connection))
                              (lambda (launch-id text)
                                (log-line broker
                                          (format nil "~A: ~A" (launch-id-text launch-id) text)))
                              :hello-limit hello-limit :answer-limit answer-limit))
    broker))

;;; The path

(defun attachments (broker launch-id)
  (values (gethash (launch-id-text launch-id) (broker-memory broker))))

(defun (setf attachments) (attachments broker launch-id)
  (if attachments
      (setf (gethash (launch-id-text launch-id) (broker-memory broker)) attachments)
      (remhash (launch-id-text launch-id) (broker-memory broker))))

(defun store-change (broker launch-id make-input)
  "The values of DECIDE, once the facts are committed."
  (with-store-transaction ((broker-store broker))
    (let ((state (make-state :launch-id launch-id
                             :stored (read-launch launch-id)
                             :attachments (attachments broker launch-id)
                             :socket-open-p (socket-open-p (broker-server broker) launch-id))))
      (multiple-value-bind (facts memory effects) (decide state (funcall make-input state))
        (mapc #'store-fact facts)
        (values facts memory effects)))))

(defun carry-out (broker launch-id effect)
  "NIL, or the reason that EFFECT failed."
  (handler-case
      (ecase (first effect)
        (:open-socket (open-launch-socket (broker-server broker) launch-id))
        (:close-socket (close-launch-socket (broker-server broker) launch-id))
        (:delete-files (delete-launch-files (broker-directory broker) launch-id)))
    (error (condition) (princ-to-string condition))))

(defun change-launch (broker launch-id make-input)
  "The one way to change a launch. MAKE-INPUT is called with the launch's state, under the state
lock and inside the transaction, and returns the input for DECIDE: what it reads there can not be
older than what another thread has applied. An error before the commit leaves this function, and
then nothing has changed. After it every effect is carried out, whatever the others do. Return
a list of (name . reason) for the effects that failed."
  (let ((effects (with-state-lock (broker)
                   (multiple-value-bind (facts memory effects)
                       (store-change broker launch-id make-input)
                     (setf (attachments broker launch-id) memory)
                     (dolist (fact facts)
                       (log-line broker (fact-line fact)))
                     effects))))
    (loop for effect in effects
          for reason = (carry-out broker launch-id effect)
          when reason
            collect (cons (first effect) reason))))

;;; The check. NOTE is a function of a key and a text, for a problem that may last.

(defun note-bad-file (note bad-file)
  (funcall note
           (list :file (bad-file-path bad-file)
                 (bad-file-inode bad-file) (bad-file-modified bad-file))
           (format nil "bad file ~A: ~A" (bad-file-path bad-file) (bad-file-reason bad-file))))

(defun note-launch (note kind launch reason)
  "LAUNCH is the text of its ID."
  (funcall note (list kind launch) (format nil "~A: ~(~A~) failed: ~A" launch kind reason)))

(defun conclusion (state registration)
  "The values of CONCLUDE, now, about the process of PROCESS-TO-CHECK and no other. The pid that is
observed is that process's own."
  (let ((process (process-to-check state registration)))
    (if process
        (conclude process (observe (process-identity-pid process)))
        :unknown)))

(defun read-check (directory launch-id state note)
  "The input of a check: what the launch's file and its process say now."
  (multiple-value-bind (registration bad-file) (read-registration directory launch-id)
    (let ((bad-file (if (names-another-process-p state registration)
                        (reject-registration directory launch-id
                                             "it names another process than the stored one")
                        bad-file)))
      (when bad-file
        (note-bad-file note bad-file)))
    (multiple-value-call #'make-check registration (conclusion state registration))))

(defun check-launch (broker launch-id note)
  "A failure of this launch alone is noted. Without the store no launch can be checked, so then the
error goes on."
  (let ((launch (launch-id-text launch-id)))
    (handler-case
        (loop for (effect . reason)
                in (change-launch broker launch-id
                                  (lambda (state)
                                    (read-check (broker-directory broker) launch-id state note)))
              do (note-launch note effect launch reason))
      (error (condition)
        (unless (with-state-lock (broker) (usable-p (broker-store broker)))
          (error condition))
        (note-launch note :check launch condition)))))

(defun live-launch-ids (broker note)
  (loop for text in (with-state-lock (broker)
                      (with-store-transaction ((broker-store broker))
                        (live-launches)))
        for (launch-id reason) = (multiple-value-list
                                  (parse-launch-id text (broker-directory broker)))
        if launch-id
          collect launch-id
        else
          do (note-launch note :check text reason)))

(defun registered-launch-ids (broker note)
  "None when the directory cannot be read. That says nothing about any launch."
  (handler-case (registered-launches (broker-directory broker))
    (error (condition)
      (funcall note '(:registrations)
               (format nil "the registrations cannot be listed: ~A" condition))
      '())
    (:no-error (launch-ids bad-files)
      (dolist (bad-file bad-files)
        (note-bad-file note bad-file))
      launch-ids)))

(defun check-launches (broker)
  "Check each launch that is live or has a registration file. Only one thread may do this, again
and again: it alone opens and closes the launches' sockets. A problem is logged when the last
check did not find it, so one that lasts is logged once, and again after it was repaired. An error
leaves this function when the store can no longer be used."
  (let ((problems (make-table)))
    (flet ((note (key text)
             (unless (or (gethash key problems) (gethash key (broker-problems broker)))
               (log-line broker text))
             (setf (gethash key problems) t)))
      (dolist (launch-id (remove-duplicates (append (live-launch-ids broker #'note)
                                                    (registered-launch-ids broker #'note))
                                            :key #'launch-id-text :test #'string=))
        (check-launch broker launch-id #'note)))
    (setf (broker-problems broker) problems)
    nil))

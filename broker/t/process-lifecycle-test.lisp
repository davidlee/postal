(in-package #:postal-broker/tests)
(in-suite :program)

;;;; The broker as a program: its start, its failures and its stop.

(defmacro with-place ((directory database) &body body)
  "Evaluate BODY with a runtime directory and an empty database for a broker."
  `(with-runtime-directory (,directory)
     (with-empty-database (,database)
       ,@body)))

;;; The start

(defun recorded-in (database)
  "The migrations that DATABASE has recorded, or :NONE when it has no table for them."
  (with-connection (database)
    (if (pomo:table-exists-p "schema_migrations")
        (recorded-migrations)
        :none)))

(test a-second-broker-on-the-directory-exits
  (with-place (directory database)
    (with-empty-database (other-database)
      (with-started-broker (first directory database)
        (with-broker-process (second directory other-database)
          (is (await-log second "fails: Another broker uses this runtime directory"))
          (is (eql 1 (await-exit second))))
        (is (eq :none (recorded-in other-database)))
        (is (sb-ext:process-alive-p first))))))

(test a-second-broker-on-the-database-exits-before-migrating
  (with-temporary-directory (parent)   ; the brokers create what is in it
    (with-empty-database (database)
      (with-started-broker (first (path parent "first") database)
        (is (consp (recorded-in database)) "the first has migrated")
        (with-connection (database)
          (pomo:execute "delete from schema_migrations"))
        (with-broker-process (second (path parent "second") database)
          (is (await-log second "fails: Another broker uses this database"))
          (is (eql 1 (await-exit second))))
        (is (null (recorded-in database)))
        (is (sb-ext:process-alive-p first))))))

(test sigterm-during-the-start-ends-it
  (with-place (directory database)
    (with-uncommitted (database "create table schema_migrations (number integer primary key)")
      (with-broker-process (broker directory database)
        (await-database-lock database)
        (send-signal broker)
        (is (eql 0 (await-exit broker)))))
    (is (atom (recorded-in database)) "no migration, but perhaps the empty table")))

(defun getenv-of (&rest variables)
  (lambda (name) (second (assoc name variables :test #'string=))))

(test the-settings-come-from-the-environment
  (is (= 1 (postal-broker/main::check-interval (getenv-of))))
  (is (= 1/4 (postal-broker/main::check-interval (getenv-of '("POSTAL_CHECK_INTERVAL_MS" "250")))))
  (dolist (value (list "0" "-5" "1.5" "10ms" " " (string (code-char #x0663)))) ; an Arabic 3
    (signals error (postal-broker/main::check-interval (getenv-of (list "POSTAL_CHECK_INTERVAL_MS" value)))))
  (let ((needed '(("PGHOST" "/run/x") ("PGUSER" "u") ("PGDATABASE" "d"))))
    (is (equal '(:socket-directory "/run/x" :port 5432 :user "u" :database "d")
               (postal-broker/main::database (apply #'getenv-of needed))))
    (is (= 6000 (getf (postal-broker/main::database (apply #'getenv-of '("PGPORT" "6000") needed)) :port)))
    (dolist (variable needed)
      (signals error (postal-broker/main::database (apply #'getenv-of (remove variable needed))))
      (signals error (postal-broker/main::database (apply #'getenv-of (list (first variable) "") needed))))))

(test notify-command-reads-POSTAL_NOTIFY-itself
  (is (equal "/run/current-system/sw/bin/notify-send" (notify-command (getenv-of))))
  (is (equal "/abs/x" (notify-command (getenv-of '("POSTAL_NOTIFY" "/abs/x")))))
  (is (equal "/x" (notify-command (getenv-of '("POSTAL_NOTIFY" " /x ")))))
  (is (null (notify-command (getenv-of '("POSTAL_NOTIFY" "")))))
  (let ((condition (handler-case
                       (progn (notify-command (getenv-of '("POSTAL_NOTIFY" "notify-send")))
                              nil)
                     (error (condition) condition))))
    (is (typep condition 'error))
    (is (search "POSTAL_NOTIFY" (condition-text condition)))
    (is (search "notify-send" (condition-text condition)))))

(test a-blank-POSTAL_NOTIFY-is-logged-off-once
  (with-place (directory database)
    (with-broker-process (broker directory database)
      (let ((lines '()))
        (labels ((read-until (text)
                   (within (5)
                     (loop for line = (read-line (sb-ext:process-error broker) nil)
                           while line
                           do (push line lines)
                              (when (search text line)
                                (return line))
                           finally (error "The log ended without ~S." text)))))
          (read-until "notifications are off")
          (read-until "the broker has started")
          (send-signal broker)
          (is (eql 0 (await-exit broker)))
          (loop for line = (read-line (sb-ext:process-error broker) nil)
                while line
                do (push line lines))
          (is (= 1 (count-if (lambda (line)
                               (search "notifications are off" line))
                             lines))))))))

(test broker-environment-passes-POSTAL_NOTIFY-blank-by-default
  (flet ((notify-env (environment)
           (remove-if-not (lambda (variable)
                            (eql 0 (search "POSTAL_NOTIFY=" variable)))
                          environment)))
    (let ((directory "/tmp/postal-test")
          (database "postal_test_x"))
      (is (equal '("POSTAL_NOTIFY=")
                 (notify-env (broker-environment directory database 100))))
      (is (equal '("POSTAL_NOTIFY=/x/rec")
                 (notify-env (broker-environment directory database 100
                                                  :notify "/x/rec")))))))

(test the-arguments-reach-the-broker
  (with-place (directory database)
    (let ((seen '()))
      (call-with-wrapper 'postal-broker/main::check-until-stopped
                         (lambda (check broker interval)
                           (declare (ignore check))
                           (setf seen (list broker interval)))
                         (lambda ()
                           (run-broker directory (connection-arguments database) (constantly nil)
                                       :interval 7 :limits '(:hello-limit 8 :answer-limit 9))))
      (destructuring-bind (broker interval) seen
        (is (= 7 interval))
        (is (equal '(8 9) (limits (server broker))))
        (close-store (postal-broker/broker::broker-store broker))))))

;;; Failures

(test a-relative-POSTAL_NOTIFY-stops-the-broker-before-it-starts
  (with-place (directory database)
    (with-broker-process (broker directory database :notify "notify-send")
      (is (eql 1 (await-exit broker)))
      (let ((lines (loop for line = (read-line (sb-ext:process-error broker) nil)
                         while line
                         collect line)))
        (is (some (lambda (line) (search "POSTAL_NOTIFY" line)) lines))
        (is (some (lambda (line) (search "not an absolute path" line)) lines))
        (is (notany (lambda (line) (search "has started" line)) lines)))
      (is (eq :none (recorded-in database))))))

(test a-lost-database-ends-the-broker
  (with-place (directory database)
    (with-started-broker (broker directory database)
      (with-admin-connection ()
        (dolist (backend (backends database "true"))
          (end-backend backend)))
      (is (await-log broker "the broker fails: "))
      (is (eql 1 (await-exit broker))))))

(defun side-by-side (function items)
  "The values of FUNCTION for each of ITEMS, each from a thread of its own, or the text of an error."
  (mapcar (lambda (thread) (sb-thread:join-thread thread :timeout 30))
          (loop for item in items
                collect (sb-thread:make-thread (lambda (item)
                                                 (handler-case (funcall function item)
                                                   (error (condition) (condition-text condition))))
                                               :arguments (list item)))))

(defun failure-of-broker (form)
  "The exit code of a broker that evaluates FORM in place of its second check, and what it logs
about it."
  (with-place (directory database)
    (with-started-broker
        (broker directory database
                :forms (list "(define-condition no-error () ())"
                             "(define-condition silent (error) ()
                                (:report (lambda (condition stream) (error \"~A~A\" stream))))"
                             (format nil "(let ((calls 0))
                                            (sb-int:encapsulate
                                             'postal-broker/broker:check-launches 'test
                                             (lambda (check broker)
                                               (if (= 2 (incf calls)) ~A (funcall check broker)))))"
                                     form)))
      (list (await-exit broker)
            (read-line (sb-ext:process-error broker) nil)))))

(test a-stopped-check-ends-the-broker
  (is (equal '((1 "the broker fails: no more")
               (1 "the broker fails: SILENT, which cannot be printed")
               (1 "the broker fails: Condition COMMON-LISP-USER::NO-ERROR was signalled.")
               (1 "the broker fails: in a thread")
               (1 nil))
             (side-by-side #'failure-of-broker
                           '("(error \"no more\")" "(error 'silent)" "(error 'no-error)"
                             "(progn (sb-thread:make-thread (lambda () (error \"in a thread\")))
                                     (sleep 60))"
                             "(abort)")))))

(test the-checks-keep-their-interval
  (with-place (directory database)
    (with-broker-process (broker directory database
                          :interval 400
                          :forms '("(sb-int:encapsulate
                                     'postal-broker/broker:check-launches 'test
                                     (lambda (check broker)
                                       (postal-broker/main:write-log
                                        (format nil \"check ~D\" (get-internal-real-time)))
                                       (funcall check broker)))"))
      (flet ((time-of-check ()
               (parse-integer (subseq (await-log broker "check ") 6))))
        (let ((first (time-of-check)))
          (is (< 0.39 (/ (- (time-of-check) first) internal-time-units-per-second) 0.95)))))))

;;; The stop

(defun inode-of (path)
  (sb-posix:stat-ino (sb-posix:lstat path)))

(defun processor-time (process)
  "What PROCESS has used, in ticks."
  (let ((stat (stat-line (sb-ext:process-pid process))))
    (with-input-from-string (fields stat :start (+ 3 (position #\) stat :from-end t)))
      (loop repeat 10 do (read fields))
      (+ (read fields) (read fields)))))

(defun keep-parsing (broker client)
  "Send a line that takes many seconds to parse, and wait until a thread of BROKER is at it."
  (send-line client (format nil "[~A]" (make-string 1000000 :initial-element #\9)))
  (let ((before (processor-time broker)))
    (wait-until (lambda () (< (+ before 30) (processor-time broker))))))

(test sigterm-exits-cleanly-and-keeps-the-files
  (with-place (directory database)
    (let* ((id (register directory "a"))
           (inode (inode-of (launch-directory id directory))))
      (with-started-broker (broker directory database :interval 60000)
        (with-open-client (client (await-launch id directory))
          (with-client (parser (socket-path id directory))
            (is (greeted-p client))
            (keep-parsing broker parser)
            (send-signal broker)
            (is (await-log broker "the broker stops"))
            (is (eql 0 (await-exit broker 2)))
            (is (eq :end (receive client))))))
      (is (= 3 (length (remaining-files directory id))))
      (is (= inode (inode-of (launch-directory id directory))))
      (with-connection (database)
        (is (live-p id))))))

(test sigterm-kills-a-hanging-notifier
  (with-place (directory database)
    (with-temporary-directory (scratch)
      (let* ((script (make-recorder scratch :name "hang" :hang t))
             (pid-file (recorder-pid-file scratch "hang"))
             (id (register directory "a")))
        (with-started-broker (broker directory database
                              :interval 60000
                              :notify script)
          (with-open-client (client (await-launch id directory))
            (is (greeted-p client))
            (is (hash-table-p
                 (value-of (exchange client
                                     (request-line "send"
                                                   (list "to" "human"
                                                         "text" "notify me")))))))
          (let* ((pid (await-recorder-pid pid-file))
                 (proc (format nil "/proc/~D" pid)))
            (is (exists-p proc))
            (send-signal broker)
            (is (eql 0 (await-exit broker 2)))
            (is (not (exists-p proc))
                "the hung recorder is gone after the stop")))))))

(test sigterm-finishes-the-transaction
  (with-place (directory database)
    (let ((id (register directory "a")))
      (with-started-broker (broker directory database :interval 60000)
        (with-open-client (client (await-launch id directory))
          (is (greeted-p client))
          (with-locked-launches (database)
            (send-line client (report-line "c"))
            (await-database-lock database)
            (send-signal broker)
            (is (await-log broker "the broker stops"))
            (send-signal broker)
            (is (sb-ext:process-alive-p broker)))
          (is (search "\"result\"" (receive client)))
          (is (eq :end (receive client)))
          (is (eql 0 (await-exit broker)))))
      (with-connection (database)
        (is (equal "c" (column id :conversation)))))))

(test sigterm-finishes-the-check
  (with-place (directory database)
    (with-process (process "sleep" "60")
      (let ((ended (register directory "a" :pid (sb-ext:process-pid process)))
            (other (register directory "b")))
        (with-started-broker (broker directory database)
          (dolist (id (list ended other))
            (close-client (await-launch id directory)))
          (with-locked-launches (database)
            (end-process process)
            (await-database-lock database)
            (send-signal broker)
            (send-signal broker)
            (is (sb-ext:process-alive-p broker)))
          (is (await-log broker "launch-retired"))
          (is (await-log broker "the broker stops"))
          (is (eql 0 (await-exit broker))))
        (is (null (remaining-files directory ended)) "the retirement, not the stop, deletes them")
        (is (= 3 (length (remaining-files directory other))))
        (with-connection (database)
          (is (retired-p ended))
          (is (live-p other)))))))

(test a-check-that-fails-during-the-stop
  (with-place (directory database)
    (with-process (process "sleep" "60")
      (let ((id (register directory "a" :pid (sb-ext:process-pid process))))
        (with-started-broker (broker directory database)
          (close-client (await-launch id directory))
          (with-locked-launches (database)
            (end-process process)
            (end-backend (first (prog1 (await-database-lock database)
                                  (send-signal broker))))
            (is (await-log broker "the broker fails"))
            (is (eql 1 (await-exit broker)))))
        (is (= 3 (length (remaining-files directory id))))
        (with-connection (database)
          (is (live-p id)))))))

;;; The log

(defun call-with-full-pipe (work)
  "Call WORK with both ends, as streams, of a pipe that takes no more."
  (multiple-value-bind (reader writer) (sb-posix:pipe)
    (with-open-stream (reader (sb-sys:make-fd-stream reader :buffering :none))
      (with-open-stream (writer (sb-sys:make-fd-stream writer :output t :buffering :none))
        (loop while (sb-sys:wait-until-fd-usable (sb-sys:fd-stream-fd writer) :output 0 nil)
              do (write-line (make-string 4095 :initial-element #\x) writer))
        (funcall work reader writer)))))

(test the-log-never-waits
  (call-with-full-pipe
   (lambda (reader writer)
     (flet ((lines (last)
              "What the pipe holds, once LAST is written to it."
              (write-line last writer)
              (loop for line = (read-line reader)
                    unless (char= #\x (char line 0))
                      collect line
                    until (string= line last))))
       (let ((writer (sb-sys:fd-stream-fd writer)))
         (within (1/2)
           (write-log "lost" writer))
         (read-line reader)
         (write-log (format nil "two~%lines") writer))
       (is (equal '("two lines" "end") (lines "end")))
       (write-log (make-string 5000 :initial-element #\y) (sb-sys:fd-stream-fd writer))
       (is (equal '(4095 3) (mapcar #'length (lines "end"))))
       (close reader)
       (write-log "nobody reads this" (sb-sys:fd-stream-fd writer))))))

(test one-thread-at-a-time-writes-to-the-log
  (call-with-full-pipe
   (lambda (reader writer)
     (let ((page (make-array 4096 :element-type '(unsigned-byte 8)))) ; room for one line
       (sb-sys:with-pinned-objects (page)
         (sb-posix:read (sb-sys:fd-stream-fd reader) (sb-sys:vector-sap page) 4096)))
     (flet ((start (text)
              (sb-thread:make-thread #'write-log
                                     :arguments (list text (sb-sys:fd-stream-fd writer)))))
       (with-held-call (write 'postal-broker/main::write-octets :before t)
         (let ((first (start "first")))
           (await-held write)
           (let ((second (start (make-string 4095 :initial-element #\y))))
             (wait-until (lambda ()
                           (eq postal-broker/main::*log-lock*
                               (sb-thread::thread-waiting-for second))))
             (release write)
             (await-end first)
             (is (null (sb-thread:join-thread second :timeout 5)) "it finds no more room"))))))))

(test a-full-or-closed-log-holds-nothing-up
  (with-place (directory database)
    (call-with-full-pipe
     (lambda (reader writer)
       (let ((first (register directory "a")))
         (with-broker-process (broker directory database
                               :log writer
                               :forms '("(sb-int:encapsulate
                                          'postal-broker/broker:check-launches 'test
                                          (lambda (check broker)
                                            (warn \"this must not wait either\")
                                            (funcall check broker)))"))
           (close-client (await-launch first directory))
           (close reader)
           (close-client (await-launch (register directory "b") directory))
           (send-signal broker sb-posix:sigint)
           (is (eql 0 (await-exit broker)))))))))

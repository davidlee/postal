(in-package #:postal-broker/tests)
(in-suite :human)

;;;; Desktop notifications (VT-1). Every notifier here runs a recorder script in the test's own
;;;; temporary directory. The broker-process fixture passes POSTAL_NOTIFY= (blank), so no test
;;;; raises a real notification or runs /run/current-system/sw/bin/notify-send.

(defun make-notifier-log ()
  "A function that collects log lines, and the notes it fills."
  (let ((notes (make-notes)))
    (values (lambda (line) (note line notes)) notes)))

(defun notifier-log-lines (notes)
  (reverse (car notes)))

(defmacro with-notifier ((notifier program log &rest options) &body body)
  "Evaluate BODY with NOTIFIER, made from PROGRAM and LOG, stopped afterwards."
  `(let ((,notifier (make-notifier ,program ,log ,@options)))
     (unwind-protect (progn ,@body)
       (stop-notifier ,notifier))))

(test an-agents-letter-to-the-human-runs-the-notifier-with-the-exact-argv
  (with-broker (broker directory log)
    (declare (ignore log))
    (with-temporary-directory (scratch)
      (let* ((script (make-recorder scratch :name "rec"))
             (output (recorder-output scratch "rec"))
             (id (make-live broker directory "alice")))
        (with-notifier (notifier script (lambda (line) (declare (ignore line))))
          (setf (postal-broker/broker::broker-notifier broker) notifier)
          (with-client (client (socket-path id directory))
            (is (greeted-p client))
            (let* ((answer (exchange client
                                     (request-line "send"
                                                   (list "to" "human" "text" "hello"))))
                   (value (value-of answer))
                   (delivery (get-field value "delivery")))
              (is (hash-table-p value) "the send to the human is accepted: ~S" (plain answer))
              (is (stringp delivery))
              (let ((calls (await-recorder output)))
                (is (equal (list (list "-u" "critical" "-a" "postal" "--"
                                       "postal: alice (postal)"
                                       (format nil "d:~A hello"
                                               (subseq delivery 0 8))))
                           calls))))))))))

(test a-stranded-letter-notice-runs-the-notifier-with-the-exact-argv
  (with-broker (broker directory log)
    (with-temporary-directory (scratch)
      (with-process (process "sleep" "60")
        (let* ((script (make-recorder scratch :name "rec"))
               (output (recorder-output scratch "rec"))
               (id (make-live broker directory "alice"
                              :pid (sb-ext:process-pid process))))
          (with-notifier (notifier script (lambda (line) (declare (ignore line))))
            (setf (postal-broker/broker::broker-notifier broker) notifier)
            (let ((message-id nil) (notice-delivery nil))
              (with-owner-client (human :human directory)
                (let* ((answer (exchange human
                                         (request-line "send"
                                                       (list "to" (launch-id-text id)
                                                             "text" "please look"))))
                       (value (value-of answer)))
                  (is (hash-table-p value) "the human's send is accepted: ~S" (plain answer))
                  (setf message-id (get-field value "message"))))
              (end-process process)
              (check broker log)
              (with-owner-client (human :human directory)
                (let* ((entries (items-of (get-field (value-of (ask human "inbox"))
                                                     "deliveries")))
                       (notice (find "stranded-notice" entries
                                     :key (lambda (entry) (get-field entry "kind"))
                                     :test #'string=)))
                  (is (hash-table-p notice) "the human sees the stranded notice: ~S" entries)
                  (setf notice-delivery (get-field notice "delivery"))))
              (let* ((body (format nil "d:~A your message m:~A was not acknowledged"
                                   (subseq notice-delivery 0 8)
                                   (subseq message-id 0 8)))
                     (calls (await-recorder output)))
                (is (equal (list (list "-u" "critical" "-a" "postal" "--"
                                       "postal: alice retired (postal)"
                                       body))
                           calls))))))))))

(test a-hung-notifier-is-killed-at-the-run-limit-and-the-next-entry-runs
  (with-temporary-directory (scratch)
    (let* ((script (make-recorder scratch :name "hang" :hang-first-only t))
           (output (recorder-output scratch "hang"))
           (pid-file (recorder-pid-file scratch "hang")))
      (multiple-value-bind (log notes) (make-notifier-log)
        (with-notifier (notifier script log :run-limit 0.3 :join-limit 1)
          (notify notifier "first title" "first body"
                  "aaaaaaaa-1111-4111-8111-111111111111")
          (notify notifier "second title" "second body"
                  "bbbbbbbb-2222-4222-8222-222222222222")
          (let ((pid (await-recorder-pid pid-file)))
            (is (exists-p (format nil "/proc/~D" pid)))
            (let ((calls (await-recorder output 2)))
              (is (= 2 (length calls)))
              (is (equal '("-u" "critical" "-a" "postal" "--"
                           "second title" "second body")
                         (second calls))))
            (wait-until (lambda ()
                          (not (exists-p (format nil "/proc/~D" pid)))) 2))
          (let ((lines (notifier-log-lines notes)))
            (is (= 1 (length lines)) "only the kill is logged: ~S" lines)
            (is (search "d:aaaaaaaa" (first lines)))
            (is (search "killed" (first lines)))
            (dolist (line lines)
              (is (not (search "first title" line)))
              (is (not (search "first body" line)))
              (is (not (search "second title" line)))
              (is (not (search "second body" line))))))))))

(test the-notifier-runs-queued-entries-in-order
  (with-temporary-directory (scratch)
    (let* ((script (make-recorder scratch :name "hang" :hang-first-only t))
           (output (recorder-output scratch "hang"))
           (pid-file (recorder-pid-file scratch "hang")))
      (multiple-value-bind (log notes) (make-notifier-log)
        (declare (ignore notes))
        (with-notifier (notifier script log :run-limit 0.3 :join-limit 1)
          (notify notifier "first title" "first body"
                  "aaaaaaaa-1111-4111-8111-111111111111")
          (await-recorder-pid pid-file)
          (notify notifier "second title" "second body"
                  "bbbbbbbb-2222-4222-8222-222222222222")
          (notify notifier "third title" "third body"
                  "cccccccc-3333-4333-8333-333333333333")
          (notify notifier "fourth title" "fourth body"
                  "dddddddd-4444-4444-8444-444444444444")
          (let ((calls (await-recorder output 4)))
            (is (= 4 (length calls)))
            (is (equal '("first title" "second title" "third title" "fourth title")
                       (mapcar (lambda (call) (nth 5 call)) calls)))
            (is (equal '("second title" "third title" "fourth title")
                       (mapcar (lambda (call) (nth 5 call)) (rest calls))))))))))

(test a-full-queue-drops-and-logs-one-line-while-the-mail-is-committed
  (with-broker (broker directory log)
    (with-temporary-directory (scratch)
      (let* ((script (make-recorder scratch :name "hang" :hang t))
             (pid-file (recorder-pid-file scratch "hang"))
             (id (make-live broker directory "alice")))
        (multiple-value-bind (notifier-log notes) (make-notifier-log)
          (with-notifier (notifier script notifier-log
                          :queue-limit 2 :run-limit 5 :join-limit 1)
            (setf (postal-broker/broker::broker-notifier broker) notifier)
            (with-client (client (socket-path id directory))
              (is (greeted-p client))
              (is (hash-table-p (value-of
                                 (exchange client
                                           (request-line "send"
                                                         (list "to" "human"
                                                               "text" "mail body one"))))))
              (await-recorder-pid pid-file)
              (dolist (text '("mail body two" "mail body three" "mail body four"))
                (let ((answer (exchange client
                                        (request-line "send"
                                                      (list "to" "human" "text" text)))))
                  (is (hash-table-p (value-of answer))
                      "the mail is committed: ~S" (plain answer))))
              (with-owner-client (human :human directory)
                (let* ((entries (items-of (get-field (value-of (ask human "inbox"))
                                                     "deliveries")))
                       (texts (mapcar (lambda (entry) (get-field entry "text"))
                                      entries)))
                  (dolist (text '("mail body one" "mail body two"
                                  "mail body three" "mail body four"))
                    (is (member text texts :test #'string=)
                        "~A reached the human's inbox" text))))
              (let ((line (wait-until
                           (lambda ()
                             (find-if (lambda (line) (search "dropped" line))
                                      (notifier-log-lines notes)))
                           2)))
                (is (search "d:" line))
                (is (search "queue is full" line))
                (is (= 1 (length (remove-if-not
                                   (lambda (line) (search "dropped" line))
                                   (notifier-log-lines notes)))))
                (dolist (line (notifier-log-lines notes))
                  (is (not (search "postal: alice (postal)" line)))
                  (dolist (body '("mail body one" "mail body two"
                                  "mail body three" "mail body four"))
                    (is (not (search body line)))))))))))))

(test a-notifier-that-exits-non-zero-logs-one-line-without-the-mail
  (with-temporary-directory (scratch)
    (let* ((script (make-recorder scratch :name "fail" :exit-code 3))
           (output (recorder-output scratch "fail")))
      (multiple-value-bind (log notes) (make-notifier-log)
        (with-notifier (notifier script log :run-limit 2 :join-limit 1)
          (notify notifier "private title" "private body"
                  "deadbeef-1111-4111-8111-111111111111")
          (let ((line (wait-until (lambda ()
                                    (first (notifier-log-lines notes))) 2)))
            (is (search "d:deadbeef" line))
            (is (search "failed" line))
            (is (search "exit status 3" line))
            (is (= 1 (length (notifier-log-lines notes))))
            (is (not (search "private title" line)))
            (is (not (search "private body" line))))
          (is (equal '("-u" "critical" "-a" "postal" "--"
                       "private title" "private body")
                     (first (await-recorder output)))))))))

(test a-notifier-child-killed-by-a-signal-logs-the-signal
  (with-temporary-directory (scratch)
    (let ((script (recorder-path scratch "sig" "")))
      (write-file script (format nil "#!/bin/sh~%kill -TERM $$~%"))
      (sb-posix:chmod script #o755)
      (multiple-value-bind (log notes) (make-notifier-log)
        (with-notifier (notifier script log :run-limit 2 :join-limit 1)
          (notify notifier "private title" "private body"
                  "f00dcafe-1111-4111-8111-111111111111")
          (let ((line (wait-until (lambda ()
                                    (first (notifier-log-lines notes))) 2)))
            (is (search "d:f00dcafe" line))
            (is (search "killed by signal 15" line))
            (is (not (search "exit status" line)))
            (is (= 1 (length (notifier-log-lines notes))))))))))

(test a-notifier-program-that-cannot-start-logs-one-line
  (with-temporary-directory (scratch)
    (let ((program (recorder-path scratch "missing" "")))
      (multiple-value-bind (log notes) (make-notifier-log)
        (with-notifier (notifier program log :run-limit 2 :join-limit 1)
          (notify notifier "private title" "private body"
                  "cafebabe-1111-4111-8111-111111111111")
          (let ((line (wait-until (lambda ()
                                    (first (notifier-log-lines notes))) 2)))
            (is (search "d:cafebabe" line))
            (is (search "failed" line))
            (is (not (search "private title" line)))
            (is (not (search "private body" line)))))))))

(test a-nil-notifier-slot-runs-nothing
  (with-broker (broker directory log)
    (is (null (postal-broker/broker::broker-notifier broker)))
    (let ((id (make-live broker directory "alice")))
      (with-client (client (socket-path id directory))
        (is (greeted-p client))
        (let ((answer (exchange client
                                (request-line "send"
                                              (list "to" "human" "text" "hello")))))
          (is (hash-table-p (value-of answer))))))
    (is (null (threads-of "" "notifier")))
    (is (notany (lambda (line) (search "notification" line))
                (reverse (car log))))))

(test stop-notifier-kills-a-hung-child-with-SIGKILL
  ;; SIGKILL: stopping the notifier must kill the child and reap it, not leave it running.
  (with-temporary-directory (scratch)
    (let* ((script (make-recorder scratch :name "hang" :hang t))
           (pid-file (recorder-pid-file scratch "hang")))
      (multiple-value-bind (log notes) (make-notifier-log)
        (declare (ignore notes))
        (with-notifier (notifier script log :run-limit 30 :join-limit 1)
          (notify notifier "title" "body" "dddddddd-1111-4111-8111-111111111111")
          (let* ((pid (await-recorder-pid pid-file))
                 (proc (format nil "/proc/~D" pid)))
            (is (exists-p proc))
            (stop-notifier notifier)
            (wait-until (lambda () (not (exists-p proc))) 2)
            (is (not (exists-p proc)) "the child is gone after the stop")
            (wait-until (lambda () (null (threads-of "" "notifier"))) 2)
            (is (null (threads-of "" "notifier")))))))))

(test stop-notifier-kills-a-hung-childs-process-group
  (with-temporary-directory (scratch)
    (let* ((script (recorder-path scratch "tree" ""))
           (child-file (recorder-path scratch "tree" ".child"))
           (leader-file (recorder-pid-file scratch "tree")))
      (write-file
       script
       (format nil "#!/bin/sh~%sleep 30 &~%echo $! > '~A'~%echo $$ > '~A'~%trap '' TERM~%exec sleep 30~%"
               child-file leader-file))
      (sb-posix:chmod script #o755)
      (multiple-value-bind (log notes) (make-notifier-log)
        (declare (ignore notes))
        (with-notifier (notifier script log :run-limit 30 :join-limit 1)
          (notify notifier "title" "body" "ffffffff-1111-4111-8111-111111111111")
          (let ((leader (await-recorder-pid leader-file))
                (child (await-recorder-pid child-file)))
            (is (exists-p (format nil "/proc/~D" leader)))
            (is (exists-p (format nil "/proc/~D" child)))
            (stop-notifier notifier)
            (wait-until (lambda ()
                          (and (not (exists-p (format nil "/proc/~D" leader)))
                               (not (exists-p (format nil "/proc/~D" child)))))
                        2)
            (is (not (exists-p (format nil "/proc/~D" leader))))
            (is (not (exists-p (format nil "/proc/~D" child))))))))))

(test notify-after-stop-does-not-queue-or-log
  (with-temporary-directory (scratch)
    (let* ((script (make-recorder scratch :name "rec"))
           (output (recorder-output scratch "rec")))
      (multiple-value-bind (log notes) (make-notifier-log)
        (let ((notifier (make-notifier script log :run-limit 2 :join-limit 1)))
          (stop-notifier notifier)
          (notify notifier "title" "body"
                  "99999999-1111-4111-8111-111111111111")
          (is (null (postal-broker/notifier::notifier-queue notifier)))
          (is (null (notifier-log-lines notes)))
          (is (not (exists-p output))))))))

(test stop-notifier-logs-and-returns-when-the-thread-will-not-join-in-time
  (with-temporary-directory (scratch)
    (let* ((script (make-recorder scratch :name "rec"))
           (release (sb-thread:make-semaphore))
           (started (sb-thread:make-semaphore)))
      (multiple-value-bind (log notes) (make-notifier-log)
        (with-notifier (notifier script log :run-limit 2 :join-limit 0.05)
          (call-with-wrapper
              'sb-ext:run-program
              (lambda (run-program program arguments &rest options)
                (let ((process (apply run-program program arguments options)))
                  (when (equal program script)
                    (sb-thread:signal-semaphore started)
                    (await-semaphore release))
                  process))
            (lambda ()
              (unwind-protect
                   (progn
                     (notify notifier "title" "body"
                             "eeeeeeee-1111-4111-8111-111111111111")
                     (await-semaphore started)
                     (let ((start (get-internal-real-time)))
                       (stop-notifier notifier)
                       (let ((elapsed (/ (- (get-internal-real-time) start)
                                         internal-time-units-per-second)))
                         (is (< elapsed 1)
                             "stop returns within its join limit: ~A s" elapsed)))
                     (let ((lines (notifier-log-lines notes)))
                       (is (= 1 (length (remove-if-not
                                         (lambda (line)
                                           (search "did not stop within" line))
                                         lines)))
                           "the join timeout is logged once: ~S" lines)
                       (dolist (line lines)
                         (is (not (search "title" line)))
                         (is (not (search "body" line))))))
                (sb-thread:signal-semaphore release)
                (wait-until (lambda () (null (threads-of "" "notifier"))) 2)))))))))

(test a-new-broker-does-not-replay-mail-to-the-human
  (with-broker (broker directory log)
    (declare (ignore log))
    (let ((id (make-live broker directory "alice")))
      (with-client (client (socket-path id directory))
        (is (greeted-p client))
        (is (hash-table-p (value-of
                           (exchange client
                                     (request-line "send"
                                                   (list "to" "human"
                                                         "text" "before the next broker"))))))))
    (call-with-next-broker broker directory
      (lambda (next)
        (with-temporary-directory (scratch)
          (let* ((script (make-recorder scratch :name "rec"))
                 (output (recorder-output scratch "rec")))
            (multiple-value-bind (log notes) (make-notifier-log)
              (with-notifier (notifier script log :run-limit 2 :join-limit 1)
                (setf (postal-broker/broker::broker-notifier next) notifier)
                (check-launches next)
                (notify notifier "sentinel title" "sentinel body"
                        "11111111-1111-4111-8111-111111111111")
                (let ((calls (await-recorder output)))
                  (is (= 1 (length calls)) "only the sentinel runs: ~S" calls)
                  (is (equal '("-u" "critical" "-a" "postal" "--"
                               "sentinel title" "sentinel body")
                             (first calls))))
                (is (null (notifier-log-lines notes)))))))))))

(test the-notifier-bounds-are-the-defaults
  (is (= 100 +queue-limit+))
  (is (= 5 +run-limit+))
  (is (= 0.05 +poll-interval+))
  (is (= 2 +join-limit+)))

(in-package #:postal-broker/tests)
(in-suite :human)

(test a-launch-connection-keeps-its-role-and-cap-is-wrong-socket
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a")))
      (with-clients (clients 2 (socket-path id directory))
        (destructuring-bind (adapter hook) clients
          (is (greeted-p adapter))
          (let ((line (request-line "cap" (list "launch" "a" "set" 10))))
            (is (refusal-p (exchange adapter line) "wrong-socket" (line-id line))))
          (is (accepted-p adapter (request-line "inbox" '())))
          (is (greeted-p hook :role "hook"))
          (let ((line (request-line "queues" '())))
            (is (refusal-p (exchange hook line) "wrong-socket" (line-id line))))
          (is (accepted-p hook (request-line "inbox" '()))))))))

(test a-human-hello-on-a-launch-socket-leaves-the-connection-ungreeted
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a"))
          (hello-id (next-request-id)))
      (with-client (client (socket-path id directory))
        (let ((line (format nil "{\"type\":\"hello\",\"id\":~S,\"version\":1,\"role\":\"human\"}"
                            hello-id)))
          (is (refusal-p (exchange client line) "bad-message" hello-id)))
        (let ((line (request-line "inbox" '())))
          (is (refusal-p (exchange client line) "hello-required" (line-id line))))))))

(test a-broker-without-a-notifier-answers-mail-to-human-and-keeps-the-connection
  (with-broker (broker directory log)
    (is (null (postal-broker/broker::broker-notifier broker)))
    (let ((id (make-live broker directory "a")))
      (with-client (client (socket-path id directory))
        (is (greeted-p client))
        (is (accepted-p client (request-line "send" (list "to" "human"
                                                          "text" "hello human"))))
        (is (accepted-p client (request-line "inbox" '())))))))

(test the-human-and-admin-sockets-sit-at-the-runtime-directory-top
  (with-broker (broker directory log)
    (let ((server (server broker)))
      (dolist (entry '(("human.sock" :human) ("admin.sock" :admin)))
        (destructuring-bind (name owner) entry
          (let ((socket-file (path directory name)))
            (is (null (open-launch-socket server owner)))
            (is (socket-open-p server owner))
            (is (exists-p socket-file))
            (is (= #o600 (mode socket-file)))
            (is (null (close-launch-socket server owner)))
            (is (not (socket-open-p server owner)))
            (is (exists-p socket-file) "close leaves the socket file"))))
      (dolist (entry '((:human "human.sock") (:admin "admin.sock")))
        (destructuring-bind (owner name) entry
          (multiple-value-bind (place-directory place-name)
              (socket-place owner directory)
            (is (equal directory place-directory))
            (is (string= name place-name)))))
      (let ((id (parse-launch-id "a@1-2" directory)))
        (multiple-value-bind (place-directory place-name)
            (socket-place id directory)
          (is (equal (launch-directory id directory) place-directory))
          (is (string= "postal.sock" place-name)))))))

;;;; VT-1 (EX-1): the two sockets are opened, retried, reopened and closed with their files left.

(test a-check-opens-the-human-and-admin-sockets-at-the-runtime-top
  (with-broker (broker directory log)
    (is (null (check broker log)))
    (let ((server (server broker)))
      (dolist (entry '(("human.sock" :human) ("admin.sock" :admin)))
        (destructuring-bind (name owner) entry
          (is (socket-open-p server owner) "~A is not open" name)
          (is (member owner (listener-owners server)) "~A is not a listener" name)
          (let ((socket-file (path directory name)))
            (is (exists-p socket-file) "~A is missing" name)
            (is (= #o600 (mode socket-file)) "~A has another mode" name)))))))

(test a-failed-human-socket-open-is-logged-once-and-retried
  (with-broker (broker directory log)
    (let* ((obstacle (path directory "human.sock"))
           (kept (path obstacle "keep")))
      (sb-posix:mkdir obstacle #o700)
      (write-file kept)
      (unwind-protect
           (progn
             (let ((lines (check broker log)))
               (is (= 1 (length lines)) "the failed open is logged once: ~S" lines)
               (is (logged-p (first lines) "human" "open-socket")))
             (is (not (socket-open-p (server broker) :human)))
             (is (socket-open-p (server broker) :admin))
             (is (null (check broker log)) "the lasting problem is not logged again")
             (sb-posix:unlink kept)
             (sb-posix:rmdir obstacle)
             (is (null (check broker log)) "the next check opens it and logs nothing")
             (is (socket-open-p (server broker) :human))
             (is (= #o600 (mode obstacle))))
        (when (exists-p kept)
          (sb-posix:unlink kept))
        (when (exists-p obstacle)
          (ignore-errors (sb-posix:rmdir obstacle)))))))

(test a-human-listener-that-stopped-accepting-is-opened-again
  (with-broker (broker directory log)
    (let ((server (server broker)))
      (check broker log)
      (is (socket-open-p server :human))
      (when (socket-open-p server :human)
        (setf (car log) '())
        (sb-bsd-sockets:socket-shutdown
         (postal-broker/socket-server::listener-socket (launch-socket server :human))
         :direction :io)
        (wait-until (lambda () (car log)))
        (is (logged-p (first (car log)) "human" "no longer accepts"))
        (is (not (socket-open-p server :human)))
        (is (socket-open-p server :admin))
        (is (null (check broker log)))
        (is (socket-open-p server :human))
        (let ((socket-file (path directory "human.sock")))
          (is (exists-p socket-file))
          (is (= #o600 (mode socket-file))))))))

(test stop-broker-closes-both-new-sockets-and-leaves-their-files
  (with-broker (broker directory log)
    (let ((server (server broker)))
      (check broker log)
      (is (socket-open-p server :human))
      (is (socket-open-p server :admin))
      (stop-broker broker)
      (is (not (socket-open-p server :human)))
      (is (not (socket-open-p server :admin)))
      (is (exists-p (path directory "human.sock")))
      (is (exists-p (path directory "admin.sock"))))))

(test a-broker-with-a-check-leaves-no-listener-thread-behind
  (with-broker (broker directory log)
    (let ((server (server broker)))
      (check broker log)
      (is (socket-open-p server :human))
      (is (socket-open-p server :admin))))
  (is (null (threads-of "" "accept")))
  (is (null (threads-of "" "connection"))))

(test the-next-broker-leaves-no-listener-thread-behind
  (let ((after-next nil))
    (with-broker (broker directory log)
      (check broker log)
      (call-with-next-broker broker directory
        (lambda (next)
          (is (socket-open-p (server next) :human))
          (is (socket-open-p (server next) :admin))))
      (setf after-next (threads-of "" "accept")))
    (is (null after-next) "no listener thread after the next broker")
    (is (null (threads-of "" "accept")))
    (is (null (threads-of "" "connection")))))

;;;; VT-2 (EX-2): hellos, owners, and wrong-socket.

(test human-and-admin-hellos-answer-with-their-owner-and-write-no-row
  (with-broker (broker directory log)
    (check broker log)
    (flet ((row-count ()
             (+ (pomo:query "select count(*) from launches" :single)
                (pomo:query "select count(*) from requests" :single))))
      (let ((before (row-count)))
        (with-client (client (owner-socket-path :human directory))
          (let* ((id (next-request-id))
                 (answer (exchange client (owner-hello-line :human :id id)))
                 (value (value-of answer)))
            (is (hash-table-p value) "~S" (plain answer))
            (is (equal "human" (get-field value "owner")))
            (is (equal '("owner") (keys-of value)))))
        (with-client (client (owner-socket-path :admin directory))
          (let* ((id (next-request-id))
                 (answer (exchange client (owner-hello-line :admin :id id)))
                 (value (value-of answer)))
            (is (hash-table-p value) "~S" (plain answer))
            (is (equal "admin" (get-field value "owner")))
            (is (equal '("owner") (keys-of value)))))
        (is (= before (row-count)) "a hello writes no launch or request row")))))

(test a-second-hello-on-a-human-or-admin-socket-is-bad-message
  (with-broker (broker directory log)
    (check broker log)
    (dolist (owner '(:human :admin))
      (with-client (client (owner-socket-path owner directory))
        (is (owner-greeted-p client owner))
        (let ((line (owner-hello-line owner)))
          (is (refusal-p (exchange client line) "bad-message" (line-id line))))))))

(test a-launch-hello-still-answers-with-the-launch
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a")))
      (with-client (client (socket-path id directory))
        (let* ((answer (exchange client (hello-line)))
               (value (value-of answer)))
          (is (hash-table-p value) "~S" (plain answer))
          (is (equal (launch-id-text id) (get-field value "launch"))))))))

(test an-adapter-hello-on-the-human-socket-is-refused-before-greeting
  (with-broker (broker directory log)
    (check broker log)
    (with-client (client (owner-socket-path :human directory))
      (let* ((id (next-request-id))
             (answer (exchange client (hello-line :id id))))
        (is (refusal-p answer "bad-message" id)))
      (let ((line (request-line "inbox" '())))
        (is (refusal-p (exchange client line) "hello-required" (line-id line)))))))

(test a-launch-request-on-the-human-socket-is-wrong-socket-and-keeps-the-connection
  (with-broker (broker directory log)
    (check broker log)
    (with-owner-client (human :human directory)
      (let ((line (request-line "report-turn"
                                (list "conversation" "c" "turn" "t"))))
        (is (refusal-p (exchange human line) "wrong-socket" (line-id line))))
      (is (accepted-p human (request-line "inbox" '()))
          "the next request on the connection is answered"))))

(test a-launch-request-on-the-admin-socket-is-wrong-socket
  (with-broker (broker directory log)
    (check broker log)
    (with-owner-client (admin :admin directory)
      (let ((line (request-line "inbox" '())))
        (is (refusal-p (exchange admin line) "wrong-socket" (line-id line))))
      (let ((line (request-line "inbox" '())))
        (let ((answer (exchange admin line)))
          (is (hash-table-p answer) "the next request gets a protocol answer: ~S" answer)
          (is (refusal-p answer "wrong-socket" (line-id line))))))))

(test queues-is-answered-and-cap-is-wrong-socket-on-the-human-socket
  (with-broker (broker directory log)
    (check broker log)
    (with-owner-client (human :human directory)
      (let* ((answer (exchange human (request-line "queues" '())))
             (value (value-of answer)))
        (is (hash-table-p value) "queues is answered with a result: ~S" (plain answer))
        (is (equal '("deliveries" "more" "queues" "stranded" "strandings")
                   (keys-of value))))
      (let ((line (request-line "cap" (list "launch" "a"))))
        (is (refusal-p (exchange human line) "wrong-socket" (line-id line))))
      (is (accepted-p human (request-line "inbox" '()))
          "the following inbox on the same connection is answered"))))

;;;; VT-3 (EX-4): names with more than one live holder.

(test a-human-send-by-a-name-with-two-live-holders-is-ambiguous-then-resolves
  ;; VT-3 (EX-4): this fails against a shell that resolves with read-name-holder (limit 1),
  ;; which silently picks one of the two live launches.
  (with-broker (broker directory log)
    (with-ending-launches (broker directory end
                           (twin-postal "twin" :project "postal")
                           (twin-other "twin" :project "other"))
      (with-owner-client (human :human directory)
        (let* ((line (request-line "send" (list "to" "twin" "text" "hello twin")))
               (message (check-refusal human line "ambiguous-name")))
          (is (search (launch-id-text twin-postal) message)
              "the message names the first holder")
          (is (search (launch-id-text twin-other) message)
              "the message names the second holder")
          (is (equal '(0 0 0 0 0 0) (mailbox-counts)) "no message is stored"))
        (retire broker end twin-postal)
        (let* ((answer (exchange human
                                 (request-line "send" (list "to" "twin"
                                                            "text" "to the other"))))
               (value (value-of answer))
               (delivery (get-field value "delivery")))
          (is (hash-table-p value) "the send reaches the one live holder: ~S" (plain answer))
          (is (equal (launch-id-text twin-other)
                     (pomo:query "select recipient from deliveries where id = $1"
                                 delivery :single))
              "the delivery is for the remaining holder"))
        (retire broker end twin-other)
        (check-refusal human
                       (request-line "send" (list "to" "twin" "text" "to nobody"))
                       "no-such-name")))))

;;;; VT-4 (EX-5): prefixes, lost answers, replay and conflicts.

(test colliding-delivery-prefixes-are-ambiguous-for-reply-and-a-full-id-replies
  (with-broker (broker directory log)
    (let* ((a (make-live broker directory "a"))
           (first-delivery (uuid-with-prefix "aaaaaaaa" 1))
           (second-delivery (uuid-with-prefix "aaaaaaaa" 2))
           (prefix "aaaaaaaa"))
      (insert-letter a "human" (test-uuid 1) first-delivery
                     "2026-12-20 09:15:00+00" "first letter")
      (insert-letter a "human" (test-uuid 2) second-delivery
                     "2026-12-20 09:16:00+00" "second letter")
      (with-owner-client (human :human directory)
        (let ((message (check-refusal
                        human
                        (request-line "reply" (list "delivery" prefix "text" "no"))
                        "ambiguous-id")))
          (is (search first-delivery message) "the message names the first full UUID")
          (is (search second-delivery message) "the message names the second full UUID"))
        (let* ((answer (exchange human
                                  (request-line "reply"
                                                (list "delivery" first-delivery "text" "yes"))))
               (value (value-of answer)))
          (is (hash-table-p value) "a reply to one full UUID succeeds: ~S" (plain answer))
          (is (stringp (get-field value "message"))))))))

(test colliding-message-prefixes-are-ambiguous-for-status-and-a-full-id-is-answered
  (with-broker (broker directory log)
    (let* ((a (make-live broker directory "a"))
           (first-message (uuid-with-prefix "bbbbbbbb" 1))
           (second-message (uuid-with-prefix "bbbbbbbb" 2))
           (prefix "bbbbbbbb"))
      (insert-letter "human" a first-message (test-uuid 101)
                     "2026-12-20 09:15:00+00" "first sent")
      (insert-letter "human" a second-message (test-uuid 102)
                     "2026-12-20 09:16:00+00" "second sent")
      (with-owner-client (human :human directory)
        (let ((message (check-refusal
                        human
                        (request-line "status" (list "message" prefix))
                        "ambiguous-id")))
          (is (search first-message message) "the message names the first full UUID")
          (is (search second-message message) "the message names the second full UUID"))
        (let* ((answer (exchange human
                                  (request-line "status"
                                                (list "message" first-message))))
               (value (value-of answer)))
          (is (hash-table-p value) "status to one full UUID succeeds: ~S" (plain answer))
          (is (equal first-message (get-field value "message"))
              "its value has the full message ID"))))))

(test a-delivery-id-and-anothers-message-id-are-not-yours-for-status
  (with-broker (broker directory log)
    (let* ((a (make-live broker directory "a"))
           (b (make-live broker directory "b"))
           (delivery (uuid-with-prefix "cccccccc" 1))
           (message (uuid-with-prefix "dddddddd" 1))
           (other-message (uuid-with-prefix "eeeeeeee" 1))
           (other-delivery (uuid-with-prefix "ffffffff" 1)))
      (insert-letter a "human" message delivery
                     "2026-12-20 09:15:00+00" "letter to human")
      (insert-letter a b other-message other-delivery
                     "2026-12-20 09:16:00+00" "letter to another launch")
      (with-owner-client (human :human directory)
        (check-refusal human (request-line "status" (list "message" delivery)) "not-yours")
        (check-refusal human (request-line "status" (list "message" other-message))
                       "not-yours")))))

(test a-human-send-retried-after-the-reply-to-its-commit-was-lost-returns-the-first-result
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "a")))
      (check-retries-after-lost-commits
       broker directory
       (list (list :human "send" (send-fields a "lost") '(1 1 0 0 0 1)))))))

(test a-human-send-replays-after-name-reuse-and-a-second-holder-and-refuses-other-content
  (with-broker (broker directory log)
    (with-ending-launches (broker directory end (first-holder "worker"))
      (with-owner-client (human :human directory)
        (let* ((line (request-line "send" (list "to" "worker" "text" "first")))
               (value (value-of (exchange human line)))
               (message-id (get-field value "message")))
          (is (hash-table-p value) "the send by name is answered: ~S" (plain value))
          (is (stringp message-id))
          (retire broker end first-holder)
          (with-process (process "sleep" "60")
            (make-live broker directory "worker" :pid (sb-ext:process-pid process))
            (let ((content (mailbox-content)))
              (let ((replay (value-of (exchange human line))))
                (is (equal (plain value) (plain replay)) "the replay has the first result")
                (is (equal message-id (get-field replay "message")) "the same message ID"))
              (is (equal content (mailbox-content)) "the replay stores nothing"))
            (with-process (process "sleep" "60")
              (make-live broker directory "worker" :pid (sb-ext:process-pid process))
              (let ((content (mailbox-content)))
                (let ((replay (value-of (exchange human line))))
                  (is (equal (plain value) (plain replay))
                      "still the first result with two live holders")
                  (is (equal message-id (get-field replay "message"))))
                (is (equal content (mailbox-content)) "still stores nothing")))
            (check-refusal human
                           (request-line "send" (list "to" "worker" "text" "different")
                                         :id (line-id line))
                           "request-conflict")))))))

;;;; VT-5 (EX-6): the human's list-agents and its fitting, and the agent's view.

(defun insert-retired-launch (id project retired-at)
  "Insert a retired launch row ID, with PROJECT and RETIRED-AT, by SQL of the test's own."
  (pomo:execute "insert into addresses (id) values ($1)" id)
  (pomo:execute "insert into launches (id, boot, pid_namespace, start_ticks, run, project,
                                       worktree, harness, confinement, retired_at)
                 values ($1, '00000000-0000-4000-8000-000000000001', 4026531836,
                         48211734, $2, $3, '/tmp/retired', 'claude', 'jailed',
                         $4::text::timestamptz)"
                id *run* project retired-at))

(defun insert-many-launches-at-claim-limits (name count &key retired)
  "Insert COUNT launches named NAME.n, each with a claim at its role, summary and refs limits.
When RETIRED, each launch has retired a second before the last, newest first. Their projects
alternate between alpha and beta."
  (let ((id-expression (format nil "'~A.' || g.n || '@1707857-1797296380'" name)))
    (pomo:execute (format nil "insert into addresses (id)
                              select ~A from generate_series(1, ~D) g(n)"
                          id-expression count))
    (pomo:execute (format nil "insert into launches (id, boot, pid_namespace, start_ticks, run,
                                                       project, worktree, harness, confinement~A)
                            select ~A,
                                   '00000000-0000-4000-8000-000000000001', 4026531836, 48211734,
                                   '~A',
                                   case when g.n % 2 = 0 then 'alpha' else 'beta' end,
                                   '/tmp/bulk', 'claude', 'jailed'~A
                            from generate_series(1, ~D) g(n)"
                          (if retired ", retired_at" "")
                          id-expression *run*
                          (if retired
                              ", timestamptz '2026-03-01 00:00:00+00' - g.n * interval '1 second'"
                              "")
                          count))
    (pomo:execute (format nil "insert into claims (launch, conversation, role, refs, summary)
                            select ~A, 'conversation', repeat('r', 64),
                                   array(select repeat('f', 200) from generate_series(1, 16)),
                                   repeat('s', 200)
                            from generate_series(1, ~D) g(n)"
                          id-expression count))))

(defun exchange-raw (client line)
  "Send LINE, and return the raw answer line, checked to be under 1 MiB."
  (send-line client line)
  (let ((answer (receive client)))
    (is (stringp answer) "the answer is one line: ~S" answer)
    (when (stringp answer)
      (is (< (length (sb-ext:string-to-octets answer :external-format :utf-8))
             (* 1024 1024))
          "the answer line is under 1 MiB"))
    answer))

(test the-human-list-agents-covers-live-projects-and-retired-newest-first
  (with-mail (broker directory (alice a "alice" :project "alpha")
                            (bob b "bob" :project "beta"))
    (let ((old "retired.old@1707857-1797296380")
          (new "retired.new@1707857-1797296380"))
      (insert-retired-launch old "alpha" "2026-01-01 00:00:00+00")
      (insert-retired-launch new "beta" "2026-02-01 00:00:00+00")
      (with-owner-client (human :human directory)
        (flet ((entry-of (entries id)
                 (find id entries
                       :key (lambda (entry) (get-field entry "launch"))
                       :test #'equal)))
          (let* ((value (value-of (ask human "list-agents")))
                 (entries (items-of (get-field value "agents")))
                 (alice-entry (entry-of entries (launch-id-text a)))
                 (bob-entry (entry-of entries (launch-id-text b))))
            (is (= 2 (length entries)) "the two connected live launches across projects")
            (is (hash-table-p alice-entry))
            (is (hash-table-p bob-entry))
            (is (equal "alpha" (get-field alice-entry "project")))
            (is (equal "beta" (get-field bob-entry "project")))
            (is (eq nil (get-field alice-entry "retired")))
            (is (eq nil (get-field bob-entry "retired")))
            (is (eq nil (get-field value "more")) "the short list is not cut"))
          (let* ((value (value-of (ask human "list-agents" "retired" t)))
                 (entries (items-of (get-field value "agents")))
                 (launches (mapcar (lambda (entry) (get-field entry "launch")) entries))
                 (new-entry (entry-of entries new))
                 (old-entry (entry-of entries old)))
            (is (member (launch-id-text a) launches :test #'equal))
            (is (member (launch-id-text b) launches :test #'equal))
            (is (< (position new launches :test #'equal)
                   (position old launches :test #'equal))
                "retired launches come newest first")
            (is (hash-table-p new-entry))
            (is (eq t (get-field new-entry "retired")))
            (is (equal "beta" (get-field new-entry "project")))
            (is (eq t (get-field old-entry "retired")))
            (is (equal "alpha" (get-field old-entry "project")))))))))

(test the-human-list-agents-fits-retired-launches-with-more
  (with-broker (broker directory log)
    (check broker log)
    (insert-many-launches-at-claim-limits "bulk.retired" 500 :retired t)
    (with-owner-client (human :human directory)
      (let ((raw (exchange-raw human
                               (request-line "list-agents"
                                             (list "retired" t "all" t)))))
        (when (stringp raw)
          (let* ((answer (com.inuoe.jzon:parse raw))
                 (value (value-of answer))
                 (agents (items-of (get-field value "agents"))))
            (is (hash-table-p value) "the answer is a result: ~S" (plain answer))
            (is (eq t (get-field value "more")) "more retired launches were left out")
            (is (plusp (length agents)) "some agents are shown")
            (is (eq t (get-field (first agents) "retired"))
                "the shown agents are retired")))))))

(test the-human-list-agents-fits-live-launches-with-more
  (with-broker (broker directory log)
    (check broker log)
    (insert-many-launches-at-claim-limits "bulk.live" 500)
    (with-owner-client (human :human directory)
      (let ((raw (exchange-raw human (request-line "list-agents" (list "all" t)))))
        (when (stringp raw)
          (let* ((answer (com.inuoe.jzon:parse raw))
                 (value (value-of answer))
                 (agents (items-of (get-field value "agents"))))
            (is (hash-table-p value) "the answer is a result: ~S" (plain answer))
            (is (eq t (get-field value "more")) "live launches past the line are left out")
            (is (plusp (length agents)) "some agents are shown")
            (is (eq nil (get-field (first agents) "retired"))
                "no retired launches were asked for")
            (is (member (get-field (first agents) "project") '("alpha" "beta")
                        :test #'equal))))))))

(test a-human-send-shows-in-an-agents-inbox-and-status-names-the-message
  (with-mail (broker directory (alice a "alice"))
    (with-owner-client (human :human directory)
      (let* ((line (request-line "send" (list "to" (launch-id-text a)
                                              "text" "hello from the human")))
             (answer (exchange human line))
             (value (value-of answer))
             (message (get-field value "message")))
        (is (hash-table-p value) "the human's send is answered: ~S" (plain answer))
        (let ((entries (inbox-entries alice)))
          (is (= 1 (length entries)) "the agent has one letter")
          (let ((entry (first entries)))
            (is (equal "human" (get-field entry "from")))
            (is (equal "human" (get-field entry "from_confinement"))
                "the agent sees the human's letter with from_confinement human")))
        (let* ((status-answer (exchange human
                                        (request-line "status"
                                                      (list "message" message))))
               (status (value-of status-answer)))
          (is (hash-table-p status) "the human's status is answered: ~S" (plain status-answer))
          (is (equal message (get-field status "message"))
              "status names the full message ID"))))))

(test a-human-status-and-inbox-mark-a-retired-party
  (with-broker (broker directory log)
    (with-ending-launches (broker directory end (alice "alice" :project "alpha"))
      (with-greeted (directory (agent alice))
        (with-owner-client (human :human directory)
          (flet ((delivery-of (client message)
                   (let* ((answer (exchange client (request-line "status"
                                                                (list "message" message))))
                          (status (value-of answer)))
                     (is (hash-table-p status) "the status is answered: ~S" (plain answer))
                     (first (items-of (get-field status "deliveries")))))
                 (letter-of (message)
                   (find message
                         (items-of (get-field (value-of (ask human "inbox")) "deliveries"))
                         :key (lambda (entry) (get-field entry "message"))
                         :test #'equal)))
            (let* ((sent (value-of (exchange human
                                             (request-line "send"
                                                           (list "to" (launch-id-text alice)
                                                                 "text" "hello alice")))))
                   (human-message (get-field sent "message"))
                   (alices (posted agent "human" "hello human"))
                   (alice-message (get-field alices "message"))
                   (alice-delivery (get-field alices "delivery")))
              (is (stringp human-message) "the human's send is answered")
              (is (stringp alice-message) "alice's send is answered")
              (let ((delivery (delivery-of human human-message))
                    (letter (letter-of alice-message)))
                (multiple-value-bind (project present-p) (gethash "to_project" delivery)
                  (is (not (null present-p)) "the delivery carries to_project")
                  (is (equal "alpha" project) "to_project is alice's project"))
                (multiple-value-bind (retired present-p) (gethash "to_retired" delivery)
                  (is (not (null present-p)) "the delivery carries to_retired")
                  (is (eq nil retired) "the recipient is live"))
                (is (equal (launch-id-text alice) (get-field delivery "recipient")))
                (is (hash-table-p letter) "the human has alice's letter")
                (is (equal "alpha" (get-field letter "from_project")))
                (multiple-value-bind (retired present-p) (gethash "from_retired" letter)
                  (is (not (null present-p)) "the letter carries from_retired")
                  (is (eq nil retired) "the sender is live"))
                (is (equal (launch-id-text alice) (get-field letter "from"))))
              (let ((delivery (delivery-of agent alice-message)))
                (multiple-value-bind (project present-p) (gethash "to_project" delivery)
                  (is (not (null present-p)) "the delivery to the human carries to_project")
                  (is (eq 'null project) "the human has no project"))
                (multiple-value-bind (retired present-p) (gethash "to_retired" delivery)
                  (is (not (null present-p)) "the delivery to the human carries to_retired")
                  (is (eq nil retired) "the human is never retired"))
                (is (equal "human" (get-field delivery "recipient"))))
              (retire broker end alice)
              (let* ((delivery (delivery-of human human-message))
                     (letter (letter-of alice-message)))
                (multiple-value-bind (project present-p) (gethash "to_project" delivery)
                  (is (not (null present-p)) "the delivery still carries to_project")
                  (is (equal "alpha" project) "to_project is still alice's project"))
                (multiple-value-bind (retired present-p) (gethash "to_retired" delivery)
                  (is (not (null present-p)) "the delivery still carries to_retired")
                  (is (eq t retired) "the recipient has retired"))
                (is (equal "stranded" (get-field delivery "state")))
                (is (hash-table-p letter) "alice's letter is still in the human's inbox")
                (is (equal "message" (get-field letter "kind")))
                (is (equal alice-delivery (get-field letter "delivery")))
                (is (equal "alpha" (get-field letter "from_project")))
                (multiple-value-bind (retired present-p) (gethash "from_retired" letter)
                  (is (not (null present-p)) "the letter still carries from_retired")
                  (is (eq t retired) "the sender has retired"))))))))))

(test another-addresss-delivery-is-not-yours-for-reply-and-ack
  ;; VT-4 (EX-5): a full UUID is read as a prefix, scoped to the human's own deliveries.
  (with-broker (broker directory log)
    (let* ((a (make-live broker directory "a"))
           (b (make-live broker directory "b"))
           (other-delivery (uuid-with-prefix "abababab" 1)))
      (insert-letter a b (uuid-with-prefix "cdcdcdcd" 1) other-delivery
                     "2026-12-20 09:16:00+00" "letter to another launch")
      (with-owner-client (human :human directory)
        (check-refusal human (request-line "reply" (list "delivery" other-delivery "text" "no"))
                       "not-yours")
        (check-refusal human (request-line "ack" (list "deliveries" (vector other-delivery)))
                       "not-yours")
        (is (null (pomo:query "select 1 from acknowledgements where delivery = $1"
                              other-delivery :single))
            "the other's delivery stays unacknowledged")))))

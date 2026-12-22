(in-package #:postal-broker/tests)
(in-suite :mail)

;;;; The mailbox over real launch sockets: what each request answers, and what it stores.

;;; Launches and their clients

(defun call-with-greeted (directory ids work &optional clients)
  "Call WORK with a client of each of IDS, in order, each of which has said hello. Each entry is
an ID, or a list of an ID and fields of HELLO-LINE."
  (if ids
      (destructuring-bind (id &rest fields)
          (let ((entry (first ids)))
            (if (consp entry) entry (list entry)))
        (with-client (client (socket-path id directory))
          (is (apply #'greeted-p client fields))
          (call-with-greeted directory (rest ids) work (append clients (list client)))))
      (funcall work clients)))

(defmacro with-greeted ((directory &rest bindings) &body body)
  "Evaluate BODY with each CLIENT of BINDINGS, (CLIENT ID . FIELDS), on the socket of ID, after
its hello with FIELDS."
  `(call-with-greeted ,directory
                      (list ,@(loop for binding in bindings
                                    collect `(list ,(second binding) ,@(cddr binding))))
                      (lambda (clients)
                        (destructuring-bind ,(mapcar #'first bindings) clients
                          (declare (ignorable ,@(mapcar #'first bindings)))
                          ,@body))))

(defmacro with-mail ((broker directory &rest launches) &body body)
  "Evaluate BODY with a broker, and with each of LAUNCHES, (CLIENT ID NAME . SETTINGS): the ID of a
live launch with that name and those keys of REGISTER, and a client of its socket after its hello."
  `(with-broker (,broker ,directory ,(gensym "LOG"))
     (let ,(loop for (nil id name . settings) in launches
                 collect `(,id (make-live ,broker ,directory ,name ,@settings)))
       (declare (ignorable ,@(mapcar #'second launches)))
       (with-greeted (,directory ,@(loop for (client id) in launches collect (list client id)))
         ,@body))))

(defun or-null (value)
  "VALUE, or the SQL null when a result had none."
  (or value :null))

(defun id-text (id)
  "The text of a launch ID, or of anything that already is text."
  (if (stringp id) id (launch-id-text id)))

(defun name-of (id)
  (let ((text (id-text id)))
    (subseq text 0 (position #\@ text))))

(defun retire (broker end &rest launches)
  "End the processes of LAUNCHES, check once, and check that those launches have retired and that
no pending delivery is for any retired launch."
  (mapc end launches)
  (check-launches broker)
  (dolist (launch launches)
    (is (retired-p launch) "~A has not retired" (id-text launch)))
  (is (zerop (pending-for-retired-count)) "a pending delivery is for a retired launch"))

;;; Requests and answers

(defun object-of (&rest pairs)
  "A JSON object of PAIRS, alternating keys and values."
  (let ((object (make-hash-table :test #'equal)))
    (loop for (key value) on pairs by #'cddr
          do (setf (gethash key object) value))
    object))

(defun send-fields (to text &rest more)
  "The fields of a send to the launch TO, with MORE, alternating names and values."
  (list* "to" (id-text to) "text" text more))

(defun ask (client type &rest fields)
  "The answer to a request of TYPE with FIELDS, alternating names and values, and a new ID."
  (exchange client (request-line type fields)))

(defun answer-of (client)
  "The next answer of CLIENT, parsed, or :END."
  (let ((line (receive client)))
    (if (stringp line)
        (com.inuoe.jzon:parse line)
        line)))

(defun get-field (json key)
  "The value of KEY in the JSON object, or NIL when it is no object or has no such key."
  (and (hash-table-p json) (values (gethash key json))))

(defun value-of (answer)
  "The value of a result, and NIL for an error or the end."
  (and (hash-table-p answer)
       (equal "result" (gethash "type" answer))
       (gethash "value" answer)))

(defun items-of (json)
  "The items of a JSON array, as a list."
  (and (vectorp json) (not (stringp json)) (coerce json 'list)))

(defun keys-of (json)
  "The keys of a JSON object, in order, or :NO-OBJECT."
  (if (hash-table-p json)
      (sort (loop for key being the hash-keys of json collect key) #'string<)
      :no-object))

(defun plain (json)
  "JSON as a value that EQUAL compares: an object is a list of (key . value) in the order of its
keys, an array is (:ARRAY . items), false is NIL, and null stays NULL."
  (typecase json
    (hash-table (sort (loop for key being the hash-keys of json using (hash-value value)
                            collect (cons key (plain value)))
                      #'string< :key #'car))
    (string json)
    (vector (cons :array (map 'list #'plain json)))
    (t json)))

(defun without (keys alist)
  "ALIST, a PLAIN object, without the entries of KEYS."
  (remove-if (lambda (entry) (member (car entry) keys :test #'string=)) alist))

(defun posted (client to text &rest more)
  "Send the message TEXT to the launch TO, and return the value of the result."
  (let ((answer (exchange client (request-line "send" (apply #'send-fields to text more)))))
    (is (value-of answer) "the send was not answered with a result: ~S" (plain answer))
    (value-of answer)))

(defun inbox-entries (client)
  "The entries of the inbox of CLIENT's launch, as a list of JSON objects."
  (items-of (get-field (value-of (ask client "inbox")) "deliveries")))

(defun entry-ids (entries)
  (mapcar (lambda (entry) (get-field entry "delivery")) entries))

(defun sent-at-p (text)
  "Whether TEXT looks like 2026-12-20T09:15:00.120Z."
  (and (stringp text)
       (= 24 (length text))
       (char= #\T (char text 10))
       (char= #\. (char text 19))
       (char= #\Z (char text 23))))

;;; What is stored

(defun mailbox-content ()
  "Every row of the mailbox tables and of wakes as text: any change of them shows."
  (loop for table in (append *mailbox-tables* '("wakes"))
        collect (pomo:query (format nil "select coalesce(string_agg(to_jsonb(t)::text, ',' order by
                                         to_jsonb(t)::text), '') from ~A t" table)
                            :single)))

(defun stored-result (launch id)
  "The result that the launch's request ID has in the table of requests, parsed, or NIL."
  (let ((text (pomo:query "select result::text from requests where address = $1 and id = $2"
                          (if (eq launch :human) "human" (id-text launch)) id :single)))
    (and (stringp text) (com.inuoe.jzon:parse text))))

(defun pending-for-retired-count ()
  "How many rows of pending_deliveries are for a launch that has retired."
  (pomo:query "select count(*) from pending_deliveries p join launches l on l.id = p.recipient
               where l.retired_at is not null"
              :single))

(defun notice-count ()
  (pomo:query "select count(*) from messages where kind = 'stranded-notice'" :single))

;;; Refusals

(defun check-refusal (client line code &optional message)
  "Check that LINE gets the error CODE, and MESSAGE if given, with the request's own ID, that no
row of the mailbox tables changes, and that a valid request on the same connection then gets a
result. Return the error's message."
  (let* ((id (line-id line))
         (before (mailbox-content))
         (answer (exchange client line))
         (text (get-field answer "message")))
    (is (refusal-p answer code id) "~A: ~S" code (plain answer))
    (when message
      (is (equal message text) "the message of ~A" code))
    (is (equal before (mailbox-content)) "~A changed a table of the mailbox" code)
    (is (accepted-p client (request-line "inbox" '()))
        "~A: the connection is no use after it" code)
    text))

;;; What an entry looks like

(defun expected-agent (id &key (harness "claude") (worktree "/tmp/a b") (confinement "jailed")
                            (connected t) role refs summary)
  "What PLAIN gives for the entry of the launch ID in list-agents, without its claim_age_s."
  (sort (list (cons "launch" (id-text id))
              (cons "name" (name-of id))
              (cons "harness" harness)
              (cons "worktree" worktree)
              (cons "confinement" confinement)
              (cons "connected" connected)
              (cons "role" (or role 'null))
              (cons "refs" (cons :array refs))
              (cons "summary" (or summary 'null)))
        #'string< :key #'car))

(defun agent-plain (agent)
  (without '("claim_age_s") (plain agent)))

(defun letter-plain (delivery message from text confinement from-project &optional follows)
  "What PLAIN gives for an entry of an inbox that holds a message, without its sent_at."
  (sort (list (cons "delivery" delivery)
              (cons "message" message)
              (cons "kind" "message")
              (cons "from" (id-text from))
              (cons "from_name" (name-of from))
              (cons "from_confinement" confinement)
              (cons "from_project" (or from-project 'null))
              (cons "from_retired" nil)
              (cons "follows" (or follows 'null))
              (cons "text" text))
        #'string< :key #'car))

(defun entry-plain (entry)
  (without '("sent_at") (plain entry)))

(defun status-plain (recipient state wake message &key (to-project "postal") (retired nil))
  "What PLAIN gives for the value of a status with one delivery."
  (list (list "deliveries" :array (list (cons "recipient" (id-text recipient))
                                        (cons "state" state)
                                        (cons "to_project" (or to-project 'null))
                                        (cons "to_retired" retired)
                                        (cons "wake" wake)))
        (cons "message" message)))

;;; A retry sends nothing new

(test a-send-retried-with-its-id-sends-nothing-new
  (with-mail (broker directory (alice a "alice") (bob b "bob") (carol c "carol"))
    (let* ((id (next-request-id))
           (fields (send-fields b *awkward-string*)) ; which jsonb has to give back unchanged
           (value (value-of (exchange alice (request-line "send" fields :id id)))))
      (is (equal '("delivery" "message" "wake") (keys-of value)))
      (is (equal '(1 1 0 0 0 1) (mailbox-counts)))
      (let ((content (mailbox-content))
            (retry (exchange alice (request-line "send" fields :id id :reversed t))))
        (is (equal (plain value) (plain (value-of retry))) "the retry has the first result")
        (is (equal content (mailbox-content)) "and stores nothing")
        (dolist (other (list (send-fields b "other text")
                             (send-fields c *awkward-string*)
                             (send-fields b *awkward-string* "quiet" t)))
          (check-refusal alice (request-line "send" other :id id) "request-conflict"))
        (check-refusal alice (request-line "ack" (list "deliveries" (vector)) :id id)
                       "request-conflict")
        (check-refusal alice (request-line "reply" (list "delivery" (get-field value "delivery")
                                                         "text" "first")
                                           :id id)
                       "request-conflict"))
      (is (equal (list *awkward-string*)
                 (mapcar (lambda (entry) (get-field entry "text")) (inbox-entries bob))))
      (let ((others (value-of (exchange bob (request-line "send" (send-fields a "mine") :id id)))))
        (is (not (equal (get-field value "message") (get-field others "message")))
            "the same ID of another launch is another request")
        (is (equal '(2 2 0 0 0 2) (mailbox-counts)))))))

(test a-reply-retried-with-its-id-sends-nothing-new
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (let* ((delivery (get-field (posted alice b "ping") "delivery"))
           (id (next-request-id))
           (fields (list "delivery" delivery "text" "pong"))
           (value (value-of (exchange bob (request-line "reply" fields :id id)))))
      (is (equal '("message" "wake") (keys-of value)))
      (is (equal '(2 2 1 0 0 2) (mailbox-counts)))
      (let ((content (mailbox-content))
            (retry (exchange bob (request-line "reply" fields :id id :reversed t))))
        (is (equal (plain value) (plain (value-of retry))) "the retry has the first result")
        (is (equal content (mailbox-content)) "and stores nothing")
        (check-refusal bob (request-line "reply" (list "delivery" delivery "text" "other")
                                         :id id)
                       "request-conflict")))))

(test an-ack-retried-with-its-id-acknowledges-once
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (let* ((first-delivery (get-field (posted alice b "one") "delivery"))
           (second-delivery (get-field (posted alice b "two") "delivery"))
           (id (next-request-id))
           (fields (list "deliveries" (vector first-delivery second-delivery)))
           (value (value-of (exchange bob (request-line "ack" fields :id id)))))
      (is (equal (list (list "acknowledged" :array first-delivery second-delivery))
                 (plain value)))
      (is (equal '(2 2 2 0 0 3) (mailbox-counts)))
      (let ((content (mailbox-content))
            (retry (exchange bob (request-line "ack" fields :id id :reversed t))))
        (is (equal (plain value) (plain (value-of retry))) "the retry has the first result")
        (is (equal content (mailbox-content)) "and stores nothing")
        (check-refusal bob (request-line "ack" (list "deliveries" (vector first-delivery))
                                         :id id)
                       "request-conflict"))
      (is (equal (list (list "acknowledged" :array first-delivery))
                 (plain (value-of (ask bob "ack" "deliveries" (vector first-delivery)))))
          "acknowledging again, as another request, is harmless")
      (is (equal '(2 2 2 0 0 4) (mailbox-counts)))
      (is (null (inbox-entries bob))))))

(test a-self-identify-retried-after-a-conversation-switch-returns-the-first-result
  (with-mail (broker directory (bob b "bob"))
    (is (accepted-p bob (report-line "c1")))
    (let* ((id (next-request-id))
           (fields (list "conversation" (object-of "id" "c1") "role" "scribe"
                         "summary" "notes" "refs" (vector "SL-005")))
           (value (value-of (exchange bob (request-line "self-identify" fields :id id)))))
      (is (equal '("agent" "applied") (keys-of value)))
      (is (eq t (get-field value "applied")))
      (is (equal (expected-agent b :role "scribe" :refs '("SL-005") :summary "notes")
                 (agent-plain (get-field value "agent"))))
      (is (equal '(0 0 0 0 1 1) (mailbox-counts)))
      (is (accepted-p bob (report-line "c2")))
      (is (equal '(0 0 0 0 0 1) (mailbox-counts)) "the new conversation clears the claim")
      (let ((content (mailbox-content))
            (retry (exchange bob (request-line "self-identify" fields :id id :reversed t))))
        (is (equal (plain value) (plain (value-of retry))) "the retry has the first result")
        (is (equal content (mailbox-content)) "the claim stays cleared, and nothing is stored")
        (check-refusal bob (request-line "self-identify"
                                         (list "conversation" (object-of "id" "c1")
                                               "role" "other")
                                         :id id)
                       "request-conflict")))))

;;; A retry after the answer to its commit was lost

(defun store-usable-p (broker)
  "Whether the broker's database connection works. The state lock keeps the broker's own threads
from using it at the same time."
  (postal-broker/broker::with-state-lock (broker)
    (usable-p (postal-broker/broker::broker-store broker))))

(defun check-retries-after-lost-commits (broker directory stages)
  "For each of STAGES, (LAUNCH TYPE FIELDS DELTA), in turn: BROKER commits the request, the client
loses the answer, and a new broker on the same database and directory answers the retry with the
result that was committed. DELTA is how many rows of each table the request adds. The next stage
is done by the new broker."
  (when stages
    (destructuring-bind (launch type fields delta) (first stages)
      (let ((line (request-line type fields))
            (before (mailbox-counts)))
        (with-client (client (owner-socket-path launch directory))
          (is (owner-greeted-p client launch))
          (call-losing-the-reply-to-commit
           broker
           (lambda ()
             (is (eq :end (exchange client line)) "~A: the client sees the end" type))))
        (is (not (store-usable-p broker)) "~A: the database connection is dead" type)
        (let ((committed (stored-result launch (line-id line))))
          (is (hash-table-p committed) "~A: the request has committed" type)
          (is (equal delta (mapcar #'- (mailbox-counts) before)) "~A: what it stored" type)
          (call-with-next-broker
           broker directory
           (lambda (next)
             (let ((content (mailbox-content)))
               (with-client (client (owner-socket-path launch directory))
                 (is (owner-greeted-p client launch))
                 (is (equal (plain committed) (plain (value-of (exchange client line))))
                     "~A: the retry has the committed result" type))
               (is (equal content (mailbox-content)) "~A: the retry stores nothing" type))
             (await-no-connection)    ; no detach may commit while the next stage waits for one
             (check-retries-after-lost-commits next directory (rest stages)))))))))

(test a-request-retried-after-the-reply-to-its-commit-was-lost-returns-the-committed-result
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (let ((to-reply (get-field (posted alice b "to reply") "delivery"))
          (to-ack (get-field (posted alice b "to ack") "delivery")))
      (is (accepted-p bob (report-line "c1")))
      (check-retries-after-lost-commits
       broker directory
       (list (list a "send" (send-fields b "lost") '(1 1 0 0 0 1))
             (list b "reply" (list "delivery" to-reply "text" "pong") '(1 1 1 0 0 1))
             (list b "ack" (list "deliveries" (vector to-ack)) '(0 0 1 0 0 1))
             (list b "self-identify" (list "conversation" (object-of "id" "c1") "role" "scribe")
                   '(0 0 0 0 1 1)))))))

(test a-send-retried-after-its-recipient-retired-returns-the-first-result
  (with-mail (broker directory (alice a "alice"))
    (with-ending-launches (broker directory end (b "bob"))
      (let* ((line (request-line "send" (send-fields b "hello bob")))
             (value (value-of (exchange alice line))))
        (is (hash-table-p value))
        (is (equal "waiting" (get-field value "wake")))
        (retire broker end b)
        (let* ((content (mailbox-content))
               (retry (value-of (exchange alice line))))
          (is (equal (plain value) (plain retry)) "the retry has the first result")
          (is (equal "waiting" (get-field retry "wake")) "and says that it waited")
          (is (equal content (mailbox-content)) "and stores nothing"))
        (check-refusal alice (request-line "send" (send-fields b "again")) "recipient-retired")))))

;;; Retirement strands

(test two-messages-to-a-launch-that-retires-are-stranded-and-each-has-a-notice
  (with-mail (broker directory (alice a "alice"))
    (with-ending-launches (broker directory end (b "bob"))
      (with-greeted (directory (bob b))
        (let* ((one (posted alice b "one"))
               (two (posted alice b "two"))
               (three (posted alice b "three")))
          (is (equal (list (list "acknowledged" :array (get-field three "delivery")))
                     (plain (value-of (ask bob "ack" "deliveries"
                                           (vector (get-field three "delivery")))))))
          (retire broker end b)
          (is (equal '(5 5 1 2 0 4) (mailbox-counts)))
          (loop for (sent state) in `((,one "stranded") (,two "stranded") (,three "acknowledged"))
                do (is (equal (status-plain b state "unneeded" (get-field sent "message")
                                            :retired t)
                              (plain (value-of (ask alice "status" "message"
                                                    (get-field sent "message")))))
                       "the state of ~A" (get-field sent "message")))
          (let ((notices (sort (copy-list (inbox-entries alice)) #'string<
                               :key (lambda (entry) (get-field entry "about"))))
                (abouts (sort (list (get-field one "message") (get-field two "message"))
                              #'string<)))
            (is (= 2 (length notices)) "one notice for each message")
            (is (equal abouts (mapcar (lambda (entry) (get-field entry "about")) notices)))
            (dolist (notice notices)
              (is (equal '("about" "delivery" "kind" "message" "recipient" "recipient_project"
                           "sent_at")
                         (keys-of notice)))
              (is (equal (list (cons "about" (get-field notice "about"))
                               (cons "kind" "stranded-notice")
                               (cons "recipient" (id-text b))
                               (cons "recipient_project" "postal"))
                         (without '("delivery" "message" "sent_at") (plain notice))))
              (is (sent-at-p (get-field notice "sent_at"))))
            (is (equal (sort (copy-list (entry-ids notices)) #'string<) (pending-delivery-ids))
                "the notices are all that is pending")))))))

(test no-notice-comes-for-a-notice-a-retired-sender-or-mail-to-oneself
  (with-broker (broker directory log)
    (with-ending-launches (broker directory end (a "alice") (b "bob") (c "carol") (d "dave")
                           (e "erin"))
      (with-greeted (directory (alice a) (carol c) (erin e))
        ;; A notice that strands
        (let ((one (posted alice b "m1")))
          (retire broker end b)
          (is (= 1 (notice-count)))
          (is (equal (list (get-field one "message"))
                     (mapcar (lambda (entry) (get-field entry "about")) (inbox-entries alice))))
          (retire broker end a)
          (is (equal '(2 2 0 2 0 1) (mailbox-counts)) "the notice strands, and makes none")
          (is (= 1 (notice-count))))
        ;; A sender that has retired
        (posted carol d "m2")
        (retire broker end c)
        (retire broker end d)
        (is (equal '(3 3 0 3 0 2) (mailbox-counts)) "m2 strands, and its sender gets none")
        (is (= 1 (notice-count)))
        ;; Mail to oneself
        (posted erin e "to myself")
        (is (= 1 (length (inbox-entries erin))))
        (retire broker end e)
        (is (equal '(4 4 0 4 0 3) (mailbox-counts)) "mail to oneself strands, and makes none")
        (is (= 1 (notice-count)))))))

;;; The sender is the socket

(test the-sender-is-the-socket
  (with-mail (broker directory (alice a "alice" :confinement "unjailed") (bob b "bob")
                     (carol c "carol"))
    (let* ((to-bob (posted alice b "hello bob"))
           (to-alice (posted carol a "hello alice"))
           (carols-to-bob (posted carol b "hi bob"))
           (alices (get-field to-alice "delivery"))
           (bobs (get-field to-bob "delivery"))
           (unknown (test-uuid 9001)))
      (is (equal (id-text a)
                 (pomo:query "select sender from messages where id = $1"
                             (or-null (get-field to-bob "message")) :single)))
      (is (equal (list (letter-plain bobs (get-field to-bob "message") a "hello bob" "unjailed"
                                     "postal")
                       (letter-plain (get-field carols-to-bob "delivery")
                                     (get-field carols-to-bob "message") c "hi bob" "jailed"
                                     "postal"))
                 (mapcar #'entry-plain (inbox-entries bob)))
          "bob's inbox holds his mail, from the launch whose socket sent it")
      (is (equal (list (letter-plain alices (get-field to-alice "message") c "hello alice"
                                     "jailed" "postal"))
                 (mapcar #'entry-plain (inbox-entries alice))))
      (is (null (inbox-entries carol)))
      (check-refusal alice (request-line "send" (list* "from" (id-text c)
                                                       (send-fields b "forged")))
                     "bad-message")
      (flet ((refused-alike (client type other-fields unknown-fields)
               (let ((of-another (check-refusal client (request-line type other-fields)
                                                "not-yours"))
                     (of-none (check-refusal client (request-line type unknown-fields)
                                             "not-yours")))
                 (is (equal of-another of-none) "~A: the same message for both" type))))
        (refused-alike alice "ack" (list "deliveries" (vector bobs))
                       (list "deliveries" (vector unknown)))
        (refused-alike alice "reply" (list "delivery" bobs "text" "x")
                       (list "delivery" unknown "text" "x"))
        (refused-alike alice "status" (list "message" (get-field carols-to-bob "message"))
                       (list "message" unknown))
        (refused-alike bob "reply" (list "delivery" alices "text" "x")
                       (list "delivery" unknown "text" "x")))
      (check-refusal alice (request-line "status" (list "message" (get-field to-alice "message")))
                     "not-yours")
      (check-refusal bob (request-line "status" (list "message" (get-field to-bob "message")))
                     "not-yours")
      (dolist (deliveries (list (vector alices bobs) (vector alices unknown)))
        (check-refusal alice (request-line "ack" (list "deliveries" deliveries)) "not-yours"))
      (is (zerop (third (mailbox-counts))) "nothing was acknowledged")
      (is (member alices (pending-delivery-ids) :test #'equal) "the caller's own is pending")
      (is (equal (status-plain b "pending" "unneeded" (get-field to-bob "message"))
                 (plain (value-of (ask alice "status" "message"
                                       (get-field to-bob "message")))))))))

;;; list-agents

(defun check-agent (entries id expected &optional age-range)
  "Check that ENTRIES hold one entry of the launch ID, that PLAIN gives EXPECTED for it, and that
its claim_age_s is null, or an integer in AGE-RANGE, a list of its lowest and highest value."
  (let ((entry (find (id-text id) entries :key (lambda (entry) (get-field entry "launch"))
                                          :test #'equal)))
    (is (hash-table-p entry) "~A is missing" (id-text id))
    (is (equal '("claim_age_s" "confinement" "connected" "harness" "launch" "name" "refs" "role"
                 "summary" "worktree")
               (keys-of entry)))
    (is (equal expected (agent-plain entry)) "the entry of ~A" (name-of id))
    (if age-range
        (is (typep (get-field entry "claim_age_s") `(integer ,@age-range)) "the age of the claim")
        (is (eq 'null (get-field entry "claim_age_s")) "no claim, no age"))))

(defun agent-launches (client &rest fields)
  "The launches that list-agents shows to CLIENT, sorted."
  (sort (mapcar (lambda (entry) (get-field entry "launch"))
                (items-of (get-field (value-of (apply #'ask client "list-agents" fields))
                                     "agents")))
        #'string<))

(test list-agents-shows-the-live-launches-of-the-callers-project
  (with-broker (broker directory log)
    (let* ((retiree (make-ended broker directory "retiree"))
           (a (make-live broker directory "alice" :harness "claude" :worktree "/work/alice"))
           (b (make-live broker directory "bob" :harness "codex" :worktree "/work/bob"
                                                :confinement "unjailed"))
           (c (make-live broker directory "carol" :harness "pi" :worktree "/work/carol"))
           (d (make-live broker directory "dave" :harness "gemini" :worktree "/work/dave"
                                                 :confinement "unjailed"))
           (e (make-live broker directory "erin" :harness "opencode" :worktree "/work/erin"
                                                 :project "other")))
      (is (retired-p retiree))
      (with-greeted (directory (alice a) (bob b) (erin e))
        (with-client (hook (socket-path d directory))
          (is (greeted-p hook :role "hook"))
          (with-client (client (socket-path c directory))
            (is (greeted-p client))
            (is (accepted-p client (report-line "carol's")))
            (is (accepted-p client (request-line
                                    "self-identify"
                                    (list "conversation" (object-of "id" "carol's")
                                          "role" "scribe" "summary" "writing"
                                          "refs" (vector "SL-001"))))))
          (wait-until (lambda () (null (connections-in-memory broker c)))))
        (is (accepted-p bob (report-line "bob's")))
        (is (accepted-p bob (request-line "self-identify"
                                          (list "conversation" (object-of "id" "bob's")
                                                "role" "reviewer" "summary" "reviewing"
                                                "refs" (vector "SL-005" "PHASE-05")))))
        (pomo:execute "update claims set claimed_at = claimed_at - interval '90 seconds'
                       where launch = $1" (id-text b))
        (pomo:execute "update claims set claimed_at = claimed_at - interval '3 hours'
                       where launch = $1" (id-text c))
        (flet ((texts (&rest ids) (sort (mapcar #'id-text ids) #'string<)))
          (is (equal (texts a b) (agent-launches alice)) "the connected ones")
          (is (equal (texts a b) (agent-launches alice "all" nil)))
          (is (equal (texts a b c d) (agent-launches alice "all" t))
              "also the disconnected, never another project's or a retired one"))
        (let ((entries (items-of (get-field (value-of (ask alice "list-agents" "all" t))
                                            "agents"))))
          (check-agent entries a (expected-agent a :worktree "/work/alice"))
          (check-agent entries b (expected-agent b :harness "codex" :worktree "/work/bob"
                                                   :confinement "unjailed" :role "reviewer"
                                                   :refs '("SL-005" "PHASE-05")
                                                   :summary "reviewing")
                       '(90 120))
          (check-agent entries c (expected-agent c :harness "pi" :worktree "/work/carol"
                                                   :connected nil :role "scribe"
                                                   :refs '("SL-001") :summary "writing")
                       '(10800 10830))
          (check-agent entries d (expected-agent d :harness "gemini" :worktree "/work/dave"
                                                   :confinement "unjailed" :connected nil)))
        (is (equal (list (id-text e)) (agent-launches erin "all" t))
            "another project sees only its own")))))

;;; Sends that are refused

(defparameter *worker-reused*
  "a live launch now holds the name worker, and the message is not sent to it")

(test a-send-that-cannot-be-delivered-is-refused-with-its-own-code-and-stores-nothing
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice")))
      (destructuring-bind (work workers old-worker)
          (with-ending-launches (broker directory end (work "work") (workers "workers")
                                 (old-worker "worker"))
            (retire broker end work workers old-worker)
            (list work workers old-worker))
        (let ((w (make-live broker directory "worker")))
          (with-greeted (directory (alice a) (worker w))
            (flet ((refused (to code &optional message)
                     (check-refusal alice (request-line "send" (send-fields to "hello"))
                                    code message)))
              (refused old-worker "name-reused"
                       *worker-reused*)
              (refused "worker@999991-1" "name-reused"
                       *worker-reused*)
              (refused work "recipient-retired")
              (refused workers "recipient-retired")
              (refused "work@999991-1" "no-such-launch")
              (refused "ghost@999991-1" "no-such-launch")
              (refused "nobody" "bad-message"
                       "bad value in field: to: a launch ID from list-agents, like postal.12@2647005-1797801115"))
            (is (null (inbox-entries worker)) "nothing moved to the launch that holds the name")
            (is (equal '(0 0 0 0 0 0) (mailbox-counts)))))))))

(test an-agents-mail-to-human-stores-one-delivery-and-no-wakes-row
  (with-mail (broker directory (alice a "alice"))
    (let* ((value (posted alice "human" "hello human"))
           (message (get-field value "message"))
           (delivery (get-field value "delivery")))
      (is (equal '("delivery" "message" "wake") (keys-of value)))
      (is (equal "quiet" (get-field value "wake")))
      (is (= 1 (pomo:query "select count(*) from deliveries
                            where message = $1 and recipient = 'human'"
                           (or-null message) :single)))
      (is (= 1 (pomo:query "select count(*) from deliveries where message = $1"
                           (or-null message) :single))
          "one delivery for the message")
      (is (zerop (pomo:query "select count(*) from wakes where delivery = $1"
                             (or-null delivery) :single)))
      (is (equal '(1 1 0 0 0 1) (mailbox-counts))))))

(test a-name-is-reused-also-by-a-live-launch-of-another-project
  (with-mail (broker directory (alice a "alice"))
    (with-ending-launches (broker directory end (old-worker "worker"))
      (retire broker end old-worker)
      (let ((w (make-live broker directory "worker" :project "other")))
        (with-greeted (directory (worker w))
          (is (equal (list (id-text a)) (agent-launches alice "all" t)) "alice cannot find it")
          (let ((message (check-refusal alice (request-line "send" (send-fields old-worker "hello"))
                                        "name-reused" *worker-reused*)))
            (is (not (search (id-text w) message)) "the message has the name and no ID"))
          (is (null (inbox-entries worker))))))))

(test a-send-and-a-reply-reach-a-live-launch-of-another-project
  ;; Addressing is per launch, discovery per project (RV-032 F-14).
  (with-mail (broker directory (alice a "alice") (bob b "bob" :project "other"))
    (is (equal (list (id-text a)) (agent-launches alice "all" t)) "alice cannot find bob")
    (let* ((sent (posted alice b "across"))
           (entries (inbox-entries bob)))
      (is (equal (list (get-field sent "delivery")) (entry-ids entries)))
      (is (equal "across" (get-field (first entries) "text")))
      (is (value-of (ask bob "reply" "delivery" (get-field sent "delivery") "text" "back")))
      (is (equal '("back") (mapcar (lambda (entry) (get-field entry "text"))
                                   (inbox-entries alice)))))))

;;; reply

(test a-reply-answers-the-sender-and-acknowledges-in-one-transaction
  (with-mail (broker directory (alice a "alice" :confinement "unjailed") (bob b "bob"))
    (let* ((sent (posted alice b "ping"))
           (original (get-field sent "message"))
           (delivery (get-field sent "delivery"))
           (value (value-of (ask bob "reply" "delivery" delivery "text" "pong")))
           (reply (get-field value "message")))
      (is (equal '("message" "wake") (keys-of value)))
      (is (equal (list (id-text b) "pong" original "message")
                 (pomo:query "select sender, text, follows::text, kind from messages
                              where id = $1"
                             (or-null reply) :row)))
      (is (equal (list (id-text a))
                 (pomo:query "select recipient from deliveries where message = $1" (or-null reply)
                             :column)))
      (is (pomo:query "select m.sent_at = a.at from messages m, acknowledgements a
                       where m.id = $1 and a.delivery = $2"
                      (or-null reply) (or-null delivery) :single)
          "the message and the acknowledgement have the time of one transaction")
      (is (pomo:query "select (select sent_at from messages where id = $1)
                              < (select sent_at from messages where id = $2)"
                      (or-null original) (or-null reply) :single)
          "and it is not the time of the first message")
      (is (null (inbox-entries bob)) "the original is acknowledged")
      (is (equal (list (letter-plain (pomo:query "select id::text from deliveries
                                                  where message = $1"
                                                 (or-null reply) :single)
                                     reply b "pong" "jailed" "postal" original))
                 (mapcar #'entry-plain (inbox-entries alice))))
      (is (equal '(2 2 1 0 0 2) (mailbox-counts)))
      (is (hash-table-p (value-of (ask bob "reply" "delivery" delivery "text" "pong again")))
          "a reply to a delivery that is acknowledged already is a message too")
      (is (equal '(3 3 1 0 0 3) (mailbox-counts)) "and acknowledges nothing again"))))

(defun reply-line (delivery)
  (request-line "reply" (list "delivery" delivery "text" "hi")))

(test a-reply-to-a-retired-sender-or-to-a-notice-is-refused
  (with-mail (broker directory (bob b "bob") (carol c "carol"))
    (with-ending-launches (broker directory end (a "alice") (d "dave"))
      (with-greeted (directory (alice a))
        (let ((from-alice (get-field (posted alice b "alice's letter") "delivery")))
          (posted carol d "to dave")
          (retire broker end a d)
          (is (search "use ack" (check-refusal bob (reply-line from-alice) "sender-retired")))
          (is (accepted-p bob (request-line "ack" (list "deliveries" (vector from-alice)))))
          (is (= 1 (third (mailbox-counts))) "ack does what reply cannot"))
        (let ((notice (first (inbox-entries carol))))
          (is (equal "stranded-notice" (get-field notice "kind")))
          (is (search "ack" (check-refusal carol (reply-line (get-field notice "delivery"))
                                           "not-replyable"))))))))

;;; follows

(test follows-names-a-message-that-the-caller-sent-or-received
  (with-mail (broker directory (alice a "alice") (bob b "bob") (carol c "carol"))
    (let ((sent (get-field (posted alice b "sent by alice") "message"))
          (received (get-field (posted bob a "received by alice") "message"))
          (others (get-field (posted carol b "alice has nothing to do with it") "message"))
          (before (get-field (posted bob c "nor with this one") "message")))
      (flet ((follow (message text)
               (request-line "send" (send-fields b text "follows" message))))
        (is (hash-table-p (value-of (exchange alice (follow sent "f1")))))
        (is (hash-table-p (value-of (exchange alice (follow received "f2")))))
        (check-refusal alice (follow others "f3") "follows-unknown")
        (check-refusal alice (follow before "f4") "follows-unknown")
        (check-refusal alice (follow (test-uuid 9002) "f5") "follows-unknown"))
      (is (equal (list (list "f1" sent) (list "f2" received))
                 (pomo:query "select text, follows::text from messages where follows is not null
                              order by text"))
          "only the two accepted ones follow, and what they follow is stored")
      (is (equal '(6 6 0 0 0 6) (mailbox-counts))))))

(test follows-may-name-a-stranded-notice-that-the-caller-received
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (with-ending-launches (broker directory end (c "carol"))
      (posted alice c "to carol")
      (retire broker end c)
      (let ((notice (get-field (first (inbox-entries alice)) "message")))
        (posted alice b "carol has gone" "follows" notice)
        (is (equal (list notice)
                   (mapcar (lambda (entry) (get-field entry "follows")) (inbox-entries bob))))
        (check-refusal bob (request-line "send" (send-fields a "not mine" "follows" notice))
                       "follows-unknown")))))

;;; Claims

(test a-claim-needs-its-conversation-and-a-new-conversation-clears-it
  (with-mail (broker directory (bob b "bob"))
    (flet ((claim (conversation &rest fields)
             (value-of (exchange bob (request-line "self-identify"
                                                   (list* "conversation" conversation fields)))))
           (shown ()
             (find (id-text b) (items-of (get-field (value-of (ask bob "list-agents")) "agents"))
                   :key (lambda (entry) (get-field entry "launch")) :test #'equal))
           (claim-row ()
             (pomo:query "select role, refs::text, summary, conversation from claims
                          where launch = $1"
                         (id-text b) :row)))
      (let* ((early-id (next-request-id))
             (early-fields (list "conversation" (object-of "current" t) "role" "early"))
             (early (value-of (exchange bob (request-line "self-identify" early-fields
                                                          :id early-id)))))
        (is (eq nil (get-field early "applied")) "no conversation has been reported")
        (is (hash-table-p early))
        (is (equal (expected-agent b) (agent-plain (get-field early "agent"))))
        (is (equal '(0 0 0 0 0 1) (mailbox-counts)) "recorded, but no claim")
        (is (accepted-p bob (report-line "c1")))
        (is (equal (plain early)
                   (plain (value-of (exchange bob (request-line "self-identify" early-fields
                                                                :id early-id)))))
            "the retry has the first result, though a conversation exists now")
        (is (equal '(0 0 0 0 0 1) (mailbox-counts))))
      (let ((other (claim (object-of "id" "another") "role" "x")))
        (is (eq nil (get-field other "applied")) "a claim from another conversation")
        (is (hash-table-p other))
        (is (equal (expected-agent b) (agent-plain (get-field other "agent"))))
        (is (equal '(0 0 0 0 0 2) (mailbox-counts))))
      (let ((claimed (claim (object-of "id" "c1") "role" "r1" "summary" "s1"
                            "refs" (vector "a" "b"))))
        (is (eq t (get-field claimed "applied")))
        (is (equal (expected-agent b :role "r1" :refs '("a" "b") :summary "s1")
                   (agent-plain (get-field claimed "agent"))))
        (is (typep (get-field (get-field claimed "agent") "claim_age_s") '(integer 0 5)))
        (is (equal '("r1" "{a,b}" "s1" "c1") (claim-row)))
        (is (equal (agent-plain (get-field claimed "agent")) (agent-plain (shown)))
            "list-agents shows it"))
      (let ((claimed (claim (object-of "current" t) "summary" 'null)))
        (is (eq t (get-field claimed "applied")))
        (is (equal (expected-agent b :role "r1" :refs '("a" "b"))
                   (agent-plain (get-field claimed "agent")))
            "omitted keeps, null clears")
        (is (equal '("r1" "{a,b}" :null "c1") (claim-row))))
      (let ((claimed (claim (object-of "id" "c1") "role" "r2" "refs" 'null)))
        (is (eq t (get-field claimed "applied")))
        (is (equal (expected-agent b :role "r2") (agent-plain (get-field claimed "agent"))))
        (is (equal '("r2" "{}" :null "c1") (claim-row)))
        (is (equal (agent-plain (get-field claimed "agent")) (agent-plain (shown)))))
      (is (accepted-p bob (report-line "c2")))
      (is (null (claim-row)) "a new conversation clears the claim")
      (is (equal (expected-agent b) (agent-plain (shown))))
      (is (eq 'null (get-field (shown) "claim_age_s")))
      (is (eq nil (get-field (claim (object-of "id" "c1") "role" "r3") "applied"))
          "the old conversation claims nothing")
      (is (null (claim-row)))
      (is (eq t (get-field (claim (object-of "current" t) "role" "r3") "applied")))
      (is (equal '("r3" "{}" :null "c2") (claim-row))))))

;;; Keys

(test every-result-has-exactly-its-keys
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (let ((agent-keys '("claim_age_s" "confinement" "connected" "harness" "launch" "name" "refs"
                        "role" "summary" "worktree")))
      (let ((agents (value-of (ask alice "list-agents")))
            (empty (value-of (ask alice "inbox"))))
        (is (equal '("agents") (keys-of agents)))
        (is (equal agent-keys (keys-of (first (items-of (get-field agents "agents"))))))
        (is (equal '("deliveries" "more") (keys-of empty)))
        (is (equal '(0 0 0 0 0 0) (mailbox-counts)) "a read records nothing"))
      (is (accepted-p alice (report-line "c1")))
      (let ((claimed (value-of (ask alice "self-identify" "conversation" (object-of "id" "c1")
                                                          "role" "x"))))
        (is (equal '("agent" "applied") (keys-of claimed)))
        (is (equal agent-keys (keys-of (get-field claimed "agent")))))
      (let* ((one (posted alice b "one"))
             (two (posted alice b "two"))
             (entry (first (inbox-entries bob))))
        (is (equal '("delivery" "message" "wake") (keys-of one)))
        (is (equal '("deliveries" "more") (keys-of (value-of (ask bob "inbox")))))
        (is (equal '("delivery" "follows" "from" "from_confinement" "from_name" "from_project"
                     "from_retired" "kind" "message" "sent_at" "text")
                   (keys-of entry)))
        (let ((status (value-of (ask alice "status" "message" (get-field one "message")))))
          (is (equal '("deliveries" "message") (keys-of status)))
          (is (equal '("recipient" "state" "to_project" "to_retired" "wake")
                     (keys-of (first (items-of (get-field status "deliveries")))))))
        (is (equal '("message" "wake")
                   (keys-of (value-of (ask bob "reply" "delivery" (get-field one "delivery")
                                                       "text" "r")))))
        (is (equal '("acknowledged")
                   (keys-of (value-of (ask bob "ack" "deliveries"
                                               (vector (get-field two "delivery"))))))))
      (with-ending-launches (broker directory end (c "carol"))
        (posted alice c "to carol")
        (retire broker end c)
        (let ((notice (find "stranded-notice" (inbox-entries alice)
                            :key (lambda (entry) (get-field entry "kind")) :test #'equal)))
          (is (equal '("about" "delivery" "kind" "message" "recipient" "recipient_project"
                       "sent_at")
                     (keys-of notice))))))))

;;; A new run

(test a-send-retried-after-a-new-run-returns-the-first-result
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (let* ((line (request-line "send" (send-fields b "before the new run")))
           (value (value-of (exchange alice line))))
      (is (hash-table-p value))
      (register directory "alice" :run *new-run*)
      (with-client (new (socket-path a directory))
        (is (greeted-p new :run *new-run*))
        (is (equal *new-run* (column a :run)))
        (let ((content (mailbox-content)))
          (is (equal (plain value) (plain (value-of (exchange new line))))
              "replay is by launch, not by run")
          (is (equal content (mailbox-content))))
        (check-refusal alice
                       (request-line "self-identify"
                                     (list "conversation" (object-of "id" "x") "role" "late"))
                       "old-run")
        (is (hash-table-p (posted alice b "the old run can still send")))
        (is (equal '(2 2 0 0 0 2) (mailbox-counts)))))))

;;; The order and the form of an inbox

(defun insert-letter (sender recipient message delivery sent-at text)
  "Insert a message and its delivery with SQL of the test's own. SENT-AT is text."
  (pomo:execute "insert into messages (id, kind, sender, text, sent_at)
                 values ($1, 'message', $2, $3, $4::text::timestamptz)"
                message (id-text sender) text sent-at)
  (insert-delivery delivery message (id-text recipient)))

(test the-inbox-is-ordered-by-time-then-delivery-and-tells-the-time-in-utc
  (with-mail (broker directory (alice a "alice" :confinement "unjailed") (bob b "bob"))
    ;; Each row: text, message, delivery, time. The order of insertion, that of the delivery IDs,
    ;; that of the message IDs and that of the time all differ.
    (let ((rows '(("fifth" 202 4 "2026-12-20 09:15:00.456499+00")
                  ("third" 204 5 "2026-12-20 09:15:00.120000+00")
                  ("sixth" 201 1 "2026-12-20 09:16:30.000000+00")
                  ("first" 206 7 "2026-12-20 09:14:59.999000+00")
                  ("fourth" 203 9 "2026-12-20 09:15:00.456123+00")
                  ("second" 205 2 "2026-12-20 09:15:00.120000+00")))
          (order '("first" "second" "third" "fourth" "fifth" "sixth"))
          (times '("2026-12-20T09:14:59.999Z" "2026-12-20T09:15:00.120Z"
                   "2026-12-20T09:15:00.120Z" "2026-12-20T09:15:00.456Z"
                   "2026-12-20T09:15:00.456Z" "2026-12-20T09:16:30.000Z")))
      (loop for (text message delivery sent-at) in rows
            do (insert-letter a b (test-uuid message) (test-uuid delivery) sent-at text))
      (let ((expected (loop for text in order
                            for (nil message delivery) = (find text rows :key #'first
                                                                         :test #'equal)
                            collect (letter-plain (test-uuid delivery) (test-uuid message) a text
                                                  "unjailed" "postal"))))
        (flet ((check-inbox (reason)
                 (let* ((value (value-of (ask bob "inbox")))
                        (entries (items-of (get-field value "deliveries"))))
                   (is (equal '("deliveries" "more") (keys-of value)))
                   (is (eq nil (get-field value "more")))
                   (is (equal expected (mapcar #'entry-plain entries)) "~A: the order" reason)
                   (is (equal times (mapcar (lambda (entry) (get-field entry "sent_at")) entries))
                       "~A: the time" reason))))
          (check-inbox "the session's own time zone")
          (let ((pomo:*database* (postal-broker/broker::broker-store broker)))
            (pomo:execute "set time zone 'Asia/Kolkata'")
            (is (equal "Asia/Kolkata" (pomo:query "show timezone" :single))))
          (check-inbox "another time zone"))))))

;;; What the broker reads, and when

(defun call-noting-reads (broker names work)
  "Call WORK. Return the names among NAMES, functions of the store, that the broker called, and
check that it called each with the state lock held and inside a transaction."
  (let ((calls (make-notes)))
    (call-with-notes-of-calls names
                              (lambda (name &rest arguments)
                                (declare (ignore arguments))
                                (note (list name (state-lock-held-p broker)
                                            ;; They are equal in a statement of its own.
                                            (pomo:query "select now() < statement_timestamp()"
                                                        :single))
                                      calls))
                              work)
    (loop for (name locked-p in-transaction-p) in (reverse (car calls))
          do (is (and locked-p in-transaction-p) "~A: ~A, ~A" name locked-p in-transaction-p)
          collect name)))

(test each-read-set-is-read-in-the-transaction-and-under-the-lock
  (with-mail (broker directory (alice a "alice"))
    (let* ((sent (posted alice a "to myself"))
           (message (get-field sent "message"))
           (delivery (get-field sent "delivery")))
      (is (accepted-p alice (report-line "c")))
      (loop for (type fields . reads)
              in `(("send" ,(send-fields a "again" "follows" message)
                    read-request-record read-standing read-name-holder message-known-p
                    new-id new-id)
                   ("reply" ("delivery" ,delivery "text" "re")
                    read-request-record read-original read-open-wakes new-id new-id)
                   ("ack" ("deliveries" ,(vector delivery))
                    read-request-record read-deliveries read-open-wakes)
                   ("status" ("message" ,message) read-sender
                    postal-broker/store:read-status-deliveries)
                   ("inbox" () read-inbox read-open-wakes)
                   ("list-agents" () read-project-agents)
                   ("self-identify" ("conversation" ,(object-of "id" "c"))
                    read-request-record read-agent)
                   ("report-conversation" ("conversation" "c"))
                   ("report-turn" ("conversation" "c" "turn" "turn-1") read-turn-reads)
                   ("report-notice" ("deliveries" ,(vector)) read-open-wakes))
            do (is (equal reads
                          (call-noting-reads
                           broker
                           '(read-request-record read-standing read-name-holder message-known-p
                             new-id read-original read-deliveries read-sender
                             postal-broker/store:read-status-deliveries
                             read-inbox read-turn-reads read-agent
                             read-project-agents read-open-wakes read-wake-reads)
                           (lambda ()
                             (is (accepted-p alice (request-line type fields)) "~A" type))))
                   "what ~A reads" type))
      (let ((line (request-line "result"
                                (list "value" (object-of "outcome" "requested"))
                                :id (test-uuid 7777))))
        (is (equal '(read-wake-reads)
                   (call-noting-reads
                    broker
                    '(read-wake-reads)
                    (lambda ()
                      (send-line alice line)
                      (is (accepted-p alice (request-line "list-agents" '()))
                          "a result is not answered, and the next request is"))))
            "what a result reads")))))

(test only-the-check-that-retires-a-launch-reads-its-mail
  (with-mail (broker directory (alice a "alice"))
    (with-ending-launches (broker directory end (b "bob"))
      (posted alice b "pending")
      (flet ((reads-of-a-check ()
               (call-noting-reads broker '(read-undelivered read-wake-reads)
                                  (lambda () (check-launches broker)))))
        (is (equal '(read-wake-reads read-wake-reads) (reads-of-a-check)) "both live")
        (with-process (process "sleep" "60")
          (register directory "carol" :pid (sb-ext:process-pid process)))
        (is (equal '(read-wake-reads read-wake-reads) (reads-of-a-check))
            "gone, but never stored")
        (funcall end b)
        (call-with-wrapper 'delete-launch-files (constantly "the files stay")
                           (lambda ()
                             (let ((reads (reads-of-a-check)))
                               (is (= 1 (count 'read-undelivered reads)) "the retiring check")
                               (is (= 2 (count 'read-wake-reads reads))
                                   "one for each live launch: ~S" reads))
                             (is (retired-p b))
                             (is (equal '(read-wake-reads) (reads-of-a-check))
                                 "gone, but retired already")))))))

;;; Requests and checks side by side

(test a-send-that-waits-for-the-retirement-of-its-recipient-is-refused
  (with-mail (broker directory (alice a "alice"))
    (let* ((b (make-ended broker directory "bob"))
           (line (request-line "send" (send-fields b "too late")))
           (before (mailbox-content)))
      (with-held-call (retirement 'store-fact)
        (let ((check (start-check broker)))
          (await-held retirement)
          (send-line alice line)
          (await-at-state-lock broker)
          (release retirement)
          (await-end check)
          (is (refusal-p (answer-of alice) "recipient-retired" (line-id line)))))
      (is (retired-p b))
      (is (equal before (mailbox-content)) "nothing was stored")
      (is (accepted-p alice (request-line "inbox" '()))))))

(test a-send-that-the-retirement-of-its-recipient-waits-for-is-stranded
  (with-mail (broker directory (alice a "alice"))
    (let* ((b (make-ended broker directory "bob"))
           (line (request-line "send" (send-fields b "just in time"))))
      (with-held-call (sending 'store-fact)
        (send-line alice line)
        (await-held sending)
        (let ((check (start-check broker)))
          (await-at-state-lock broker)
          (release sending)
          (await-end check)))
      (let ((value (value-of (answer-of alice))))
        (is (equal '("delivery" "message" "wake") (keys-of value)) "the send succeeds")
        (is (equal "waiting" (get-field value "wake")))
        (is (retired-p b))
        (is (equal (status-plain b "stranded" "unneeded" (get-field value "message")
                                :retired t)
                   (plain (value-of (ask alice "status" "message" (get-field value "message"))))))
        (is (equal (list (get-field value "message"))
                   (mapcar (lambda (entry) (get-field entry "about")) (inbox-entries alice)))
            "the sender gets the notice")
        (is (equal '(2 2 0 1 0 1) (mailbox-counts)))))))
;;; Limits

(defparameter *text-limit* (* 64 1024) "64 KiB, the most bytes that a text may have.")
(defparameter *inbox-line-limit* (* 960 1024) "The most bytes of an answer line of inbox.")

(defun text-of-bytes (count &key (start "") (fill "x"))
  "A text of COUNT bytes: START, and then the ASCII characters of FILL again and again."
  (let ((text (make-string count)))
    (replace text start)
    (loop for index from (length start) below count
          do (setf (char text index) (char fill (mod index (length fill)))))
    text))

(defparameter *long-escapes*
  (coerce (loop for code in '(1 2 3 4 5 6 7 11 14 15 16 27 31) collect (code-char code)) 'string)
  "Control characters that JSON has no short form for, so that each takes six bytes.")

(defun repeated (count item)
  (make-string count :initial-element item))

(test each-field-passes-at-its-limit-and-is-refused-whole-above-it
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (is (accepted-p bob (report-line "c")))
    (let ((to-bob (get-field (posted alice b "reply to this") "delivery"))
          (face (code-char #x1F600))             ; one character, four bytes
          (e-acute (code-char 233)))             ; one character, two bytes
      (flet ((check-limit (client type name at-limit above-limit &rest fields)
               (is (accepted-p client (request-line type (list* name at-limit fields)))
                   "~A of ~A at its limit" name type)
               (check-refusal client (request-line type (list* name above-limit fields))
                              "field-too-long" (format nil "field too long: ~A" name))))
        ;; Bytes, not characters
        (loop for (client type . fields) in `((,alice "send" "to" ,(id-text b))
                                              (,bob "reply" "delivery" ,to-bob))
              do (apply #'check-limit client type "text"
                        (repeated (/ *text-limit* 2) e-acute)
                        (format nil "~Ax" (repeated (/ *text-limit* 2) e-acute))
                        fields))
        ;; Characters, not bytes
        (let ((conversation (object-of "current" t)))
          (loop for (name at-limit above-limit)
                  in (list (list "role" (repeated 64 face) (repeated 65 face))
                           (list "summary" (repeated 200 face) (repeated 201 face))
                           (list "refs"
                                 (make-array 16 :initial-element (repeated 200 face))
                                 (vector "short" (repeated 201 face)))
                           (list "refs" (vector) (make-array 17 :initial-element "short")))
                do (check-limit bob "self-identify" name at-limit above-limit
                                "conversation" conversation)))
        (let ((ids (loop for number from 1 to 101 collect (test-uuid number))))
          (dolist (id ids)
            (insert-letter a b id id "2026-12-20 09:00:00+00" "one of many"))
          (check-limit bob "ack" "deliveries" (coerce (rest ids) 'vector) (coerce ids 'vector))
          (is (member (first ids) (pending-delivery-ids) :test #'equal)
              "the ack above the limit acknowledges none"))))))

(defun read-inbox-line (client)
  "The value of an inbox request, once its whole answer line has at most 960 KiB."
  (send-line client (request-line "inbox" '()))
  (let ((line (receive client)))
    (is (<= (length (sb-ext:string-to-octets line :external-format :utf-8)) *inbox-line-limit*))
    (value-of (com.inuoe.jzon:parse line))))

(defun read-whole-inbox (client)
  "Read the inbox and acknowledge what it shows, until nothing is left out. Return the texts that
each read showed, in order."
  (loop for value = (read-inbox-line client)
        for entries = (items-of (get-field value "deliveries"))
        collect (mapcar (lambda (entry) (get-field entry "text")) entries)
        do (is (accepted-p client (request-line "ack" (list "deliveries"
                                                            (coerce (entry-ids entries) 'vector)))))
        while (and entries (eq t (get-field value "more")))
        finally (is (eq nil (get-field value "more")) "the last read leaves nothing out")))

(defun check-whole-inbox (sender recipient to texts counts)
  "Check that TEXTS, sent in turn to the launch TO, come in reads of COUNTS entries, in order and
unchanged."
  (dolist (text texts)
    (posted sender to text))
  (let ((reads (read-whole-inbox recipient)))
    (is (equal counts (mapcar #'length reads)))
    (is-true (equal texts (apply #'append reads)) "a text is lost, changed or out of order")
    (is (null (inbox-entries recipient)))))

(test an-inbox-shows-fifty-deliveries-and-tells-that-there-are-more
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (let ((texts (loop for number from 1 to 51 collect (format nil "letter ~D" number))))
      (check-whole-inbox alice bob b texts '(50 1))
      (check-whole-inbox alice bob b (rest texts) '(50)))))

(test an-inbox-answer-has-at-most-960-kib
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    ;; Twenty messages of 64 KiB: fourteen fit.
    (check-whole-inbox alice bob b
                       (loop for number from 1 to 20
                             collect (text-of-bytes *text-limit* :start (format nil "~D " number)))
                       '(14 6))
    ;; Three of 64 KiB of control characters, each six times as long in JSON: two fit.
    (check-whole-inbox alice bob b
                       (loop for number from 1 to 3
                             collect (text-of-bytes *text-limit* :start (format nil "~D" number)
                                                                 :fill *long-escapes*))
                       '(2 1))))

(test a-message-of-control-characters-is-read-whole
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (check-whole-inbox alice bob b (list (text-of-bytes *text-limit* :fill *long-escapes*)) '(1))))

;;; The log

(test the-log-keeps-the-size-of-mail-and-none-of-its-text
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice"))
          (b (make-live broker directory "bob"))
          (question "zebra né quagga")          ; 16 bytes
          (answer "walrus"))
      (with-greeted (directory (alice a) (bob b))
        (setf (car log) '())
        (let ((delivery (get-field (posted alice b question) "delivery")))
          (is (accepted-p bob (request-line "reply" (list "delivery" delivery "text" answer)))))
        (let ((lines (reverse (car log))))
          (flet ((check-line (fact launch &rest texts)
                   (is (find-if (lambda (line)
                                  (apply #'logged-p line fact (id-text launch) texts))
                                lines)
                       "no line of ~A: ~S" fact lines)))
            (check-line "message-sent" a "text=<16 bytes>")
            (check-line "message-sent" b "text=<6 bytes>")
            (check-line "request-recorded" a "type=\"send\"" "content=<" "result=<" "bytes>")
            (check-line "request-recorded" b "type=\"reply\"" "content=<" "result=<" "bytes>"))
          (dolist (word '("zebra" "quagga" "walrus"))
            (is (notany (lambda (line) (search word line)) lines) "the log holds ~A" word)))))))

;;; Failures inside a transaction

(test a-send-that-fails-after-its-first-write-leaves-nothing
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (let ((line (request-line "send" (send-fields b "hello"))))
      (call-with-failure 'store-fact
                         (lambda ()
                           (is (refusal-p (exchange alice line) "internal" (line-id line)))))
      (is (equal '(0 0 0 0 0 0) (mailbox-counts)) "no message, delivery or request")
      (is (value-of (exchange alice line)) "the same request then succeeds")
      (is (equal '(1 1 0 0 0 1) (mailbox-counts))))))

(test a-retirement-that-fails-after-its-first-write-strands-nothing
  (with-mail (broker directory (alice a "alice"))
    (with-ending-launches (broker directory end (b "bob"))
      (let ((delivery (get-field (posted alice b "hello") "delivery"))
            (before (mailbox-content)))
        (funcall end b)
        (call-with-failure 'store-fact (lambda () (check-launches broker)))
        (is (live-p b) "the launch did not retire")
        (is (equal (list delivery) (pending-delivery-ids)))
        (is (equal before (mailbox-content)))
        (is (accepted-p alice (request-line "send" (send-fields a "to myself"))))
        (retire broker end b)
        (is (equal '(3 3 0 1 0 2) (mailbox-counts)) "the next check strands the delivery")))))

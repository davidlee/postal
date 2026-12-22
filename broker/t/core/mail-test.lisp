;;;; The mailbox rules of broker/core/mail.lisp. A case is a request, the reads that the broker made
;;;; for it, and the whole outcome: (:refused CODE MESSAGE), or (:accepted BODIES VALUE).

(in-package #:postal-broker/core/tests)
(in-suite :core)

(defparameter *caller-launch* "postal.2@1707857-1797296380"
  "The launch whose input is decided. It is the launch of the decide tests, too.")
(defparameter *other-launch* "scout@1707950-1797296450")
(defparameter *ghost-launch* "ghost@1-2" "A launch that was never registered.")
(defparameter *name-holder* "worker@1707999-1797299999"
  "A live launch that holds the name of *PEER-LAUNCH* now.")
(defparameter *new-message* "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1")
(defparameter *new-delivery* "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2")
(defparameter *followed-message* "5a1c7e93-d0b4-4e28-a7f1-3c6b9d2e8f40")
(defparameter *stored-result-text* "{\"message\":\"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1\"}"
  "A result that a record holds, which no read would give now.")

(defparameter *conflict-message* "this ID was used for another request")
(defparameter *follows-message* "follows is not a message that this launch sent or received")
(defparameter *not-yours-message*
  "a delivery or message that this request names is not of this launch")
(defparameter *not-replyable-message* "a stranded notice cannot be replied to; use ack")
(defparameter *sender-retired-message*
  "the sender of this message has retired, so there is no one to reply to; use ack")
(defparameter *old-run-message* "a later run has started in this launch")

(defun name-reused-message (name)
  (format nil "a live launch now holds the name ~A, and the message is not sent to it" name))

(defun no-such-launch-message (launch)
  (format nil "no launch was ever registered with the ID ~A" launch))

(defun recipient-retired-message (launch)
  (format nil "the launch ~A has retired" launch))

;;; Requests, reads and records

(defun numbered-uuid (number)
  (car (last (distinct-uuids number))))

(defun json-copy (object)
  "A JSON object equal to OBJECT, and not the same one."
  (read-object (utf8-octets (com.inuoe.jzon:stringify object))))

(defun mail-caller (&key (address *caller-launch*) (conversation *conversation*)
                         (run *run-uuid*) (turn nil) (sends 0) (send-cap nil)
                         (counted-p t))
  (make-caller address run conversation turn sends send-cap counted-p))

(defun mail-request (kind &rest names-and-raws)
  "The request that READ-MESSAGE makes of KIND, with fields set to JSON texts."
  (read-message kind :set (apply #'raw-fields names-and-raws)))

(defun human-mail-request (kind &rest names-and-raws)
  "The request that READ-MESSAGE makes of KIND on the human socket, with fields set."
  (read-message kind :owner :human :role :human
                :set (apply #'raw-fields names-and-raws)))

(defun request-type-name (request)
  (string-downcase (symbol-name (type-of request))))

(defun candidate (&key (id *delivery-uuid*) (at "2026-12-20T09:15:00.123Z")
                       (direction :from) (party *peer-launch*))
  "A candidate for the ambiguous-id message."
  (make-candidate :id id :at at :direction direction :party party))

(defun send-reads (&key record (recipient :live) name-holder follows-known-p holders
                     follows-candidates (message *new-message*) (delivery *new-delivery*)
                     rally (rally-reads (make-rally-reads)))
  (make-send-reads :record record :recipient recipient :name-holder name-holder
                   :follows-known-p follows-known-p :holders holders
                   :follows-candidates follows-candidates
                   :message message :delivery delivery :rally rally :rally-reads rally-reads))

(defun mail-original (&key (id *delivery-uuid*) (recipient *caller-launch*) (state :pending)
                        (message *message-uuid*) (kind "message") (sender *peer-launch*)
                        (sender-standing :live) wake reply-p replied-p)
  (make-original :id id :recipient recipient :state state :wake wake :message message :kind kind
                 :sender sender :sender-standing sender-standing
                 :reply-p reply-p :replied-p replied-p))

(defun reply-reads (&key record original open-wakes candidates (message *new-message*)
                      (delivery *new-delivery*) rally (rally-reads (make-rally-reads)))
  (make-reply-reads :record record :original original :open-wakes open-wakes
                    :candidates candidates :message message :delivery delivery
                    :rally rally :rally-reads rally-reads))

(defun mail-agent (&rest changes)
  "The agent that a claim finds, with CHANGES to what it says."
  (apply #'make-agent
         (append changes
                 (list :launch *caller-launch* :harness "claude"
                       :worktree "/home/user/work/postal" :confinement "jailed"
                       :connected-p t :role "old role" :refs '("old-ref")
                       :summary "old summary" :claim-age 7
                       :project "postal" :retired-p nil))))

(defun agent-text (&key (role "\"old role\"") (refs "[\"old-ref\"]")
                     (summary "\"old summary\"") (claim-age "7"))
  "The JSON of the agent of MAIL-AGENT, with the JSON texts given in place of its claims."
  (format nil "{\"launch\":\"postal.2@1707857-1797296380\",\"name\":\"postal.2\",
  \"harness\":\"claude\",\"worktree\":\"/home/user/work/postal\",\"confinement\":\"jailed\",
  \"connected\":true,\"role\":~A,\"refs\":~A,\"summary\":~A,\"claim_age_s\":~A}"
          role refs summary claim-age))

(defun self-reads (&key record (run *run-uuid*) (agent (mail-agent)))
  (make-self-identify-reads :record record :run run :agent agent))

(defun mail-reads (kind &rest plist)
  "The reads of a request of KIND, from the keywords of its constructor."
  (ecase kind
    (:send (apply #'send-reads plist))
    (:reply (apply #'reply-reads plist))
    (:ack (destructuring-bind (&key record deliveries open-wakes candidates rally) plist
            (make-ack-reads :record record :deliveries deliveries :open-wakes open-wakes
                            :candidates candidates :rally rally)))
    (:status (destructuring-bind (&key sender deliveries candidates) plist
               (make-status-reads :sender sender :deliveries deliveries
                                  :candidates candidates)))
    (:inbox (destructuring-bind (&key pending open-wakes) plist
              (make-inbox-reads pending open-wakes)))
    (:list-agents (destructuring-bind (&key agents) plist
                    (make-list-agents-reads agents)))
    (:self-identify (apply #'self-reads plist))))

(defun mail-record (type content)
  (make-request-record type content (json-value *stored-result-text*)))

;;; Open wakes and what seeing them gives

(defun numbered-uuids (&rest numbers)
  (mapcar #'numbered-uuid numbers))

(defun open-wake (number &rest options)
  "An open wake of the NUMBERth delivery. OPTIONS are those of WAKE-FIXTURE."
  (apply #'wake-fixture (numbered-uuid number) options))

(defun seen-bodies (seen &optional unneeded)
  "The bodies of seeing the deliveries SEEN, of which those UNNEEDED had a wake that waited."
  (cons `(:mail-seen :deliveries ,seen)
        (and unneeded `((:wakes-changed :status :unneeded :deliveries ,unneeded)))))

;;; Comparing the whole outcome. A JSON object that a body is expected to hold is JSON text in it.

(defun body-matches-p (expected actual)
  "True when the fact body ACTUAL is EXPECTED, key by key and in order. Where EXPECTED holds a
JSON object, ACTUAL holds the object as JSON text."
  (and (listp actual)
       (= (length expected) (length actual))
       (every (lambda (want got)
                (if (hash-table-p want)
                    (and (stringp got) (json-equal want (read-object (utf8-octets got))))
                    (equal want got)))
              expected actual)))

(defun bodies-match-p (expected actual)
  (and (listp actual)
       (= (length expected) (length actual))
       (every #'body-matches-p expected actual)))

(defun recorded-body (request value)
  "The last body of a request of a recorded type that was answered with VALUE."
  (list :request-recorded :request (request-id request) :type (request-type-name request)
        :content (recorded-request-content request) :result value))

(defun expect-refused (caller request reads code message label)
  (is (equal (list :refused code message) (answer-mail caller request reads))
      "~A" label))

(defun expect-accepted (caller request reads bodies value-text label)
  "The answer is :accepted, with BODIES, then the record of REQUEST if its type has one,
and the value that the JSON text VALUE-TEXT says."
  (let* ((value (json-value value-text))
         (expected (append bodies
                           (and (typep request 'recorded-request)
                                (list (recorded-body request value)))))
         (outcome (answer-mail caller request reads)))
    (is (and (listp outcome) (= 3 (length outcome)) (eq :accepted (first outcome)))
        "~A gave ~S" label outcome)
    (when (and (listp outcome) (= 3 (length outcome)) (eq :accepted (first outcome)))
      (destructuring-bind (actual-bodies actual-value) (rest outcome)
        (is (bodies-match-p expected actual-bodies) "~A: bodies ~S" label actual-bodies)
        (is (and (hash-table-p actual-value)
                 (eq 'equal (hash-table-test actual-value))
                 (json-equal value actual-value))
            "~A: the value is not ~A" label (subseq value-text 0 (min 200 (length value-text))))))))

(defun expect-accepted-rows (rows)
  "ROWS are (label kind request reads-plist bodies value-text &optional caller)."
  (loop for (label kind request plist bodies value-text caller) in rows
        do (expect-accepted (or caller (mail-caller)) request (apply #'mail-reads kind plist)
                            bodies value-text label)))

(defun expect-refusal-rows (rows)
  "ROWS are (label kind request reads-plist code message). Each is refused with its code and
message and no body. A record of the request's type and other content then gives
request-conflict, and one of its content gives its result with no body: the record beats every rule
after it."
  (dolist (row rows)
    (destructuring-bind (label kind request plist code message) row
      (flet ((answer-with (record)
               (answer-mail (mail-caller) request
                            (apply #'mail-reads kind
                                   (if record (list* :record record plist) plist)))))
        (is (equal (list :refused code message) (answer-with nil)) "~A" label)
        (when (typep request 'recorded-request)
          (let ((type (request-type-name request)))
            (is (equal (list :refused :request-conflict *conflict-message*)
                       (answer-with (mail-record type (json-value "{\"other\":1}"))))
                "~A, with a record of other content" label)
            (let ((outcome (answer-with
                            (mail-record type (json-copy (recorded-request-content request))))))
              (is (and (listp outcome) (= 3 (length outcome)) (eq :accepted (first outcome))
                       (null (second outcome))
                       (json-equal (json-value *stored-result-text*) (third outcome)))
                  "~A, with a record of its content: ~S" label outcome))))))))

;;; send

(defun sent-body (&key (recipient *peer-launch*) (text "Please review.") quiet follows
                    (wake (not quiet)))
  `(:message-sent :message ,*new-message* :kind "message" :text ,text :quiet ,quiet
                  :follows ,follows :delivery ,*new-delivery* :recipient ,recipient
                  :reply-to nil :wake ,wake))

(defun sent-bodies (&rest arguments)
  "The bodies of an accepted send at the start of a turn: the message, then the count."
  (list (apply #'sent-body arguments) '(:send-counted :sends 1)))

(defun sent-value (&optional (wake "waiting"))
  "The value of an accepted send, whose \"wake\" is the string WAKE."
  (format nil "{\"message\":\"~A\",\"delivery\":\"~A\",\"wake\":\"~A\"}"
          *new-message* *new-delivery* wake))

(test a-send-is-accepted-with-its-facts
  (let ((texts (format nil "a~Cb~%c~Cd ~A~A" #\Tab (code-char 1) (chars #xE9) (chars #x1F600))))
    (expect-accepted-rows
     `(("a live recipient" :send ,(mail-request :send) (:recipient :live)
        ,(sent-bodies) ,(sent-value))
       ("quiet, and following a message that the caller knows"
        :send ,(mail-request :send "quiet" "true" "follows" (json-string *followed-message*))
        (:recipient :live :follows-known-p t)
        ,(sent-bodies :quiet t :follows *followed-message*) ,(sent-value "quiet"))
       ("a name that another live launch holds means nothing to a live recipient"
        :send ,(mail-request :send) (:recipient :live :name-holder ,*name-holder*)
        ,(sent-bodies) ,(sent-value))
       ("a launch writes to itself"
        :send ,(mail-request :send "to" (json-string *caller-launch*)) (:recipient :live)
        ,(sent-bodies :recipient *caller-launch*) ,(sent-value))
       ("the text is kept exactly"
        :send ,(mail-request :send "text" (json-string texts)) (:recipient :live)
        ,(sent-bodies :text texts) ,(sent-value))
       ("the human, who is quiet and still counted for the sender"
        :send ,(mail-request :send "to" "\"human\"") (:recipient :live)
        ,(sent-bodies :recipient "human" :wake nil) ,(sent-value "quiet"))))))

(defun send-refusal-rows ()
  "Each rule of send fails alone, and then together with each rule after it."
  (let ((human-follows (mail-request :send "to" "\"human\"" "follows"
                                     (json-string *followed-message*)))
        (to-peer (mail-request :send))
        (peer-follows (mail-request :send "follows" (json-string *followed-message*)))
        (to-ghost (mail-request :send "to" (json-string *ghost-launch*)))
        (ghost-follows (mail-request :send "to" (json-string *ghost-launch*)
                                     "follows" (json-string *followed-message*)))
        (reused (name-reused-message "worker"))
        (retired (recipient-retired-message *peer-launch*)))
    `(("human, though follows is unknown"
       :send ,human-follows (:recipient :live)
       :follows-unknown ,*follows-message*)
      ("not stored" :send ,to-ghost (:recipient nil)
       :no-such-launch ,(no-such-launch-message *ghost-launch*))
      ("not stored, and a live launch holds the name"
       :send ,to-peer (:recipient nil :name-holder ,*name-holder*) :name-reused ,reused)
      ("not stored, though follows is unknown"
       :send ,ghost-follows (:recipient nil)
       :no-such-launch ,(no-such-launch-message *ghost-launch*))
      ("not stored with a name held, though follows is unknown"
       :send ,peer-follows (:recipient nil :name-holder ,*name-holder*) :name-reused ,reused)
      ("retired" :send ,to-peer (:recipient :retired) :recipient-retired ,retired)
      ("retired, and a live launch holds the name"
       :send ,to-peer (:recipient :retired :name-holder ,*name-holder*) :name-reused ,reused)
      ("retired, though follows is unknown"
       :send ,peer-follows (:recipient :retired) :recipient-retired ,retired)
      ("retired with a name held, though follows is unknown"
       :send ,peer-follows (:recipient :retired :name-holder ,*name-holder*)
       :name-reused ,reused)
      ("follows is unknown" :send ,peer-follows (:recipient :live)
       :follows-unknown ,*follows-message*)
      ("follows is unknown, and a name is held"
       :send ,peer-follows (:recipient :live :name-holder ,*name-holder*)
       :follows-unknown ,*follows-message*))))

;; Where several rules fail, the first in order answers.
(test each-send-rule-refuses-and-the-first-in-order-answers
  (expect-refusal-rows (send-refusal-rows)))

;;; reply

(defun reply-value (&optional (wake "waiting"))
  "The value of an accepted reply, whose \"wake\" is the string WAKE."
  (format nil "{\"message\":\"~A\",\"wake\":\"~A\"}" *new-message* wake))

(defun replied-body (&key (wake t))
  "The message to the peer that sent *MESSAGE-UUID*, in reply to *DELIVERY-UUID*."
  `(:message-sent :message ,*new-message* :kind "message" :text "Thanks." :quiet nil
                  :follows ,*message-uuid* :delivery ,*new-delivery* :recipient ,*peer-launch*
                  :reply-to ,*delivery-uuid* :wake ,wake))

(test a-reply-is-a-message-to-the-sender-and-acknowledges-a-pending-delivery
  (let ((reply (mail-request :reply)))
    (expect-accepted-rows
     `(("pending" :reply ,reply (:original ,(mail-original))
        (,(replied-body) (:delivery-acknowledged :delivery ,*delivery-uuid*))
        ,(reply-value))
       ("acknowledged" :reply ,reply (:original ,(mail-original :state :acknowledged))
        (,(replied-body)) ,(reply-value))
       ("stranded" :reply ,reply (:original ,(mail-original :state :stranded))
        (,(replied-body)) ,(reply-value))))))

(defparameter *reply-wake-table*
  '((nil nil t "waiting") (t nil nil "quiet") (nil t nil "quiet") (t t nil "quiet"))
  "Rows (reply-p replied-p wake word): whether a reply wakes, by whether the delivery replied to
is a reply and has been replied to. WAKE is the :wake of the fact and WORD the \"wake\" of the
value.")

(test the-fact-of-a-reply-names-the-delivery-and-not-the-message
  (expect-accepted
   (mail-caller) (mail-request :reply "delivery" (json-string (numbered-uuid 7)))
   (reply-reads :original (mail-original :id (numbered-uuid 7) :message (numbered-uuid 8)))
   `((:message-sent :message ,*new-message* :kind "message" :text "Thanks." :quiet nil
                    :follows ,(numbered-uuid 8) :delivery ,*new-delivery*
                    :recipient ,*peer-launch* :reply-to ,(numbered-uuid 7) :wake t)
     (:delivery-acknowledged :delivery ,(numbered-uuid 7)))
   (reply-value) "a delivery and a message with other IDs"))

(test a-reply-sees-the-delivery-replied-to-and-no-other
  (let ((reply (mail-request :reply))
        (delivery (list *delivery-uuid*))
        (acknowledged `(:delivery-acknowledged :delivery ,*delivery-uuid*)))
    (expect-accepted-rows
     `(("a waiting wake of the delivery, and one of another"
        :reply ,reply
        (:original ,(mail-original :wake :waiting)
         :open-wakes (,(open-wake 1) ,(wake-fixture *delivery-uuid*) ,(open-wake 2)))
        (,(replied-body) ,acknowledged ,@(seen-bodies delivery delivery))
        ,(reply-value))
       ("acknowledged before"
        :reply ,reply
        (:original ,(mail-original :state :acknowledged :wake :waiting)
         :open-wakes (,(wake-fixture *delivery-uuid*)))
        (,(replied-body) ,@(seen-bodies delivery delivery))
        ,(reply-value))
       ("a wake that was requested"
        :reply ,reply
        (:original ,(mail-original :wake :requested)
         :open-wakes (,(wake-fixture *delivery-uuid* :status :requested :attempts 1)))
        (,(replied-body) ,acknowledged ,@(seen-bodies delivery))
        ,(reply-value))
       ("a wake that is seen already"
        :reply ,reply
        (:original ,(mail-original :wake :attempting)
         :open-wakes (,(wake-fixture *delivery-uuid* :status :attempting :attempts 1
                                                     :seen-p t)))
        (,(replied-body) ,acknowledged)
        ,(reply-value))
       ("only wakes of other deliveries"
        :reply ,reply
        (:original ,(mail-original) :open-wakes (,(open-wake 1) ,(open-wake 2)))
        (,(replied-body) ,acknowledged)
        ,(reply-value))))))

(defun reply-refusal-rows (&key replied-p)
  "Each rule of reply fails alone, and then together with each rule after it."
  (let ((reply (mail-request :reply)))
    `(("no such delivery" :reply ,reply (:original nil) :not-yours ,*not-yours-message*)
      ("a delivery of another launch"
       :reply ,reply
       (:original ,(mail-original :recipient *other-launch* :replied-p replied-p))
       :not-yours ,*not-yours-message*)
      ("a notice" :reply ,reply
       (:original ,(mail-original :kind "stranded-notice" :sender nil
                                  :sender-standing nil :replied-p replied-p))
       :not-replyable ,*not-replyable-message*)
      ("a retired sender" :reply ,reply
       (:original ,(mail-original :sender-standing :retired :replied-p replied-p))
       :sender-retired ,*sender-retired-message*)
      ("a notice of another launch"
       :reply ,reply
       (:original ,(mail-original :recipient *other-launch* :kind "stranded-notice"
                                  :sender nil :sender-standing nil :replied-p replied-p))
       :not-yours ,*not-yours-message*)
      ("a delivery of another launch, whose sender retired"
       :reply ,reply
       (:original ,(mail-original :recipient *other-launch* :sender-standing :retired
                                  :replied-p replied-p))
       :not-yours ,*not-yours-message*)
      ("a notice that names a retired sender"
       :reply ,reply
       (:original ,(mail-original :kind "stranded-notice" :sender-standing :retired
                                  :replied-p replied-p))
       :not-replyable ,*not-replyable-message*)
      ("a notice of another launch that names a retired sender"
       :reply ,reply
       (:original ,(mail-original :recipient *other-launch* :kind "stranded-notice"
                                  :sender-standing :retired :replied-p replied-p))
       :not-yours ,*not-yours-message*))))

(test each-reply-rule-refuses-and-the-first-in-order-answers
  (expect-refusal-rows (reply-refusal-rows)))

;;; ack

(defun owned (number &optional (state :pending) wake)
  "A delivery to the caller. Its ID is NUMBER's."
  (make-stored-delivery (numbered-uuid number) *caller-launch* state wake))

(defun foreign (number)
  (make-stored-delivery (numbered-uuid number) *other-launch* :pending nil))

(defun ack-request (&rest numbers)
  (mail-request :ack "deliveries" (json-strings (mapcar #'numbered-uuid numbers))))

(defun acknowledged-body (number)
  `(:delivery-acknowledged :delivery ,(numbered-uuid number)))

(defun acknowledged-value (&rest numbers)
  (format nil "{\"acknowledged\":~A}" (json-strings (mapcar #'numbered-uuid numbers))))

(test an-ack-acknowledges-each-pending-delivery-once-in-the-order-asked
  (expect-accepted-rows
   `(("none" :ack ,(ack-request) (:deliveries ()) () ,(acknowledged-value))
     ("two, which the reads give in another order"
      :ack ,(ack-request 1 2) (:deliveries (,(owned 2) ,(owned 1)))
      (,(acknowledged-body 1) ,(acknowledged-body 2)) ,(acknowledged-value 1 2))
     ("in an order that is not sorted"
      :ack ,(ack-request 3 1) (:deliveries (,(owned 1) ,(owned 3)))
      (,(acknowledged-body 3) ,(acknowledged-body 1)) ,(acknowledged-value 3 1))
     ("an ID twice"
      :ack ,(ack-request 1 1 2) (:deliveries (,(owned 1) ,(owned 2)))
      (,(acknowledged-body 1) ,(acknowledged-body 2)) ,(acknowledged-value 1 2))
     ("an ID again after another, which keeps its first place"
      :ack ,(ack-request 1 2 1) (:deliveries (,(owned 1) ,(owned 2)))
      (,(acknowledged-body 1) ,(acknowledged-body 2)) ,(acknowledged-value 1 2))
     ("one that was acknowledged before is in the value and has no body"
      :ack ,(ack-request 1 2 3) (:deliveries (,(owned 1) ,(owned 2 :acknowledged) ,(owned 3)))
      (,(acknowledged-body 1) ,(acknowledged-body 3)) ,(acknowledged-value 1 2 3))
     ("only one that was acknowledged before"
      :ack ,(ack-request 1) (:deliveries (,(owned 1 :acknowledged)))
      () ,(acknowledged-value 1)))))

(test an-ack-with-a-delivery-that-is-not-the-callers-acknowledges-nothing
  (expect-refusal-rows
   (loop for (label ids deliveries)
           in `(("one that is not stored" (1 2) (,(owned 1)))
                ("only one that is not stored" (1) ())
                ("one of another launch first" (4 1 2) (,(foreign 4) ,(owned 1) ,(owned 2)))
                ("one of another launch in the middle"
                 (1 4 2) (,(owned 1) ,(foreign 4) ,(owned 2)))
                ("one of another launch last" (1 2 4) (,(owned 1) ,(owned 2) ,(foreign 4)))
                ("only one of another launch" (4) (,(foreign 4))))
         collect `(,label :ack ,(apply #'ack-request ids) (:deliveries ,deliveries)
                          :not-yours ,*not-yours-message*))))

;; The ack of a delivery sees it, whatever its state, once, and in the order of the open wakes.
(test an-ack-sees-the-deliveries-that-it-names-and-no-other
  (expect-accepted-rows
   `(("a pending delivery whose wake waits"
      :ack ,(ack-request 1)
      (:deliveries (,(owned 1 :pending :waiting)) :open-wakes (,(open-wake 1)))
      (,(acknowledged-body 1) ,@(seen-bodies (numbered-uuids 1) (numbered-uuids 1)))
      ,(acknowledged-value 1))
     ("an ID twice"
      :ack ,(ack-request 1 1)
      (:deliveries (,(owned 1 :pending :waiting)) :open-wakes (,(open-wake 1)))
      (,(acknowledged-body 1) ,@(seen-bodies (numbered-uuids 1) (numbered-uuids 1)))
      ,(acknowledged-value 1))
     ("one that was acknowledged before"
      :ack ,(ack-request 1)
      (:deliveries (,(owned 1 :acknowledged :waiting)) :open-wakes (,(open-wake 1)))
      ,(seen-bodies (numbered-uuids 1) (numbered-uuids 1))
      ,(acknowledged-value 1))
     ("one of two wakes"
      :ack ,(ack-request 1)
      (:deliveries (,(owned 1 :pending :waiting)) :open-wakes (,(open-wake 1) ,(open-wake 2)))
      (,(acknowledged-body 1) ,@(seen-bodies (numbered-uuids 1) (numbered-uuids 1)))
      ,(acknowledged-value 1))
     ("two, in the order of the wakes and not of the request"
      :ack ,(ack-request 3 1)
      (:deliveries (,(owned 1 :pending :waiting) ,(owned 3 :pending :waiting))
       :open-wakes (,(open-wake 1) ,(open-wake 2) ,(open-wake 3)))
      (,(acknowledged-body 3) ,(acknowledged-body 1)
       ,@(seen-bodies (numbered-uuids 1 3) (numbered-uuids 1 3)))
      ,(acknowledged-value 3 1))
     ("a wake that was requested"
      :ack ,(ack-request 1)
      (:deliveries (,(owned 1 :pending :requested))
       :open-wakes (,(open-wake 1 :status :requested :attempts 1)))
      (,(acknowledged-body 1) ,@(seen-bodies (numbered-uuids 1)))
      ,(acknowledged-value 1))
     ("a wake that is seen already"
      :ack ,(ack-request 1)
      (:deliveries (,(owned 1 :pending :attempting))
       :open-wakes (,(open-wake 1 :status :attempting :attempts 1 :seen-p t)))
      (,(acknowledged-body 1))
      ,(acknowledged-value 1))
     ("no delivery named"
      :ack ,(ack-request) (:deliveries () :open-wakes (,(open-wake 1)))
      () ,(acknowledged-value)))))

;;; A refusal and a retry see nothing

(test a-refusal-sees-nothing-whatever-open-wakes-it-has
  (let ((delivery-wake (wake-fixture *delivery-uuid*))
        (reply (mail-request :reply)))
    (expect-refusal-rows
     `(("a reply to nothing" :reply ,reply (:original nil :open-wakes (,delivery-wake))
        :not-yours ,*not-yours-message*)
       ("a reply to a delivery of another launch"
        :reply ,reply
        (:original ,(mail-original :recipient *other-launch* :wake :waiting)
         :open-wakes (,delivery-wake))
        :not-yours ,*not-yours-message*)
       ("a reply to a notice"
        :reply ,reply
        (:original ,(mail-original :kind "stranded-notice" :sender nil :sender-standing nil
                                   :wake :waiting)
         :open-wakes (,delivery-wake))
        :not-replyable ,*not-replyable-message*)
       ("a reply to a retired sender"
        :reply ,reply
        (:original ,(mail-original :sender-standing :retired :wake :waiting)
         :open-wakes (,delivery-wake))
        :sender-retired ,*sender-retired-message*)
       ("an ack with a delivery of another launch"
        :ack ,(ack-request 1 4)
        (:deliveries (,(owned 1 :pending :waiting) ,(foreign 4))
         :open-wakes (,(open-wake 1) ,(open-wake 4)))
        :not-yours ,*not-yours-message*)
       ("an ack with a delivery that is not stored"
        :ack ,(ack-request 1 2)
        (:deliveries (,(owned 1 :pending :waiting)) :open-wakes (,(open-wake 1) ,(open-wake 2)))
        :not-yours ,*not-yours-message*)))))

(test a-retry-sees-nothing-and-answers-with-what-it-recorded
  (loop for (label kind request plist)
          in `(("a reply" :reply ,(mail-request :reply)
                (:original ,(mail-original :wake :waiting)
                 :open-wakes (,(wake-fixture *delivery-uuid*))))
               ("an ack" :ack ,(ack-request 1)
                (:deliveries (,(owned 1 :pending :waiting)) :open-wakes (,(open-wake 1)))))
        for type = (request-type-name request)
        do (flet ((answer-with (content)
                    (answer-mail (mail-caller) request
                                 (apply #'mail-reads kind
                                        :record (mail-record type content) plist))))
             (let ((outcome (answer-with (json-copy (recorded-request-content request)))))
               (is (and (listp outcome) (= 3 (length outcome)) (eq :accepted (first outcome))
                        (null (second outcome))
                        (json-equal (json-value *stored-result-text*) (third outcome)))
                   "~A, a record of its content: ~S" label outcome))
             (is (equal (list :refused :request-conflict *conflict-message*)
                        (answer-with (json-value "{\"other\":1}")))
                 "~A, a record of other content" label))))

(test the-record-of-a-retry-decides-wake
  (loop for (label kind request plist quiet-value waiting-value)
          in `(("a quiet send that a record has as waiting" :send
                ,(mail-request :send "quiet" "true") (:recipient :live)
                ,(sent-value "quiet") ,(sent-value))
               ("a reply to a delivery that has been replied to since" :reply
                ,(mail-request :reply) (:original ,(mail-original :replied-p t))
                ,(reply-value "quiet") ,(reply-value)))
        for record = (make-request-record (request-type-name request)
                                          (json-copy (recorded-request-content request))
                                          (json-value waiting-value))
        for fresh = (answer-mail (mail-caller) request (apply #'mail-reads kind plist))
        for replay = (answer-mail (mail-caller) request
                                  (apply #'mail-reads kind :record record plist))
        do (is (and (eq :accepted (first fresh))
                    (json-equal (json-value quiet-value) (third fresh)))
               "~A, without a record: ~S" label fresh)
           (is (and (eq :accepted (first replay)) (null (second replay))
                    (json-equal (json-value waiting-value) (third replay)))
               "~A, with the record: ~S" label replay)))

;;; status

(test a-status-gives-the-deliveries-in-the-order-read
  (let ((request (mail-request :status)))
    (expect-accepted-rows
     `(("three states"
        :status ,request
        (:sender ,*caller-launch*
         :deliveries (,(make-status-delivery
                        :id (numbered-uuid 3) :recipient *peer-launch* :state :pending
                        :wake nil :recipient-project "postal" :recipient-retired-p nil)
                      ,(make-status-delivery
                        :id (numbered-uuid 1) :recipient *other-launch* :state :acknowledged
                        :wake nil :recipient-project "scout" :recipient-retired-p nil)
                      ,(make-status-delivery
                        :id (numbered-uuid 2) :recipient *ghost-launch* :state :stranded
                        :wake nil :recipient-project nil :recipient-retired-p t)))
        ()
        ,(format nil "{\"message\":\"~A\",\"deliveries\":[{\"recipient\":\"worker@1707900-1797296400\",
  \"to_project\":\"postal\",\"to_retired\":false,\"state\":\"pending\",\"wake\":\"quiet\"},
  {\"recipient\":\"scout@1707950-1797296450\",\"to_project\":\"scout\",\"to_retired\":false,
  \"state\":\"acknowledged\",\"wake\":\"quiet\"},
  {\"recipient\":\"ghost@1-2\",\"to_project\":null,\"to_retired\":true,
  \"state\":\"stranded\",\"wake\":\"quiet\"}]}"
                *message-uuid*))
       ("none" :status ,request (:sender ,*caller-launch* :deliveries ()) ()
        ,(format nil "{\"message\":\"~A\",\"deliveries\":[]}" *message-uuid*))))))

(test a-status-of-a-message-that-the-caller-did-not-send-is-not-yours
  (expect-refusal-rows
   (loop for (label sender) in `(("received, not sent" ,*peer-launch*)
                                 ("a notice or a message that is not stored" nil))
         collect `(,label :status ,(mail-request :status)
                          (:sender ,sender
                           :deliveries (,(make-status-delivery
                                          :id (numbered-uuid 1) :recipient *caller-launch*
                                          :state :pending :wake nil
                                          :recipient-project "postal"
                                          :recipient-retired-p nil)))
                          :not-yours ,*not-yours-message*))))

;; Each delivery has a state and a wake. They are read in an order that no sort gives.
(defparameter *delivery-states* '((:pending "pending") (:acknowledged "acknowledged")
                                  (:stranded "stranded")))

(defparameter *wake-words*
  '((nil "quiet") (:waiting "waiting") (:attempting "attempting") (:requested "requested")
    (:failed "failed") (:uncertain "uncertain") (:unneeded "unneeded"))
  "Each status of a row of wakes, or NIL without a row, and the \"wake\" that status gives.")

(test a-status-gives-the-wake-of-each-delivery-in-the-order-read
  (let ((cells (reverse (loop for (state state-word) in *delivery-states*
                              append (loop for (wake word) in *wake-words*
                                           collect (list state state-word wake word))))))
    (expect-accepted
     (mail-caller) (mail-request :status)
     (make-status-reads
      :sender *caller-launch*
      :deliveries (loop for (state nil wake nil) in cells
                        for number from 1
                        collect (make-status-delivery
                                 :id (numbered-uuid number)
                                 :recipient (format nil "r~D@1-~D" number number)
                                 :state state :wake wake
                                 :recipient-project "postal"
                                 :recipient-retired-p nil)))
     ()
     (format nil "{\"message\":\"~A\",\"deliveries\":[~{~A~^,~}]}"
             *message-uuid*
             (loop for (nil state-word nil word) in cells
                   for number from 1
                   collect (format nil "{\"recipient\":\"r~D@1-~D\",
  \"to_project\":\"postal\",\"to_retired\":false,\"state\":\"~A\",\"wake\":\"~A\"}"
                                   number number state-word word)))
     "three states, each with every wake")))

(test a-status-names-a-human-recipient-with-no-project-and-not-retired
  (expect-accepted
   (mail-caller) (mail-request :status)
   (make-status-reads
    :sender *caller-launch*
    :deliveries (list (make-status-delivery
                       :id *delivery-uuid* :recipient "human" :state :pending :wake nil
                       :recipient-project nil :recipient-retired-p nil)))
   ()
   (format nil "{\"message\":\"~A\",\"deliveries\":[{\"recipient\":\"human\",
  \"to_project\":null,\"to_retired\":false,\"state\":\"pending\",\"wake\":\"quiet\"}]}"
           *message-uuid*)
   "a message to the human"))

(test a-status-names-a-retired-recipient
  (expect-accepted
   (mail-caller) (mail-request :status)
   (make-status-reads
    :sender *caller-launch*
    :deliveries (list (make-status-delivery
                       :id *delivery-uuid* :recipient *peer-launch* :state :stranded :wake nil
                       :recipient-project "postal" :recipient-retired-p t)))
   ()
   (format nil "{\"message\":\"~A\",\"deliveries\":[{\"recipient\":\"~A\",
  \"to_project\":\"postal\",\"to_retired\":true,\"state\":\"stranded\",\"wake\":\"quiet\"}]}"
           *message-uuid* *peer-launch*)
   "a message to a retired launch"))

;;; self-identify

(defun conversation-claim (id)
  (format nil "{\"id\":~A}" (json-string id)))

(defun claim-body (&rest claims)
  `(:claim-set ,@claims :conversation ,*conversation*))

(defun claimed-value-text (&rest agent-changes)
  "The value of a claim that applied, with the JSON texts of the claims that it changed."
  (format nil "{\"applied\":true,\"agent\":~A}"
          (apply #'agent-text :claim-age "0" agent-changes)))

(defun unclaimed-value-text ()
  (format nil "{\"applied\":false,\"agent\":~A}" (agent-text)))

(defun claim-cases ()
  "Rows of the fields of a claim, as JSON texts after the conversation, then the claim-set that it
makes and the changes to the JSON of the agent."
  `(("nothing but the conversation" () () ())
    ("a role" ("role" "\"reviewer\"") (:role "reviewer") (:role "\"reviewer\""))
    ("a null role" ("role" "null") (:role nil) (:role "null"))
    ("a summary" ("summary" "\"Reviewing SL-005\"") (:summary "Reviewing SL-005")
     (:summary "\"Reviewing SL-005\""))
    ("a null summary" ("summary" "null") (:summary nil) (:summary "null"))
    ("refs" ("refs" "[\"SL-005\",\"DEC-025\"]") (:refs ("SL-005" "DEC-025"))
     (:refs "[\"SL-005\",\"DEC-025\"]"))
    ("null refs" ("refs" "null") (:refs nil) (:refs "[]"))
    ("no refs" ("refs" "[]") (:refs nil) (:refs "[]"))
    ("every field"
     ("role" "\"reviewer\"" "summary" "\"Reviewing SL-005\"" "refs" "[\"SL-005\"]")
     (:role "reviewer" :refs ("SL-005") :summary "Reviewing SL-005")
     (:role "\"reviewer\"" :refs "[\"SL-005\"]" :summary "\"Reviewing SL-005\""))
    ("every field null"
     ("role" "null" "summary" "null" "refs" "null")
     (:role nil :refs nil :summary nil)
     (:role "null" :refs "[]" :summary "null"))))

(test a-claim-in-the-current-conversation-sets-what-it-says
  (loop for (label fields claim changes) in (claim-cases)
        do (expect-accepted
            (mail-caller) (apply #'mail-request :self-identify fields)
            (self-reads) (list (apply #'claim-body claim)) (apply #'claimed-value-text changes)
            label))
  (expect-accepted (mail-caller) (mail-request :self-identify
                                               "conversation" "{\"current\":true}"
                                               "role" "\"reviewer\"")
                   (self-reads) (list (claim-body :role "reviewer"))
                   (claimed-value-text :role "\"reviewer\"")
                   "the current conversation, which the claim names with its ID"))

(test a-claim-for-another-conversation-is-recorded-and-applies-nothing
  (loop for (label conversation caller-conversation)
          in `(("another conversation" ,(conversation-claim "another") ,*conversation*)
               ("a conversation that differs in case"
                ,(conversation-claim (string-upcase *conversation*)) ,*conversation*)
               ("an ID, and the caller has none" ,(conversation-claim *conversation*) nil)
               ("current, and the caller has none" "{\"current\":true}" nil))
        do (expect-accepted (mail-caller :conversation caller-conversation)
                            (mail-request :self-identify "conversation" conversation
                                          "role" "\"reviewer\"" "refs" "[\"SL-005\"]")
                            (self-reads) () (unclaimed-value-text) label)))

(test a-claim-from-an-earlier-run-is-old-run
  (expect-refusal-rows
   (let ((request (mail-request :self-identify "role" "\"reviewer\"")))
     `(("an earlier run" :self-identify ,request (:run ,*earlier-run-uuid*)
        :old-run ,*old-run-message*)
       ("an earlier run, and another conversation"
        :self-identify ,(mail-request :self-identify "conversation" (conversation-claim "x"))
        (:run ,*earlier-run-uuid*) :old-run ,*old-run-message*)
       ("an earlier run, and current"
        :self-identify ,(mail-request :self-identify "conversation" "{\"current\":true}")
        (:run ,*earlier-run-uuid*) :old-run ,*old-run-message*)))))

;;; Replay

(defun replay-cases ()
  "For each recorded type: its request, the content of the request in another key order, content
that differs, content that differs only in case, another type of record, and reads that would
refuse the request if it had no record."
  (let ((followed (json-string *followed-message*))
        (peer (json-string *peer-launch*))
        (delivery (json-string *delivery-uuid*))
        (ids (list *delivery-uuid* "0e5f3a9c-41d2-4c7b-b8a6-92d1e4f70c35")))
    `((:send ,(mail-request :send "quiet" "true" "follows" followed)
       ,(format nil "{\"follows\":~A,\"quiet\":true,\"text\":\"Please review.\",\"to\":~A}"
                followed peer)
       ,(format nil "{\"follows\":~A,\"quiet\":true,\"text\":\"Please review it.\",\"to\":~A}"
                followed peer)
       ,(format nil "{\"follows\":~A,\"quiet\":true,\"text\":\"please review.\",\"to\":~A}"
                followed peer)
       "reply" (:recipient :retired))
      (:reply ,(mail-request :reply)
       ,(format nil "{\"text\":\"Thanks.\",\"delivery\":~A}" delivery)
       ,(format nil "{\"delivery\":~A,\"text\":\"Thanks again.\"}" delivery)
       ,(format nil "{\"delivery\":~A,\"text\":\"thanks.\"}" delivery)
       "send" (:original nil))
      (:ack ,(mail-request :ack "deliveries" (json-strings ids))
       ,(format nil "{\"deliveries\":~A}" (json-strings ids))
       ,(format nil "{\"deliveries\":~A}" (json-strings (reverse ids)))
       ,(format nil "{\"deliveries\":~A}" (json-strings (mapcar #'string-upcase ids)))
       "reply" (:deliveries ()))
      (:self-identify ,(mail-request :self-identify "role" "\"reviewer\"" "summary" "\"S\"")
       ,(format nil "{\"summary\":\"S\",\"role\":\"reviewer\",\"conversation\":{\"id\":~A}}"
                (json-string *conversation*))
       ,(format nil "{\"conversation\":{\"id\":~A},\"role\":\"auditor\",\"summary\":\"S\"}"
                (json-string *conversation*))
       ,(format nil "{\"conversation\":{\"id\":~A},\"role\":\"REVIEWER\",\"summary\":\"S\"}"
                (json-string *conversation*))
       "send" (:run ,*earlier-run-uuid*)))))

(test a-record-of-the-same-type-and-content-replays-its-stored-result
  (loop for (kind request reordered different other-case other-type stale) in (replay-cases)
        for type = (request-type-name request)
        do (flet ((answer-with (record-type content-text)
                    (answer-mail (mail-caller) request
                                 (apply #'mail-reads kind
                                        :record (mail-record record-type
                                                             (json-value content-text))
                                        stale))))
             (let ((outcome (answer-with type reordered)))
               (is (and (listp outcome) (= 3 (length outcome)) (eq :accepted (first outcome))
                        (null (second outcome))
                        (json-equal (json-value *stored-result-text*) (third outcome)))
                   "~A, the keys in another order: ~S" type outcome))
             (is (equal (list :refused :request-conflict *conflict-message*)
                        (answer-with type different))
                 "~A, other content" type)
             (is (equal (list :refused :request-conflict *conflict-message*)
                        (answer-with type other-case))
                 "~A, content that differs in case" type)
             (is (equal (list :refused :request-conflict *conflict-message*)
                        (answer-with other-type reordered))
                 "~A, the same content of a ~A" type other-type))))

(test a-record-answers-before-reads-that-would-give-another-answer
  ;; The stale reads of each case would refuse the request without a record.
  (loop for (kind request nil nil nil nil stale) in (replay-cases)
        for outcome = (answer-mail (mail-caller) request (apply #'mail-reads kind stale))
        do (is (eq :refused (first outcome)) "~A without a record: ~S" kind outcome)))

;;; inbox

(defun letter-plist (number &key (text "Please review.") follows (sender *peer-launch*)
                              (confinement "jailed") (sender-project "postal")
                              (sender-retired-p nil)
                              (sent-at (format nil "2026-12-20T09:~2,'0D:00.000Z"
                                               (mod number 60))))
  "The keywords of a letter that has the NUMBERth delivery."
  (list :delivery (numbered-uuid number) :message (numbered-uuid (+ 100 number))
        :sent-at sent-at :sender sender :sender-confinement confinement
        :sender-project sender-project :sender-retired-p sender-retired-p
        :follows follows :text text))

(defun notice-plist (number &key (about (numbered-uuid (+ 200 number)))
                              (recipient *other-launch*) (recipient-project "postal")
                              (sent-at (format nil "2026-12-20T09:~2,'0D:30.000Z"
                                               (mod number 60))))
  (list :delivery (numbered-uuid number) :message (numbered-uuid (+ 100 number))
        :sent-at sent-at :about about :recipient recipient
        :recipient-project recipient-project))

(defun entry-json (entry)
  "The JSON text of the inbox entry that the pending ENTRY, (:letter . PLIST) or
 (:notice . PLIST), stands for."
  (destructuring-bind (kind . plist) entry
    (flet ((field (key) (json-string (getf plist key))))
      (ecase kind
        (:letter
         (format nil "{\"delivery\":~A,\"message\":~A,\"kind\":\"message\",\"from\":~A,
  \"from_name\":~A,\"from_confinement\":~A,\"from_project\":~A,\"from_retired\":~A,
  \"sent_at\":~A,\"follows\":~A,\"text\":~A}"
                 (field :delivery) (field :message) (field :sender)
                 (json-string (subseq (getf plist :sender) 0 (position #\@ (getf plist :sender))))
                 (field :sender-confinement)
                 (if (getf plist :sender-project) (field :sender-project) "null")
                 (if (getf plist :sender-retired-p) "true" "false")
                 (field :sent-at)
                 (if (getf plist :follows) (field :follows) "null") (field :text)))
        (:notice
         (format nil "{\"delivery\":~A,\"message\":~A,\"kind\":\"stranded-notice\",
  \"about\":~A,\"recipient\":~A,\"recipient_project\":~A,\"sent_at\":~A}"
                 (field :delivery) (field :message) (field :about) (field :recipient)
                 (field :recipient-project) (field :sent-at)))))))

(defun inbox-value-text (entries more)
  (format nil "{\"deliveries\":[~{~A~^,~}],\"more\":~A}"
          (mapcar #'entry-json entries) (if more "true" "false")))

(defun inbox-reads-of (entries &optional open-wakes)
  (make-inbox-reads (loop for (kind . plist) in entries
                          collect (ecase kind
                                    (:letter (apply #'make-letter plist))
                                    (:notice (apply #'make-notice plist))))
                    open-wakes))

(defun letter (number &rest options)
  (cons :letter (apply #'letter-plist number options)))

(defun human-letter (number &rest options)
  (cons :letter (apply #'letter-plist number
                      :sender "human" :confinement "human"
                      :sender-project nil options)))

(defun notice (number &rest options)
  (cons :notice (apply #'notice-plist number options)))

(defun expect-inbox (entries kept more label &key open-wakes bodies)
  "The inbox of the pending ENTRIES shows the first KEPT, and MORE says whether it left any out.
With the caller's OPEN-WAKES it also gives BODIES."
  (expect-accepted (mail-caller) (mail-request :inbox) (inbox-reads-of entries open-wakes)
                   bodies (inbox-value-text (subseq entries 0 kept) more) label))

(test an-inbox-shows-letters-and-notices-in-the-order-given
  (expect-inbox () 0 nil "none")
  (let ((entries (list (letter 3 :sent-at "2026-12-20T09:30:00.000Z")
                       (notice 1 :sent-at "2026-12-20T09:20:00.000Z")
                       (letter 2 :follows *followed-message* :confinement "unjailed"
                                 :sender *other-launch* :text (format nil "a~%b~Cc" #\Tab))
                       (letter 4 :sent-at "2026-12-20T08:00:00.000Z"))))
    (expect-inbox entries 4 nil "letters and notices, with sent_at not sorted")))

(test an-inbox-letter-names-a-retired-sender
  (let ((entries (list (letter 1 :sender-retired-p t)
                       (human-letter 2))))
    (expect-inbox entries 2 nil "a retired launch and the human")
    (is (search "\"from_retired\":true" (entry-json (first entries))))
    (is (search "\"from_retired\":false" (entry-json (second entries))))))

(defun inbox-entries (count)
  (loop for number from 1 to count
        collect (if (zerop (mod number 7)) (notice number) (letter number))))

(test an-inbox-shows-at-most-50-and-says-when-there-is-more
  (expect-inbox (inbox-entries 50) 50 nil "fifty")
  (expect-inbox (inbox-entries 51) 50 t "fifty-one"))

(defparameter *inbox-limit* 983040 "960 KiB, the longest answer line that an inbox may make.")

(defparameter *text-units*
  `((:ascii "x" 1) (:two-byte-characters ,(chars #xE9) 2) (:control-characters ,(chars 1) 6))
  "Kinds of text, each with one character of it and the bytes that it takes in an answer line.")

(defun inbox-line-bytes (entries)
  "The bytes of the line that answers an inbox of ENTRIES, none left out."
  (length (message-line (make-result *mail-id* (json-value (inbox-value-text entries nil))))))

(defun entries-of-size (entries number kind size)
  "ENTRIES and one more letter, whose text is of KIND, so that the whole answer line is SIZE bytes."
  (destructuring-bind (unit bytes) (rest (assoc kind *text-units*))
    (let ((extra (- size (inbox-line-bytes (append entries (list (letter number :text "")))))))
      (multiple-value-bind (units remainder) (floor extra bytes)
        (append entries
                (list (letter number
                              :text (concatenate 'string
                                                 (make-string units :initial-element
                                                                    (char unit 0))
                                                 (make-string remainder
                                                              :initial-element #\x)))))))))

(test an-inbox-keeps-the-whole-message-line-within-960-KiB
  ;; Text of every kind has the same bytes in the line only if each byte is counted as the line
  ;; has it, so a count of characters or of raw bytes fails for the last two kinds.
  (let ((small (letter 1 :text "hi"))
        (tail (letter 3 :text "tail"))
        (limit *inbox-limit*))
    (is (= limit (inbox-line-bytes (entries-of-size () 1 :ascii limit))) "the helper fits")
    (dolist (kind (mapcar #'first *text-units*))
      (expect-inbox (entries-of-size () 1 kind limit) 1 nil
                    (format nil "~A: one at the limit" kind))
      (expect-inbox (entries-of-size () 1 kind (1+ limit)) 0 t
                    (format nil "~A: one a byte over" kind))
      (expect-inbox (append (entries-of-size () 2 kind (1+ limit)) (list tail)) 0 t
                    (format nil "~A: a small one after a big one that does not fit" kind))
      (expect-inbox (entries-of-size (list small) 2 kind (1+ limit)) 1 t
                    (format nil "~A: the second a byte over" kind)))
    ;; The line is counted as if nothing were left out: `more` is false.
    (expect-inbox (entries-of-size (list small) 2 :ascii limit) 2 nil "two at the limit")
    (expect-inbox (append (entries-of-size (list small) 2 :ascii (1+ limit)) (list tail)) 1 t
                  "three, of which the second is a byte over")
    (expect-inbox (append (entries-of-size (list small) 2 :ascii limit) (list tail)) 2 t
                  "three, of which the second is at the limit")))

(test an-inbox-sees-only-what-its-answer-shows
  (let* ((small (letter 1 :text "hi"))
         (seen (numbered-uuids 1)))
    ;; The 51st letter is left out by count, though it has a wake.
    (expect-inbox (inbox-entries 51) 50 t "fifty-one, the last has a wake"
                  :open-wakes (list (open-wake 3) (open-wake 7) (open-wake 50) (open-wake 51))
                  :bodies (seen-bodies (numbered-uuids 3 7 50) (numbered-uuids 3 7 50)))
    ;; The second is left out by size.
    (expect-inbox (entries-of-size (list small) 2 :ascii (1+ *inbox-limit*)) 1 t
                  "the second is a byte over, and has a wake"
                  :open-wakes (list (open-wake 1) (open-wake 2))
                  :bodies (seen-bodies seen seen))
    (expect-inbox (list small) 1 nil "a wake of a delivery that is not in the answer"
                  :open-wakes (list (open-wake 9)))
    (expect-inbox (list small) 1 nil "no open wake")
    (expect-inbox (list (notice 1)) 1 nil "a notice counts like a letter"
                  :open-wakes (list (open-wake 1))
                  :bodies (seen-bodies seen seen))))

(test an-inbox-sees-a-wake-of-every-status-and-ends-only-one-that-waits
  (loop for (label wake seen-p unneeded-p)
          in '(("waiting" (:waiting 0) nil t)
               ("attempting" (:attempting 1) nil nil)
               ("requested" (:requested 1) nil nil)
               ("failed" (:failed 3) nil nil)
               ("uncertain" (:uncertain 1) nil nil)
               ("unneeded" (:unneeded 0) nil nil)
               ("attempting, and seen already" (:attempting 1) t nil))
        for entries = (list (letter 1) (letter 2))
        for one = (open-wake 2 :status (first wake) :attempts (second wake)
                                     :seen-p seen-p)
        do (expect-inbox entries 2 nil label
                         :open-wakes (list one)
                         :bodies (and (not seen-p)
                                      (seen-bodies (numbered-uuids 2)
                                                   (and unneeded-p (numbered-uuids 2)))))))

(test an-inbox-sees-all-its-wakes-in-one-pair-of-bodies
  (expect-inbox (list (letter 1) (notice 2) (letter 3) (letter 4)) 4 nil "four, three with wakes"
                :open-wakes (list (open-wake 1) (open-wake 2 :status :requested :attempts 1)
                                  (open-wake 3 :status :attempting :attempts 1 :seen-p t)
                                  (open-wake 4 :status :failed :attempts 3)
                                  (open-wake 5))
                :bodies (seen-bodies (numbered-uuids 1 2 4) (numbered-uuids 1))))

;;; list-agents

(defun agent-examples ()
  "A connected agent, one that is not and has no claims, and another connected one."
  (list (mail-agent)
        (make-agent :launch *peer-launch* :harness "codex" :worktree "/home/user/work/worker"
                    :confinement "unjailed" :connected-p nil :role nil :refs '()
                    :summary nil :claim-age nil :project "worker" :retired-p nil)
        (make-agent :launch *other-launch* :harness "pi" :worktree "/tmp/scout"
                    :confinement "jailed" :connected-p t :role "scout" :refs '("a" "b c")
                    :summary "looks around" :claim-age 90 :project "scout" :retired-p nil)))

(defun agent-texts ()
  "The JSON of the agents of AGENT-EXAMPLES."
  (list (agent-text)
        "{\"launch\":\"worker@1707900-1797296400\",\"name\":\"worker\",\"harness\":\"codex\",
  \"worktree\":\"/home/user/work/worker\",\"confinement\":\"unjailed\",\"connected\":false,
  \"role\":null,\"refs\":[],\"summary\":null,\"claim_age_s\":null}"
        "{\"launch\":\"scout@1707950-1797296450\",\"name\":\"scout\",\"harness\":\"pi\",
  \"worktree\":\"/tmp/scout\",\"confinement\":\"jailed\",\"connected\":true,\"role\":\"scout\",
  \"refs\":[\"a\",\"b c\"],\"summary\":\"looks around\",\"claim_age_s\":90}"))

(defun agents-value-text (&rest indexes)
  (format nil "{\"agents\":[~{~A~^,~}]}"
          (mapcar (lambda (index) (nth index (agent-texts))) indexes)))

(test list-agents-shows-the-connected-ones-and-with-all-every-one
  (let ((reads (make-list-agents-reads (agent-examples))))
    (dolist (row `(("without all" () (0 2))
                   ("all false" ("all" "false") (0 2))
                   ("all" ("all" "true") (0 1 2))))
      (destructuring-bind (label fields indexes) row
        (expect-accepted (mail-caller) (apply #'mail-request :list-agents fields) reads ()
                         (apply #'agents-value-text indexes) label)))
    (expect-accepted (mail-caller) (mail-request :list-agents "all" "true")
                     (make-list-agents-reads ()) () "{\"agents\":[]}" "none")))

(test an-agents-list-agents-answer-has-no-project-retired-or-more
  (expect-accepted (mail-caller) (mail-request :list-agents)
                   (make-list-agents-reads (agent-examples)) ()
                   (agents-value-text 0 2)
                   "an agent's list has no project, retired or more"))

(defun human-agent (&key (launch *caller-launch*) (harness "claude")
                         (worktree "/home/user/work/postal") (confinement "jailed")
                         (connected-p t) (role "old role") (refs '("old-ref"))
                         (summary "old summary") (claim-age 7) (project "postal")
                         (retired-p nil))
  "An agent that the human's list-agents shows."
  (make-agent :launch launch :harness harness :worktree worktree
              :confinement confinement :connected-p connected-p :role role
              :refs refs :summary summary :claim-age claim-age
              :project project :retired-p retired-p))

(defun human-agent-text (&key (launch *caller-launch*) (name "postal.2")
                              (harness "claude") (worktree "/home/user/work/postal")
                              (confinement "jailed") (connected-p t) (role "old role")
                              (refs '("old-ref")) (summary "old summary") (claim-age 7)
                              (project "postal") (retired nil))
  "The JSON of a HUMAN-AGENT."
  (format nil "{\"launch\":~A,\"name\":~A,\"harness\":~A,\"worktree\":~A,
  \"confinement\":~A,\"connected\":~A,\"role\":~A,\"refs\":~A,\"summary\":~A,
  \"claim_age_s\":~A,\"project\":~A,\"retired\":~A}"
          (json-string launch) (json-string name) (json-string harness)
          (json-string worktree) (json-string confinement)
          (if connected-p "true" "false")
          (if role (json-string role) "null") (json-strings refs)
          (if summary (json-string summary) "null")
          (if claim-age (princ-to-string claim-age) "null")
          (json-string project) (if retired "true" "false")))

(defun human-agents-value-text (texts more)
  (format nil "{\"agents\":[~{~A~^,~}],\"more\":~A}"
          texts (if more "true" "false")))

(test an-inbox-entry-names-its-project-and-the-human
  (let ((entries (list (letter 1 :sender-project "postal")
                       (human-letter 2)
                       (notice 3 :recipient-project "worker"))))
    (expect-inbox entries 3 nil "a launch's letter, the human's letter and a notice")
    (is (search "\"from_project\":\"postal\"" (entry-json (first entries))))
    (is (search "\"from_project\":null" (entry-json (second entries))))
    (is (search "\"from\":\"human\"" (entry-json (second entries))))
    (is (search "\"from_name\":\"human\"" (entry-json (second entries))))
    (is (search "\"from_confinement\":\"human\"" (entry-json (second entries))))
    (is (search "\"recipient_project\":\"worker\"" (entry-json (third entries))))))

(test the-humans-list-agents-adds-project-retired-and-more
  (let ((live (human-agent))
        (retired (human-agent :launch *name-holder* :connected-p nil
                              :project "old" :retired-p t)))
    (expect-accepted +human-caller+ (human-mail-request :list-agents "retired" "true")
                     (make-list-agents-reads (list live retired)) ()
                     (human-agents-value-text
                      (list (human-agent-text)
                            (human-agent-text :launch *name-holder* :name "worker"
                                              :connected-p nil :project "old" :retired t))
                      nil)
                     "the human's list adds project, retired and more")))

(test a-humans-list-agents-keeps-retired-ones-and-filters-connected-live-ones
  (let* ((live (human-agent :launch *caller-launch* :project "postal"))
         (live-away (human-agent :launch *peer-launch* :project "worker"
                                 :connected-p nil))
         (retired (human-agent :launch *name-holder* :project "old"
                               :connected-p nil :retired-p t))
         (reads (make-list-agents-reads (list live live-away retired)))
         (live-text (human-agent-text))
         (away-text (human-agent-text :launch *peer-launch* :name "worker"
                                      :connected-p nil :project "worker"))
         (retired-text (human-agent-text :launch *name-holder* :name "worker"
                                         :connected-p nil :project "old" :retired t)))
    (expect-accepted +human-caller+ (human-mail-request :list-agents)
                     reads () (human-agents-value-text (list live-text) nil)
                     "without retired the list is the connected live ones")
    (expect-accepted +human-caller+ (human-mail-request :list-agents "all" "true")
                     reads ()
                     (human-agents-value-text (list live-text away-text) nil)
                     "all adds the disconnected live ones, still without retired")
    (expect-accepted +human-caller+ (human-mail-request :list-agents "retired" "true")
                     reads ()
                     (human-agents-value-text (list live-text retired-text) nil)
                     "retired adds the retired ones and keeps live connected only")
    (expect-accepted +human-caller+
                     (human-mail-request :list-agents "all" "true" "retired" "true")
                     reads ()
                     (human-agents-value-text (list live-text away-text retired-text) nil)
                     "all and retired lists every agent")))

(defun fitted-agent (number summary-length refs-length &key retired-p)
  "A human-facing agent with a long summary and ref, for the line limit."
  (human-agent :launch (format nil "agent~D@1-~D" number number)
               :summary (make-string summary-length :initial-element #\x)
               :refs (list (make-string refs-length :initial-element #\y))
               :connected-p t :project (format nil "p~D" number) :retired-p retired-p))

(defun agents-value-launches (outcome)
  "The launch texts of the agents in the accepted OUTCOME's value, and its more flag."
  (let ((value (third outcome)))
    (values (map 'list (lambda (object) (gethash "launch" object))
                 (gethash "agents" value))
            (gethash "more" value))))

(test the-humans-list-agents-fits-the-960-KiB-line-and-leaves-out-old-retired-ones
  (let* ((live-1 (fitted-agent 1 20000 10000))
         (live-2 (fitted-agent 2 20000 10000))
         (newest (fitted-agent 3 480000 10000 :retired-p t))
         (middle (fitted-agent 4 300000 10000 :retired-p t))
         (oldest (fitted-agent 5 300000 10000 :retired-p t))
         (reads (make-list-agents-reads (list live-1 live-2 newest middle oldest)))
         (outcome (answer-mail +human-caller+
                               (human-mail-request :list-agents "retired" "true")
                               reads)))
    (is (eq :accepted (first outcome)) "~S" outcome)
    (multiple-value-bind (launches more) (agents-value-launches outcome)
      (is (equal (list (agent-launch live-1) (agent-launch live-2)
                       (agent-launch newest) (agent-launch middle))
                 launches)
          "every live one and the newest retired ones are kept; the oldest are dropped")
      (is (eq t more) "more says that retired ones were left out"))))

(test the-humans-list-agents-has-no-count-limit
  (let* ((agents (loop for number from 1 to 60
                       collect (human-agent
                                :launch (format nil "agent~D@1-~D" number number)
                                :summary (format nil "agent ~D" number))))
         (outcome (answer-mail +human-caller+ (human-mail-request :list-agents)
                               (make-list-agents-reads agents))))
    (is (eq :accepted (first outcome)) "~S" outcome)
    (multiple-value-bind (launches more) (agents-value-launches outcome)
      (is (= 60 (length launches)) "all 60 are listed")
      (is (eq nil more) "all fitted"))))

;;; strand

(defun undelivered-example (number &key (kind "message") (sender *peer-launch*)
                                     (standing :live) reply-p)
  "A pending delivery of the launch that retires, with the IDs of its notice."
  (make-undelivered :delivery (numbered-uuid number) :message (numbered-uuid (+ 100 number))
                    :kind kind :sender sender :sender-standing standing :reply-p reply-p
                    :notice (numbered-uuid (+ 200 number))
                    :notice-delivery (numbered-uuid (+ 300 number))))

(defun stranded-body (number)
  `(:delivery-stranded :delivery ,(numbered-uuid number)))

(defun noticed-body (number recipient &optional (wake t))
  `(:notice-sent :message ,(numbered-uuid (+ 200 number)) :notice-of ,(numbered-uuid (+ 100 number))
                 :delivery ,(numbered-uuid (+ 300 number)) :recipient ,recipient :wake ,wake))

(test strand-strands-every-delivery-and-notifies-live-senders-of-messages
  (loop for (label launch undelivered bodies)
          in `(("none" ,*caller-launch* () ())
               ("a message of a live sender" ,*caller-launch* (,(undelivered-example 1))
                (,(stranded-body 1) ,(noticed-body 1 *peer-launch*)))
               ("a notice" ,*caller-launch*
                (,(undelivered-example 2 :kind "stranded-notice" :sender nil :standing nil))
                (,(stranded-body 2)))
               ("a notice, whatever its sender" ,*caller-launch*
                (,(undelivered-example 2 :kind "stranded-notice")) (,(stranded-body 2)))
               ("a message of a retired sender" ,*caller-launch*
                (,(undelivered-example 3 :sender *other-launch* :standing :retired))
                (,(stranded-body 3)))
               ("a message of the launch itself" ,*caller-launch*
                (,(undelivered-example 4 :sender *caller-launch*))
                (,(stranded-body 4)))
               ("the launch is the one that is given" ,*peer-launch*
                (,(undelivered-example 4 :sender *caller-launch*))
                (,(stranded-body 4) ,(noticed-body 4 *caller-launch*)))
               ("several, each with its own new IDs" ,*caller-launch*
                (,(undelivered-example 1)
                 ,(undelivered-example 2 :kind "stranded-notice" :sender nil :standing nil)
                 ,(undelivered-example 3 :sender *other-launch* :standing :retired)
                 ,(undelivered-example 4 :sender *caller-launch*)
                 ,(undelivered-example 5 :sender *other-launch*))
                (,(stranded-body 1) ,(noticed-body 1 *peer-launch*)
                 ,(stranded-body 2)
                 ,(stranded-body 3)
                 ,(stranded-body 4)
                 ,(stranded-body 5) ,(noticed-body 5 *other-launch*))))
        do (is (equal bodies (strand launch undelivered)) "~A" label)))

(test what-wakes
  "Every row of the table \"What wakes\" in SL-006's design, section 2. That a quiet original makes no
difference shows only over a socket, because no rule here is told of it."
  ;; A message from send.
  (loop for (label fields wake word)
          in '(("not quiet" () t "waiting")
               ("quiet false" ("quiet" "false") t "waiting")
               ("quiet" ("quiet" "true") nil "quiet"))
        do (expect-accepted (mail-caller) (apply #'mail-request :send fields) (send-reads)
                            (sent-bodies :quiet (not wake) :wake wake) (sent-value word)
                            label))
  ;; The first reply to one, a second reply, and a reply to a reply.
  (loop for (reply-p replied-p wake word) in *reply-wake-table*
        do (dolist (state '(:pending :acknowledged :stranded))
             (expect-accepted
              (mail-caller) (mail-request :reply)
              (reply-reads :original (mail-original :state state :reply-p reply-p
                                                    :replied-p replied-p))
              (append (list (replied-body :wake wake))
                      (and (eq state :pending)
                           `((:delivery-acknowledged :delivery ,*delivery-uuid*)))
                      (and replied-p '((:send-counted :sends 1))))
              (reply-value word)
              (format nil "reply-p ~S, replied-p ~S, ~A" reply-p replied-p state))))
  ;; A stranded notice.
  (loop for (label undelivered bodies)
          in `(("a message that is not a reply" (,(undelivered-example 1))
                (,(stranded-body 1) ,(noticed-body 1 *peer-launch* t)))
               ("a reply" (,(undelivered-example 1 :reply-p t))
                (,(stranded-body 1) ,(noticed-body 1 *peer-launch* nil)))
               ("a reply of a retired sender"
                (,(undelivered-example 2 :sender *other-launch* :standing :retired :reply-p t))
                (,(stranded-body 2)))
               ("a reply of the launch itself"
                (,(undelivered-example 3 :sender *caller-launch* :reply-p t))
                (,(stranded-body 3)))
               ("both, in order"
                (,(undelivered-example 4 :reply-p t) ,(undelivered-example 5)
                 ,(undelivered-example 6 :sender *other-launch* :reply-p t))
                (,(stranded-body 4) ,(noticed-body 4 *peer-launch* nil)
                 ,(stranded-body 5) ,(noticed-body 5 *peer-launch* t)
                 ,(stranded-body 6) ,(noticed-body 6 *other-launch* nil))))
        do (is (equal bodies (strand *caller-launch* undelivered)) "~A" label)))

;;; The human as a caller

(test wakes-p-is-false-for-human-and-true-for-a-launch
  (is (not (wakes-p "human")))
  (is (wakes-p *caller-launch*))
  (is (wakes-p *name-holder*)))

(test a-send-to-human-is-quiet-even-when-not-quiet
  (expect-accepted (mail-caller) (mail-request :send "to" "\"human\"")
                   (send-reads :recipient :live)
                   (sent-bodies :recipient "human" :quiet nil :wake nil)
                   (sent-value "quiet") "a send that is not quiet")
  (expect-accepted (mail-caller) (mail-request :send "to" "\"human\"" "quiet" "false")
                   (send-reads :recipient :live)
                   (sent-bodies :recipient "human" :quiet nil :wake nil)
                   (sent-value "quiet") "a send whose quiet is false"))

(test a-humans-first-reply-wakes-an-agent-and-a-second-does-not
  (let* ((request (mail-request :reply))
         (candidates (list (candidate :id *delivery-uuid* :direction :from
                                      :party *peer-launch*))))
    (expect-accepted
     +human-caller+ request
     (reply-reads :original (mail-original :recipient "human" :sender *peer-launch*
                                           :state :acknowledged :replied-p nil)
                  :candidates candidates)
     (list (replied-body :wake t)) (reply-value "waiting")
     "the human's first reply wakes the agent")
    (expect-accepted
     +human-caller+ request
     (reply-reads :original (mail-original :recipient "human" :sender *peer-launch*
                                           :state :acknowledged :replied-p t)
                  :candidates candidates)
     (list (replied-body :wake nil)) (reply-value "quiet")
     "a second reply does not wake the agent")))

(test a-stranded-notice-to-human-is-quiet
  (let ((human-message (undelivered-example 1 :sender "human" :standing :live))
        (launch-message (undelivered-example 2 :sender *peer-launch* :standing :live)))
    (is (equal (list (stranded-body 1) (noticed-body 1 "human" nil))
               (strand *caller-launch* (list human-message)))
        "a notice to the human is quiet")
    (is (equal (list (stranded-body 2) (noticed-body 2 *peer-launch* t))
               (strand *caller-launch* (list launch-message)))
        "a notice to a launch wakes, unless it is a reply")))

(test the-human-caller-is-never-counted-or-capped
  ;; The slots of +human-caller+.
  (is (string= "human" (postal-broker/core/mail::caller-address +human-caller+)))
  (is (null (postal-broker/core/mail::caller-run +human-caller+)))
  (is (null (postal-broker/core/mail::caller-conversation +human-caller+)))
  (is (null (postal-broker/core/mail::caller-turn +human-caller+)))
  (is (zerop (postal-broker/core/mail::caller-sends +human-caller+)))
  (is (null (postal-broker/core/mail::caller-send-cap +human-caller+)))
  (is (null (postal-broker/core/mail::caller-counted-p +human-caller+)))
  ;; A human-caller send and a counted reply are accepted far beyond any cap, with no count.
  (expect-accepted +human-caller+ (mail-request :send) (send-reads :recipient :live)
                   (list (sent-body)) (sent-value) "+human-caller+ sends without counting")
  (let* ((caller (make-caller "human" nil nil *turn-uuid* 1000 1 nil))
         (send-request (mail-request :send))
         (reply-request (mail-request :reply))
         (candidates (list (candidate :id *delivery-uuid* :direction :from
                                      :party *peer-launch*))))
    (expect-accepted caller send-request (send-reads :recipient :live)
                     (list (sent-body)) (sent-value)
                     "a human caller at 1000 sends with cap 1 is not capped")
    (expect-accepted caller reply-request
                     (reply-reads :original (mail-original :recipient "human"
                                                           :sender *peer-launch*
                                                           :state :acknowledged :replied-p t)
                                  :candidates candidates)
                     (list (replied-body :wake nil)) (reply-value "quiet")
                     "a counted reply of a human caller has no :send-counted body")))

;;; The send cap

(defun cap-message (messages)
  "The message of cap-reached, where MESSAGES names the cap."
  (concatenate 'string messages
               " The first reply to each delivery and every ack are still free."
               " The count starts again with the next turn"))

(defparameter *cap-3-message* (cap-message "this turn has sent its 3 messages."))

(test a-launch-caller-takes-its-cap-override-and-cap
  (flet ((stored-launch (send-cap cap-override &key (turn nil) (sends 0))
           (make-stored-launch :boot *boot-uuid* :pid-namespace 1 :start-ticks 1
                               :run *run-uuid* :turn turn :sends sends
                               :send-cap send-cap :cap-override cap-override)))
    (let ((override (make-launch-caller *caller-launch*
                                        (stored-launch 5 2))))
      (is (= 2 (postal-broker/core/mail::caller-send-cap override))
          "cap-override is the cap in force")
      (is (eq t (postal-broker/core/mail::caller-counted-p override))
          "a launch caller is counted-p"))
    (is (= 5 (postal-broker/core/mail::caller-send-cap
              (make-launch-caller *caller-launch* (stored-launch 5 nil))))
        "without an override the stored cap is in force")
    (is (null (postal-broker/core/mail::caller-send-cap
               (make-launch-caller *caller-launch* (stored-launch nil nil))))
        "neither cap nor override is NIL")
    (let ((caller (make-launch-caller *caller-launch*
                                      (stored-launch nil nil :turn *turn-uuid* :sends 3))))
      (expect-refused caller (mail-request :send) (send-reads :recipient :live)
                      :cap-reached *cap-3-message*
                      "the default cap of 3 is applied in cap-refusal"))))

(defparameter *cap-cases*
  (list (list nil 2 3 nil)
        (list nil 3 nil *cap-3-message*)
        (list nil 4 nil *cap-3-message*)
        (list 1 0 1 nil)
        (list 1 1 nil (cap-message "this turn has sent its 1 message."))
        (list 1000 999 1000 nil)
        (list 1000 1000 nil (cap-message "this turn has sent its 1000 messages."))
        (list 2 2 nil (cap-message "this turn has sent its 2 messages.")))
  "Rows (cap sends next message). MESSAGE NIL means accepted, and NEXT the new count.")

(defun send-counted-body (sends)
  `(:send-counted :sends ,sends))

(defun counting-cases ()
  "Rows (label kind request plist bodies value-text counted-p) for what counts."
  (append
   `(("send" :send ,(mail-request :send) (:recipient :live)
      (,(sent-body)) ,(sent-value) t)
     ("quiet send" :send ,(mail-request :send "quiet" "true") (:recipient :live)
      (,(sent-body :quiet t :wake nil)) ,(sent-value "quiet") t)
     ("a send to oneself" :send
      ,(mail-request :send "to" (json-string *caller-launch*)) (:recipient :live)
      (,(sent-body :recipient *caller-launch*)) ,(sent-value) t)
     ("an ack" :ack ,(ack-request 1) (:deliveries (,(owned 1)) :open-wakes ())
      (,(acknowledged-body 1)) ,(acknowledged-value 1) nil)
     ("an inbox" :inbox ,(mail-request :inbox) (:pending () :open-wakes ())
      () ,(inbox-value-text () nil) nil)
     ("a status" :status ,(mail-request :status)
      (:sender ,*caller-launch* :deliveries ()) ()
      ,(format nil "{\"message\":\"~A\",\"deliveries\":[]}" *message-uuid*) nil)
     ("list-agents" :list-agents ,(mail-request :list-agents) (:agents ())
      () ,(agents-value-text) nil)
     ("self-identify" :self-identify
      ,(mail-request :self-identify "conversation" (conversation-claim "another"))
      (:run ,*run-uuid* :agent ,(mail-agent)) () ,(unclaimed-value-text) nil))
   (loop for (kind-label reply-p) in '(("a message" nil) ("a reply" t))
         append
         (loop for (replied-label replied-p) in '(("not yet replied to" nil)
                                                  ("replied to" t))
               append
               (loop for (state state-word) in '((:pending "pending")
                                                 (:acknowledged "acknowledged")
                                                 (:stranded "stranded"))
                     for wake = (not (or reply-p replied-p))
                     for wake-word = (if wake "waiting" "quiet")
                     collect
                     (list
                      (format nil "a reply to ~A, ~A, ~A"
                              kind-label replied-label state-word)
                      :reply (mail-request :reply)
                      (list :original
                            (mail-original :state state :reply-p reply-p
                                           :replied-p replied-p)
                            :open-wakes '())
                      (append (list (replied-body :wake wake))
                              (and (eq state :pending)
                                   `((:delivery-acknowledged
                                      :delivery ,*delivery-uuid*))))
                      (reply-value wake-word)
                      replied-p))))))

(test what-counts-and-what-is-free
  (loop for (label kind request plist bodies value-text counted-p) in (counting-cases)
        do (dolist (turn (list nil *turn-uuid*))
             (dolist (counts '((0 1) (2 3)))
               (destructuring-bind (sends next) counts
                 (expect-accepted
                  (mail-caller :turn turn :sends sends)
                  request (apply #'mail-reads kind plist)
                  (append bodies
                          (and counted-p (list (send-counted-body next))))
                  value-text
                  (format nil "~A, turn ~S, count ~D" label turn sends)))))))

(defun cap-actions ()
  "Rows (label kind request plist bodies value-text) for requests that a cap counts."
  (list
   (list "a send" :send (mail-request :send) '(:recipient :live)
         (list (sent-body)) (sent-value))
   (list "a quiet send" :send (mail-request :send "quiet" "true") '(:recipient :live)
         (list (sent-body :quiet t :wake nil)) (sent-value "quiet"))
   (list "a second reply" :reply (mail-request :reply)
         (list :original (mail-original :replied-p t) :open-wakes '())
         (list (replied-body :wake nil)
               `(:delivery-acknowledged :delivery ,*delivery-uuid*))
         (reply-value "quiet"))))

(test the-cap-stops-a-turn-at-its-send-limit
  (loop for (cap sends next message) in *cap-cases*
        do (dolist (action (cap-actions))
             (destructuring-bind (label kind request plist bodies value-text) action
               (let ((caller (mail-caller :turn *turn-uuid* :sends sends
                                           :send-cap cap)))
                 (if message
                     (expect-refused
                      caller request (apply #'mail-reads kind plist)
                      :cap-reached message
                      (format nil "~A, cap ~S, sends ~D" label cap sends))
                     (expect-accepted
                      caller request (apply #'mail-reads kind plist)
                      (append bodies (list (send-counted-body next)))
                      value-text
                      (format nil "~A, cap ~S, sends ~D" label cap sends))))))))

(defun free-at-cap-cases ()
  "Rows (label kind request plist bodies value-text) accepted at a cap."
  (list
   (list "a first reply to a message" :reply (mail-request :reply)
         (list :original (mail-original) :open-wakes '())
         (list (replied-body) `(:delivery-acknowledged :delivery ,*delivery-uuid*))
         (reply-value))
   (list "a first reply to a reply" :reply (mail-request :reply)
         (list :original (mail-original :reply-p t) :open-wakes '())
         (list (replied-body :wake nil)
               `(:delivery-acknowledged :delivery ,*delivery-uuid*))
         (reply-value "quiet"))
   (list "an ack" :ack (ack-request 1) (list :deliveries (list (owned 1)) :open-wakes '())
         (list (acknowledged-body 1)) (acknowledged-value 1))
   (list "an inbox" :inbox (mail-request :inbox)
         '(:pending () :open-wakes ()) '() (inbox-value-text () nil))
   (list "a status" :status (mail-request :status)
         `(:sender ,*caller-launch* :deliveries ()) '()
         (format nil "{\"message\":\"~A\",\"deliveries\":[]}" *message-uuid*))))

(test free-requests-are-accepted-at-the-cap
  (dolist (row *cap-cases*)
    (destructuring-bind (cap sends next message) row
      (declare (ignore next))
      (when message
        (dolist (action (free-at-cap-cases))
          (destructuring-bind (label kind request plist bodies value-text) action
            (expect-accepted
             (mail-caller :turn *turn-uuid* :sends sends :send-cap cap)
             request (apply #'mail-reads kind plist)
             bodies value-text
             (format nil "~A, at cap ~S with ~D sends" label cap sends))))))))

(test an-unknown-turn-has-no-cap
  (loop for (sends next) in '((3 4) (1000 1001) (100000 100001))
        do (dolist (cap (list nil 1 1000))
             (loop for (label kind request plist bodies value-text) in (cap-actions)
                   do (expect-accepted
                       (mail-caller :sends sends :send-cap cap)
                       request (apply #'mail-reads kind plist)
                       (append bodies (list (send-counted-body next)))
                       value-text
                       (format nil "~A, sends ~D, cap ~S, turn unknown" label sends cap))))))

(test cap-reached-is-the-last-rule
  (flet ((expect-own-code (rows label)
           (dolist (row rows)
             (destructuring-bind (row-label kind request plist code message) row
               (expect-refused
                (mail-caller :turn *turn-uuid* :sends 3)
                request (apply #'mail-reads kind plist)
                code message
                (format nil "~A: ~A at the cap" label row-label))))))
    (expect-own-code (send-refusal-rows) "send")
    (expect-own-code (reply-refusal-rows :replied-p t) "reply")))

(test a-retry-at-the-cap-is-answered-first
  (loop for (label kind request plist)
          in `(("a send" :send ,(mail-request :send) (:recipient :live))
               ("a second reply" :reply ,(mail-request :reply)
                (:original ,(mail-original :replied-p t) :open-wakes ())))
        for caller = (mail-caller :turn *turn-uuid* :sends 3)
        for type = (request-type-name request)
        do (flet ((answer-with (record)
                    (answer-mail caller request
                                 (apply #'mail-reads kind
                                        (list* :record record plist)))))
             (let ((outcome (answer-with
                             (mail-record type
                                          (json-copy (recorded-request-content request))))))
               (is (and (listp outcome) (= 3 (length outcome))
                        (eq :accepted (first outcome)) (null (second outcome))
                        (json-equal (json-value *stored-result-text*) (third outcome)))
                   "~A at the cap, a record of its content: ~S" label outcome))
             (is (equal (list :refused :request-conflict *conflict-message*)
                        (answer-with (mail-record type (json-value "{\"other\":1}"))))
                 "~A at the cap, a record of other content" label))))

;;; Constructors

(test a-stored-delivery-has-a-wake-that-is-a-status-or-nil
  (let ((id (numbered-uuid 1)))
    (dolist (wake '(nil :waiting :attempting :requested :failed :uncertain :unneeded))
      (is (not (refuses-p #'make-stored-delivery (list id *caller-launch* :pending wake)))
          "~S" wake))
    (is (refuses-p #'make-stored-delivery (list id *caller-launch* :pending)))
    (is (refuses-p #'make-stored-delivery (list id *caller-launch* :pending :asleep)))
    (is (refuses-p #'make-inbox-reads (list ())))))

(test every-mail-keyword-constructor-needs-every-argument
  (let ((agent (mail-agent)))
    (dolist (row
             `((make-send-reads :record nil :recipient :live :name-holder nil
                                :follows-known-p nil :message ,*new-message*
                                :delivery ,*new-delivery*)
               (make-reply-reads :record nil :original nil :open-wakes ()
                                 :message ,*new-message* :delivery ,*new-delivery*)
               (make-original :id ,*delivery-uuid* :recipient ,*caller-launch* :state :pending
                              :wake nil :message ,*message-uuid* :kind "message"
                              :sender ,*peer-launch* :sender-standing :live
                              :reply-p nil :replied-p nil)
               (make-ack-reads :record nil :deliveries () :open-wakes ())
               (make-status-reads :sender nil :deliveries ())
               (make-status-delivery :id ,(numbered-uuid 1) :recipient ,*peer-launch*
                                     :state :pending :wake nil
                                     :recipient-project "postal" :recipient-retired-p nil)
               (make-letter ,@(letter-plist 1))
               (make-notice ,@(notice-plist 1))
               (make-agent :launch ,*caller-launch* :harness "claude" :worktree "/tmp"
                           :confinement "jailed" :connected-p t :role nil :refs ()
                           :summary nil :claim-age nil :project "postal" :retired-p nil)
               (make-self-identify-reads :record nil :run ,*run-uuid* :agent ,agent)
               (make-undelivered :delivery ,(numbered-uuid 1) :message ,(numbered-uuid 2)
                                 :kind "message" :sender ,*peer-launch* :sender-standing :live
                                 :reply-p nil :notice ,(numbered-uuid 3)
                                 :notice-delivery ,(numbered-uuid 4))))
      (destructuring-bind (constructor &rest arguments) row
        (is (not (refuses-p (symbol-function constructor) arguments)) "~A as given" constructor)
        (is (needs-every-argument-p (symbol-function constructor) arguments)
            "~A leaves out no argument" constructor)))))

;;; Rally mail (SL-008 PHASE-05): the rally of the caller and the recipient changes what a message
;;; does. Rally fixtures are those of rally-test.

(defun mail-rally-parties (&key labels)
  "The caller, who opened the rally, and the peer; LABELS gives them the roles of a referee."
  (list (rally-party-fixture :launch *caller-launch* :name "postal.2" :opener-p t
                             :label (and labels "raiser"))
        (rally-party-fixture :launch *peer-launch* :name "worker" :opener-p nil
                             :label (and labels "responder"))))

(defun mail-rally (&rest changes)
  "An open rally without a referee, the caller holding; CHANGES, put first, replace its slots."
  (apply #'rally-view-fixture
         (append changes
                 (list :id *the-rally* :holder *caller-launch* :notice "d-notice"
                       :parties (mail-rally-parties)))))

(defun mail-referee-rally (&rest changes)
  "An open rally with the referee doctrine-rv, the caller holding, no run outstanding."
  (apply #'mail-rally
         (append changes
                 (list :referee "doctrine-rv" :reference "RV-042" :asked 1 :answered 1
                       :parties (mail-rally-parties :labels t)))))

(defun mail-rally-reads ()
  "The reads of a pass by the caller: its pending turn notice has a waiting wake."
  (reads-fixture :pending t :wakes (list (waiting-wake "d-notice"))))

(defun rally-sent (view &key (request (mail-request :send)) (caller (mail-caller)))
  "The outcome of a send, in the rally VIEW, by CALLER."
  (answer-mail caller request
               (send-reads :recipient :live :rally view :rally-reads (mail-rally-reads))))

(defun rally-turn (outcome)
  "The members of the \"rally\" value of an accepted OUTCOME: its turn, and `woken` and `reason`."
  (let ((rally (gethash "rally" (third outcome))))
    (list (gethash "id" rally) (gethash "turn" rally) (gethash "woken" rally)
          (gethash "reason" rally))))

(defun counted-sends (outcome)
  (remove :send-counted (second outcome) :key #'first :test-not #'eq))

(test rally-mail-never-wakes-by-type-or-quiet ; EX-1, VT-1, reply-wakes-p, DEC-050
  (dolist (view (list (mail-rally) (mail-referee-rally)
                      (mail-rally :state :paused) (mail-rally :state :stalled)))
    (dolist (request (list (mail-request :send) (mail-request :send "quiet" "true")))
      (let ((outcome (rally-sent view :request request)))
        (is (null (fact-value :message-sent :wake (second outcome))))
        (is (equal *the-rally* (fact-value :message-sent :rally (second outcome))))
        (is (equal "quiet" (outcome-value outcome "wake"))))))
  ;; the first reply to a delivery that is no reply wakes when it is ordinary (reply-wakes-p), not here
  (let ((ordinary (answer-mail (mail-caller) (mail-request :reply)
                               (reply-reads :original (mail-original))))
        (in-rally (answer-mail (mail-caller) (mail-request :reply)
                               (reply-reads :original (mail-original) :rally (mail-referee-rally)))))
    (is (eq t (fact-value :message-sent :wake (second ordinary))))
    (is (null (fact-value :message-sent :wake (second in-rally))))
    (is (equal *the-rally* (fact-value :message-sent :rally (second in-rally))))
    (is (equal "quiet" (outcome-value in-rally "wake")))
    (is (equal '(:ask-referee) (mapcar #'first (fourth in-rally))))))

(test the-holder-s-first-message-without-a-referee-passes-the-turn-free-of-the-cap ; EX-1, EX-2, VT-1, cap-refusal, "passed"
  (let* ((at-cap (mail-caller :turn *turn-uuid* :sends 3))
         (outcome (rally-sent (mail-rally) :caller at-cap)))
    (is (eq :accepted (first outcome)))
    (is (equal `(:message-sent :turn-passed :message-sent :rally-noticed :delivery-acknowledged
                 :mail-seen :wakes-changed :request-recorded)
               (names-of (second outcome)))
        "the message, the pass, the notice, the old one settled, nothing counted: ~S"
        (names-of (second outcome)))
    (is (equal `(,*the-rally* "passed" "worker" nil) (rally-turn outcome)))
    (is (equal *peer-launch* (fact-value :turn-passed :holder (second outcome))))
    (is (equal 1 (fact-value :turn-passed :passes (second outcome))))
    (is (null (counted-sends outcome)))
    ;; the same send without a rally, or by the other party, is refused at the cap
    (is (eq :cap-reached (outcome-code (answer-mail at-cap (mail-request :send)
                                                    (send-reads :recipient :live)))))
    (is (eq :cap-reached
            (outcome-code (rally-sent (mail-rally :holder *peer-launch*) :caller at-cap))))))

(test a-second-message-and-the-other-party-s-message-pass-nothing ; EX-1, VT-1
  (let ((outcome (rally-sent (mail-rally :holder *peer-launch*))))
    (is (equal `(:message-sent :party-acted :send-counted :request-recorded)
               (names-of (second outcome))))
    (is (equal `(,*the-rally* "unchanged" nil nil) (rally-turn outcome)))
    (is (equal `(:party-acted :rally ,*the-rally* :launch ,*caller-launch*)
               (body-named :party-acted (second outcome))))
    (is (null (fourth outcome)) "no ask without a referee")))

(test with-a-referee-a-message-is-activity-and-asks ; EX-1, EX-2, VT-1, "referee"
  (let ((outcome (rally-sent (mail-referee-rally))))
    (is (equal `(:message-sent :party-acted :referee-asked :send-counted :request-recorded)
               (names-of (second outcome))))
    (is (equal `(,*the-rally* "referee" nil nil) (rally-turn outcome)))
    (is (equal 2 (fact-value :referee-asked :generation (second outcome))))
    (is (equal `((:ask-referee ,*the-rally* 2)) (fourth outcome))))
  (let ((outcome (rally-sent (mail-referee-rally :asked 2))))
    (is (equal '(:message-sent :party-acted :referee-again :send-counted :request-recorded)
               (names-of (second outcome))))
    (is (null (fourth outcome)) "a run is outstanding: it is asked again later")))

(test the-final-pass-answers-ended-limit-with-no-wake ; EX-1, EX-2, VT-1, "ended", RV-042 F-20
  (let* ((view (mail-rally :round-limit 1 :passes 1))
         (outcome (rally-sent view :caller (mail-caller :turn *turn-uuid* :sends 3))))
    (is (equal `(,*the-rally* "ended" nil "limit") (rally-turn outcome)))
    (is (equal "quiet" (outcome-value outcome "wake")))
    (is (null (fact-value :message-sent :wake (second outcome))))
    (is (equal :limit (fact-value :rally-ended :reason (second outcome))))
    (is (null (body-named :turn-passed (second outcome))))
    (is (null (counted-sends outcome)) "the pass is free of the cap")
    (is (equal '("rally-notice" "rally-notice")
               (loop for body in (bodies-named :message-sent (second outcome))
                     for kind = (getf (rest body) :kind)
                     unless (equal kind "message") collect kind)))))

(test binding-mail-keeps-the-ordinary-rules ; EX-1, VT-1, reply-wakes-p, RV-042 F-5
  (let* ((binding (mail-referee-rally :state :binding :holder nil))
         (sent (rally-sent binding))
         (replied (answer-mail (mail-caller) (mail-request :reply)
                               (reply-reads :original (mail-original) :rally binding))))
    (is (eq t (fact-value :message-sent :wake (second sent))))
    (is (null (body-named :rally-ended (second sent))))
    (is (null (fact-value :message-sent :rally (second sent))))
    (is (null (gethash "rally" (third sent))))
    (is (equal "waiting" (outcome-value sent "wake")))
    (is (equal '(:send-counted) (names-of (counted-sends sent))))
    (is (eq t (fact-value :message-sent :wake (second replied))))
    (is (eq :cap-reached
            (outcome-code (rally-sent binding :caller (mail-caller :turn *turn-uuid* :sends 3)))))
    ;; a rally refused afterwards leaves the wake that the mail made as it is
    (let ((ended (end-bodies binding :refused
                             (reads-fixture :wakes (list (waiting-wake *new-delivery*)))
                             :refusal :already-over)))
      (is (equal '(:rally-ended :message-sent) (names-of ended)))
      (is (null (body-named :mail-seen ended))))))

(test mail-outside-the-pair-or-an-ended-rally-is-ordinary ; EX-1, VT-1
  (let ((elsewhere (answer-mail (mail-caller) (mail-request :send "to" (json-string *other-launch*))
                                (send-reads :recipient :live :rally (mail-rally))))
        (ended (rally-sent (mail-rally :state :ended :holder nil)))
        (human (answer-mail (mail-caller) (mail-request :send "to" "\"human\"")
                            (send-reads :recipient :live :rally (mail-rally)))))
    (dolist (outcome (list elsewhere ended human))
      (is (null (fact-value :message-sent :rally (second outcome))))
      (is (null (gethash "rally" (third outcome)))))
    (is (eq t (fact-value :message-sent :wake (second elsewhere))))))

(test a-reply-to-a-notice-from-postal-is-not-replyable ; EX-2, VT-1, not-replyable
  (dolist (kind '("turn-notice" "rally-notice"))
    (let ((original (mail-original :kind kind :sender nil :sender-standing nil)))
      (is (equal `(:refused :not-replyable "a notice from postal cannot be replied to; use ack")
                 (answer-mail (mail-caller) (mail-request :reply)
                              (reply-reads :original original :rally (mail-rally))))
          "~A" kind)))
  (is (equal (list :refused :not-replyable *not-replyable-message*)
             (answer-mail (mail-caller) (mail-request :reply)
                          (reply-reads :original (mail-original :kind "stranded-notice"
                                                                :sender nil
                                                                :sender-standing nil))))))

(test the-holder-s-reply-without-a-referee-passes-the-turn-free-of-the-cap ; EX-1, VT-1, cap-refusal
  (let ((outcome (answer-mail (mail-caller :turn *turn-uuid* :sends 3) (mail-request :reply)
                              (reply-reads :original (mail-original :replied-p t)
                                           :rally (mail-rally)
                                           :rally-reads (mail-rally-reads)))))
    (is (eq :accepted (first outcome)))
    (is (equal `(,*the-rally* "passed" "worker" nil) (rally-turn outcome)))
    (is (null (counted-sends outcome)))
    (is (eq :cap-reached
            (outcome-code (answer-mail (mail-caller :turn *turn-uuid* :sends 3)
                                       (mail-request :reply)
                                       (reply-reads :original (mail-original :replied-p t)
                                                    :rally (mail-rally :holder *peer-launch*)))))
        "the other party's reply counts as any other")))

(test an-ack-asks-the-referee-and-records-no-act ; EX-3, VT-5, :party-acted, ack, RV-045 F-31
  (let ((outcome (answer-mail (mail-caller) (ack-request 1)
                              (make-ack-reads :record nil :deliveries (list (owned 1))
                                              :open-wakes () :rally (mail-referee-rally)))))
    (is (equal `((:ask-referee ,*the-rally* 2)) (fourth outcome)))
    (is (equal '(:delivery-acknowledged :referee-asked :request-recorded) (names-of (second outcome))))
    (is (null (body-named :party-acted (second outcome))))))

(test a-close-text-is-rally-mail-with-no-wake-pass-or-ask ; EX-3, VT-1, "closed"
  (let* ((request (read-message :rally-close :set '(("text" . "\"Done, thanks.\""))))
         (reads (make-close-request-reads :record nil :rally (mail-referee-rally)
                                          :rally-reads (mail-rally-reads)
                                          :send-reads (send-reads :recipient :live)))
         (outcome (answer-mail (mail-caller) request reads))
         (sent (body-named :message-sent (second outcome))))
    (is (equal '(:message-sent :send-counted :rally-ended :delivery-acknowledged :mail-seen
                 :wakes-changed :message-sent :message-sent :request-recorded)
               (names-of (second outcome))))
    (is (equal `(t nil "Done, thanks." ,*the-rally* ,*peer-launch*)
               (list (getf (rest sent) :quiet) (getf (rest sent) :wake) (getf (rest sent) :text)
                     (getf (rest sent) :rally) (getf (rest sent) :recipient))))
    (is (equal :closed (fact-value :rally-ended :reason (second outcome))))
    (is (null (fourth outcome)) "a close asks no one")
    (is (equal `(,*the-rally* "ended" "closed" ,*new-message* ,*new-delivery*)
               (list (outcome-value outcome "rally") (outcome-value outcome "state")
                     (outcome-value outcome "reason") (outcome-value outcome "message")
                     (outcome-value outcome "delivery"))))))

;;;; The event stream: facts and history rows as events, and the tail answer.

(in-package #:postal-broker/core/tests)
(in-suite :core)

(defparameter *events-id* "3c9e7a10-52d4-4b8f-a1e6-7d2f0c4b8a95")
(defparameter *events-launch* "postal.2@1707857-1797296380")
(defparameter *events-peer* "postal.14@1707990-1797296500")
(defparameter *events-retired* "old@1707000-1797296000")
(defparameter *events-at* "2026-12-22T10:15:02.123Z")
(defparameter *events-line-limit* 983040 "960 KiB, the longest tail answer line.")

;;; Helpers

(defun events-uuid (kind number)
  "A different lower case UUID text for KIND and NUMBER."
  (format nil "~(~8,'0x-0000-4000-8000-~12,'0x~)" kind number))

(defun events-bytes (text)
  "The UTF-8 size in bytes of TEXT."
  (length (sb-ext:string-to-octets text :external-format :utf-8)))

(defun events-json (message)
  "MESSAGE parsed from its MESSAGE-LINE with its keys in order."
  (view-parse-answer message))

(defun events-context (&key (at *events-at*)
                            (launches (list
                                       (make-event-launch
                                        :id *events-launch* :project "postal"
                                        :harness "launch-harness"
                                        :confinement "launch-confinement")
                                       (make-event-launch
                                        :id *events-peer* :project "worker"
                                        :harness "peer-harness"
                                        :confinement "peer-confinement")
                                       (make-event-launch
                                        :id *events-retired* :project "old"
                                        :harness "retired-harness"
                                        :confinement "retired-confinement")))
                            (deliveries nil) (rallies nil))
  "An event context with three launches, or the ones given."
  (make-event-context :at at :launches launches :deliveries deliveries :rallies rallies))

(defun events-of (fact &key (context (events-context)) full)
  "The events of FACT alone, from FACT-EVENTS."
  (fact-events (list fact) context :full full))

(defun events-message-fact (&key (launch "human")
                                 (message (events-uuid #x2000 1))
                                 (delivery (events-uuid #x1000 1))
                                 (recipient *events-peer*)
                                 (text "Sections 1-3 reviewed at rev 28.")
                                 (quiet t) follows reply-to wake)
  "A :MESSAGE-SENT fact with the given fields."
  (list :message-sent :launch launch :message message :kind "message"
        :text text :quiet quiet :follows follows :delivery delivery
        :recipient recipient :reply-to reply-to :wake wake))

(defun events-listed (value)
  "VALUE with every non-string vector made a list, so that EQUAL compares JSON arrays by content."
  (typecase value
    (string value)
    (vector (map 'list #'events-listed value))
    (cons (cons (events-listed (car value)) (events-listed (cdr value))))
    (t value)))

(defun events-expect (event name pairs &key (at *events-at*))
  "Check that EVENT is the event NAME at AT with exactly PAIRS in order, and parse it."
  (let* ((parsed (events-json event))
         (expected (append (list (cons "type" "event")
                                 (cons "event" name)
                                 (cons "at" at))
                           pairs)))
    (is (equal (events-listed expected) (events-listed (view-json-object-pairs parsed)))
        "the ~A event's fields and their order: ~S"
        name (view-json-object-pairs parsed))
    parsed))

(defun events-message-row (number &key (at (format nil "2026-12-22T10:~2,'0D:00.000Z"
                                                   number))
                                    (text "body")
                                    (message (events-uuid #x2000 number))
                                    (delivery (events-uuid #x1000 number)))
  "A history message row for NUMBER, oldest first when ordered by number."
  (list :event "message" :at at :message message :delivery delivery
        :from *events-launch* :from-project "postal"
        :to *events-peer* :to-project "worker"
        :follows nil :reply-to nil :quiet t :wake "quiet" :text text))

;;; Facts to events

(test message-sent-from-human-has-the-specs-keys-in-order-and-a-null-project
  ;; A wrong implementation that swaps delivery and message, omits follow/reply/quiet,
  ;; gives the human a project or cuts the text or bytes fails.
  (let* ((message (events-uuid #x2000 1))
         (delivery (events-uuid #x1000 1))
         (follows (events-uuid #x5000 1))
         (reply-to (events-uuid #x6000 1))
         (body "Sections 1-3 reviewed at rev 28.")
         (fact (events-message-fact :launch "human" :message message
                                    :delivery delivery :recipient *events-peer*
                                    :text body :quiet t :follows follows
                                    :reply-to reply-to :wake nil))
         (events (events-of fact)))
    (is (= 1 (length events)))
    (events-expect
     (first events) "message"
     (view-pairs "message" message
                 "delivery" delivery
                 "from" "human"
                 "from_project" 'null
                 "to" *events-peer*
                 "to_project" "worker"
                 "follows" follows
                 "reply_to" reply-to
                 "quiet" t
                 "wake" "quiet"
                 "bytes" (events-bytes body)
                 "text" body))))

(test message-sent-parties-take-projects-from-the-context-and-wake-words
  ;; A wrong implementation that reads projects from the fact, words wake as a keyword,
  ;; or gives the human a project fails.
  (let* ((waiting (events-message-fact
                   :launch *events-launch* :recipient "human"
                   :message (events-uuid #x2000 2)
                   :delivery (events-uuid #x1000 2)
                   :text "Please review." :quiet nil :wake t))
         (event (first (events-of waiting)))
         (parsed (events-expect
                  event "message"
                  (view-pairs "message" (events-uuid #x2000 2)
                              "delivery" (events-uuid #x1000 2)
                              "from" *events-launch*
                              "from_project" "postal"
                              "to" "human"
                              "to_project" 'null
                              "follows" 'null
                              "reply_to" 'null
                              "quiet" nil
                              "wake" "waiting"
                              "bytes" (events-bytes "Please review.")
                              "text" "Please review."))))
    (is (equal "waiting" (view-json-get parsed "wake")))))

(test message-text-is-cut-to-200-code-points-unless-full-and-bytes-count-utf8
  ;; A wrong implementation that cuts by bytes or UTF-16 units, ignores FULL, or counts
  ;; bytes after cutting fails: every character of the body is an astral emoji.
  (let* ((astral (code-char #x1F600))
         (body (make-string 300 :initial-element astral))
         (fact (events-message-fact :launch *events-launch* :recipient "human"
                                    :message (events-uuid #x2000 3)
                                    :delivery (events-uuid #x1000 3)
                                    :text body :wake nil))
         (cut (first (events-of fact :full nil)))
         (whole (first (events-of fact :full t)))
         (cut-parsed (events-json cut))
         (whole-parsed (events-json whole)))
    (is (eql 1200 (view-json-get cut-parsed "bytes"))
        "bytes is the whole body's UTF-8 size, not its code point count")
    (is (equal (make-string 200 :initial-element astral)
               (view-json-get cut-parsed "text"))
        "the preview is 200 code points")
    (is (eql 1200 (view-json-get whole-parsed "bytes")))
    (is (equal body (view-json-get whole-parsed "text"))
        "full keeps all 300 code points")))

(test notice-sent-gives-stranded-notice-with-about-retired-and-projects
  ;; A wrong implementation that puts wake or recipient in the notice event, omits
  ;; about or retired_project, or takes retired_project from the recipient fails.
  (let* ((notice-message (events-uuid #x4000 1))
         (original-message (events-uuid #x2000 1))
         (notice-delivery (events-uuid #x3000 1))
         (fact (list :notice-sent :launch *events-retired*
                     :message notice-message :notice-of original-message
                     :delivery notice-delivery :recipient *events-launch*
                     :wake t))
         (events (events-of fact)))
    (is (= 1 (length events)))
    (events-expect
     (first events) "stranded-notice"
     (view-pairs "message" notice-message
                 "delivery" notice-delivery
                 "about" original-message
                 "to" *events-launch*
                 "to_project" "postal"
                 "retired" *events-retired*
                 "retired_project" "old"))))

(test delivery-acknowledged-of-a-letter-and-a-notice-take-parties-from-the-delivery
  ;; A wrong implementation that takes from/retired from the fact, gives a notice's ack
  ;; a from or a null retired, or omits retired_project fails.
  (let* ((letter-delivery (events-uuid #x1000 4))
         (letter-message (events-uuid #x2000 4))
         (notice-delivery (events-uuid #x3000 4))
         (notice-message (events-uuid #x4000 4))
         (context (events-context
                   :deliveries (list
                                (make-event-delivery
                                 :id letter-delivery :message letter-message
                                 :sender *events-launch* :recipient *events-peer*
                                 :retired nil)
                                (make-event-delivery
                                 :id notice-delivery :message notice-message
                                 :sender nil :recipient *events-launch*
                                 :retired *events-retired*))))
         (letter-ack (list :delivery-acknowledged :launch *events-peer*
                           :delivery letter-delivery))
         (notice-ack (list :delivery-acknowledged :launch *events-launch*
                           :delivery notice-delivery))
         (letter-event (first (events-of letter-ack :context context)))
         (notice-event (first (events-of notice-ack :context context))))
    (events-expect
     letter-event "ack"
     (view-pairs "delivery" letter-delivery
                 "message" letter-message
                 "from" *events-launch*
                 "from_project" "postal"
                 "to" *events-peer*
                 "to_project" "worker"
                 "retired" 'null
                 "retired_project" 'null))
    (events-expect
     notice-event "ack"
     (view-pairs "delivery" notice-delivery
                 "message" notice-message
                 "from" 'null
                 "from_project" 'null
                 "to" *events-launch*
                 "to_project" "postal"
                 "retired" *events-retired*
                 "retired_project" "old"))))

(test delivery-stranded-gives-stranded-with-parties-and-projects
  ;; A wrong implementation that takes the retired launch's project from the sender, or
  ;; omits from_project or to_project, fails.
  (let* ((delivery (events-uuid #x1000 5))
         (message (events-uuid #x2000 5))
         (context (events-context
                   :deliveries (list
                                (make-event-delivery
                                 :id delivery :message message
                                 :sender *events-launch* :recipient *events-retired*
                                 :retired nil))))
         (fact (list :delivery-stranded :launch *events-retired*
                     :delivery delivery))
         (event (first (events-of fact :context context))))
    (events-expect
     event "stranded"
     (view-pairs "delivery" delivery
                 "message" message
                 "from" *events-launch*
                 "from_project" "postal"
                 "to" *events-retired*
                 "to_project" "old"))))

(test hint-started-wakes-changed-and-hint-ended-give-wake-events
  ;; A wrong implementation that leaves a keyword in status/outcome, omits a wake's hint
  ;; null, swaps count with the shown list or omits reason fails.
  (let* ((hint (events-uuid #x7000 1))
         (deliveries (list (events-uuid #x1000 6) (events-uuid #x1000 7)
                           (events-uuid #x1000 8)))
         (started (list :hint-started :launch *events-launch* :hint hint
                        :deliveries deliveries))
         (changed (list :wakes-changed :launch *events-launch*
                        :status :requested :deliveries (list (first deliveries))))
         (ended-fact (list :hint-ended :launch *events-launch* :hint hint
                           :outcome :no-effect :reason "no adapter connected"))
         (requested-fact (list :hint-ended :launch *events-launch* :hint hint
                               :outcome :requested :reason nil)))
    (events-expect
     (first (events-of started)) "wake"
     (view-pairs "launch" *events-launch*
                 "project" "postal"
                 "status" "attempting"
                 "hint" hint
                 "count" 3
                 "deliveries" (vector (first deliveries) (second deliveries)
                                      (third deliveries))
                 "truncated" nil))
    (events-expect
     (first (events-of changed)) "wake"
     (view-pairs "launch" *events-launch*
                 "project" "postal"
                 "status" "requested"
                 "hint" 'null
                 "count" 1
                 "deliveries" (vector (first deliveries))
                 "truncated" nil))
    (events-expect
     (first (events-of ended-fact)) "wake-result"
     (view-pairs "launch" *events-launch*
                 "project" "postal"
                 "hint" hint
                 "outcome" "no-effect"
                 "reason" "no adapter connected"))
    (events-expect
     (first (events-of requested-fact)) "wake-result"
     (view-pairs "launch" *events-launch*
                 "project" "postal"
                 "hint" hint
                 "outcome" "requested"
                 "reason" 'null))))

(test launch-registered-run-started-and-launch-retired-give-launch-changes
  ;; A wrong implementation that uses the wrong change word, takes harness/confinement
  ;; from the context for register/run or from the fact for retirement, fails.
  (let* ((registered (list :launch-registered :launch *events-launch*
                           :project "postal" :harness "fact-harness"
                           :confinement "fact-confinement"))
         (started (list :run-started :launch *events-launch*
                        :project "postal" :harness "run-harness"
                        :confinement "run-confinement"))
         (retired (list :launch-retired :launch *events-retired*
                        :evidence "proof")))
    (events-expect
     (first (events-of registered)) "launch"
     (view-pairs "launch" *events-launch*
                 "project" "postal"
                 "change" "registered"
                 "harness" "fact-harness"
                 "confinement" "fact-confinement"))
    (events-expect
     (first (events-of started)) "launch"
     (view-pairs "launch" *events-launch*
                 "project" "postal"
                 "change" "new-run"
                 "harness" "run-harness"
                 "confinement" "run-confinement"))
    (events-expect
     (first (events-of retired)) "launch"
     (view-pairs "launch" *events-retired*
                 "project" "old"
                 "change" "retired"
                 "harness" "retired-harness"
                 "confinement" "retired-confinement"))))

(test cap-set-gives-cap-with-an-integer-or-null
  ;; A wrong implementation that omits the project, prints a keyword or omits null when
  ;; the cap is cleared fails.
  (let* ((set-fact (list :cap-set :launch *events-launch* :cap 5))
         (cleared-fact (list :cap-set :launch *events-launch* :cap nil)))
    (events-expect
     (first (events-of set-fact)) "cap"
     (view-pairs "launch" *events-launch*
                 "project" "postal"
                 "cap" 5))
    (let ((parsed (events-expect
                   (first (events-of cleared-fact)) "cap"
                   (view-pairs "launch" *events-launch*
                               "project" "postal"
                               "cap" 'null))))
      (is (eq 'null (view-json-get parsed "cap"))))))

(test facts-without-an-event-give-none-and-shown-facts-keep-their-order
  ;; A wrong implementation that shows a claim, request, mail-seen, turn, send count or
  ;; conversation change, or that sorts events by kind, fails.
  (let* ((first-message (events-uuid #x2000 9))
         (second-message (events-uuid #x2000 10))
         (delivery (events-uuid #x1000 9))
         (ignored (list
                   (list :conversation-changed :launch *events-launch*
                         :conversation "0199c1f2-4a5b-7c6d-8e9f-0a1b2c3d4e5f")
                   (list :claim-set :launch *events-launch* :role nil :refs nil
                         :summary nil :conversation nil)
                   (list :request-recorded :launch *events-launch*
                         :request (events-uuid #x8000 1) :type "send"
                         :content "{}" :result "{}")
                   (list :mail-seen :launch *events-launch*
                         :deliveries (list delivery))
                   (list :turn-started :launch *events-launch*
                         :turn "0199c201-3d4e-7f50-9a6b-1c2d3e4f5a6b")
                   (list :send-counted :launch *events-launch* :sends 1)))
         (facts (append
                 (list (first ignored))
                 (list (events-message-fact
                        :launch *events-launch* :message first-message
                        :delivery delivery :recipient "human" :text "first"
                        :wake nil))
                 (list (nth 1 ignored)
                       (nth 2 ignored)
                       (list :cap-set :launch *events-launch* :cap 3))
                 (list (nth 3 ignored) (nth 4 ignored) (nth 5 ignored))
                 (list (events-message-fact
                        :launch *events-launch* :message second-message
                        :delivery (events-uuid #x1000 10) :recipient "human"
                        :text "second" :wake nil))))
         (events (fact-events facts (events-context))))
    (is (null (fact-events (append (list (first ignored))
                                   (list (nth 1 ignored) (nth 2 ignored)
                                         (nth 3 ignored) (nth 4 ignored)
                                         (nth 5 ignored)))
                           (events-context)))
        "facts with no event give none")
    (is (= 3 (length events)))
    (let ((first-parsed (events-json (first events)))
          (second-parsed (events-json (second events)))
          (third-parsed (events-json (third events))))
      (is (equal "message" (view-json-get first-parsed "event")))
      (is (equal first-message (view-json-get first-parsed "message")))
      (is (equal "cap" (view-json-get second-parsed "event")))
      (is (eql 3 (view-json-get second-parsed "cap")))
      (is (equal "message" (view-json-get third-parsed "event")))
      (is (equal second-message (view-json-get third-parsed "message"))))))

;;; History rows

(test event-from-row-unknown-deliveries-and-absent-keys-are-null
  ;; A wrong implementation that makes a history wake's count 0, deliveries [] or
  ;; truncated false, or that omits a key whose value is absent, fails.
  (let* ((hint (events-uuid #x7000 2))
         (row (list :event "wake" :at *events-at* :launch *events-launch*
                    :project "postal" :status "attempting" :hint hint
                    :deliveries :unknown)))
    (events-expect
     (event-from-row row) "wake"
     (view-pairs "launch" *events-launch*
                 "project" "postal"
                 "status" "attempting"
                 "hint" hint
                 "count" 'null
                 "deliveries" 'null
                 "truncated" 'null)))
  (let ((row (list :event "launch" :at *events-at* :launch *events-retired*
                   :change "retired")))
    (events-expect
     (event-from-row row) "launch"
     (view-pairs "launch" *events-retired*
                 "project" 'null
                 "change" "retired"
                 "harness" 'null
                 "confinement" 'null))))

(test event-from-row-takes-underscore-keys-as-hyphens-and-texts-from-the-body
  ;; A wrong implementation that expects :FROM_PROJECT or :REPLY_TO, or that treats
  ;; :TEXT as already cut, fails.
  (let* ((message (events-uuid #x2000 11))
         (delivery (events-uuid #x1000 11))
         (follows (events-uuid #x5000 11))
         (reply-to (events-uuid #x6000 11))
         (body (concatenate 'string "rev " (string (code-char #xE9))
                            (string (code-char #x20AC)) " ok"))
         (row (list :event "message" :at *events-at* :message message
                    :delivery delivery :from *events-launch*
                    :from-project "postal" :to *events-peer*
                    :to-project "worker" :follows follows :reply-to reply-to
                    :quiet t :wake "waiting" :text body)))
    (events-expect
     (event-from-row row :full nil) "message"
     (view-pairs "message" message
                 "delivery" delivery
                 "from" *events-launch*
                 "from_project" "postal"
                 "to" *events-peer*
                 "to_project" "worker"
                 "follows" follows
                 "reply_to" reply-to
                 "quiet" t
                 "wake" "waiting"
                 "bytes" (events-bytes body)
                 "text" body))))

;;; Sizes (EX-1)

(test wake-fact-over-30000-deliveries-is-under-1-mib-and-truncated
  ;; A wrong implementation that emits all 30000 IDs, truncates the count to the shown
  ;; list, or says truncated false for a short list fails.
  (let* ((deliveries (loop for number from 1 to 30000
                           collect (format nil "delivery-~D" number)))
         (fact (list :wakes-changed :launch *events-launch* :status :waiting
                     :deliveries deliveries))
         (events (events-of fact)))
    (is (= 1 (length events)))
    (let* ((event (first events))
           (line (message-line event))
           (parsed (events-json event))
           (shown (view-json-items parsed "deliveries")))
      (is (< (length line) 1048576) "the line is under 1 MiB")
      (is (eql 30000 (view-json-get parsed "count")))
      (is (= 100 (length shown)))
      (is (equal (loop for number from 1 to 100
                       collect (format nil "delivery-~D" number))
                 shown)
          "the first 100 deliveries")
      (is (eq t (view-json-get parsed "truncated")))))
  (let* ((deliveries (loop for number from 1 to 100
                           collect (format nil "delivery-~D" number)))
         (fact (list :wakes-changed :launch *events-launch* :status :waiting
                     :deliveries deliveries))
         (parsed (events-json (first (events-of fact)))))
    (is (eql 100 (view-json-get parsed "count")))
    (is (= 100 (length (view-json-items parsed "deliveries"))))
    (is (null (view-json-get parsed "truncated"))
        "100 deliveries are not truncated")))

(test full-event-with-64k-control-body-is-under-410-kib-and-decodes-whole
  ;; A wrong implementation that escapes or cuts the body differently, or leaves FULL
  ;; out, fails: the body is 65536 control characters, six octets each in JSON.
  (let* ((body (make-string 65536 :initial-element (code-char 1)))
         (fact (events-message-fact
                :launch *events-launch* :recipient "human"
                :message (events-uuid #x2000 12)
                :delivery (events-uuid #x1000 12)
                :text body :wake nil))
         (event (first (events-of fact :full t)))
         (line (message-line event))
         (parsed (events-json event))
         (text (view-json-get parsed "text")))
    (is (< (length line) 419840) "the line is under 410 KiB")
    (is (eql 65536 (view-json-get parsed "bytes")))
    (is (= 65536 (length text)))
    (is (equal body text) "the text decodes back whole")))

;;; Tail answers

(test tail-answer-keeps-rows-oldest-first-and-sets-more-false-when-all-fit
  ;; A wrong implementation that reverses the rows, drops one, or reports more when all
  ;; fit fails.
  (let* ((rows (list (events-message-row 1) (events-message-row 2)))
         (request (make-tail *events-id* 10 nil))
         (answer (tail-answer request rows))
         (value (view-result-value answer *events-id*))
         (events (view-json-items value "events")))
    (is (equal '("events" "more") (view-json-keys value))
        "the tail value keys and their order")
    (is (= 2 (length events)))
    (is (equal (list (events-uuid #x2000 1) (events-uuid #x2000 2))
               (mapcar (lambda (event) (view-json-get event "message")) events))
        "the rows stay oldest first")
    (is (null (view-json-get value "more")) "no row was left out")))

(test tail-answer-fits-960-kib-leaving-out-oldest-rows-and-sets-more
  ;; A wrong implementation that ignores the 960 KiB line limit, drops the newest rows
  ;; instead of the oldest, or fails to set more fails.
  (let* ((body (make-string 65536 :initial-element #\x))
         (rows (loop for number from 1 to 17
                     collect (events-message-row number :text body)))
         (request (make-tail *events-id* 50 t))
         (answer (tail-answer request rows))
         (value (view-result-value answer *events-id*))
         (events (view-json-items value "events"))
         (messages (mapcar (lambda (event) (view-json-get event "message"))
                           events))
         (kept (length events)))
    (is (<= (length (message-line answer)) *events-line-limit*)
        "the answer line is at most 960 KiB")
    (is (eq t (view-json-get value "more")))
    (is (plusp kept))
    (is (< kept 17))
    (is (equal (loop for number from (- 18 kept) to 17
                     collect (events-uuid #x2000 number))
               messages)
        "the newest rows are kept, oldest first; the oldest are left out")
    (is (equal (events-uuid #x2000 17) (car (last messages)))
        "the newest row is present")))

(test a-notice-of-a-rally-is-an-event-named-by-its-kind-with-no-sender-RV-042-F-26
  ;; A wrong implementation that names it a message, gives it a sender or drops its rally fails.
  (dolist (kind '("turn-notice" "rally-notice"))
    (let ((text "postal: you hold the turn in rally 3f9a21c0"))
      (events-expect
       (first (events-of (list :message-sent :launch nil :message (events-uuid #x2000 7)
                                             :kind kind :text text :quiet nil :follows nil
                                             :delivery (events-uuid #x1000 7)
                                             :recipient *events-peer* :reply-to nil :wake t
                                             :rally (events-uuid #x3000 1))))
       kind
       (list (cons "message" (events-uuid #x2000 7))
             (cons "delivery" (events-uuid #x1000 7))
             (cons "rally" (events-uuid #x3000 1))
             (cons "to" *events-peer*)
             (cons "to_project" "worker")
             (cons "wake" "waiting")
             (cons "bytes" (events-bytes text))
             (cons "text" text))))))

;;; The facts of a rally (SL-008 PHASE-09, EX-3, VT-3). The rally's project is the one stored in its
;;; row, which is not the project of either launch.

(defparameter *events-rally* (events-uuid #x4000 1))
(defparameter *events-rally-project* "stored-project")

(defun events-rally-context (&key (rally-id *events-rally*) (limit 20))
  "A context that knows the rally RALLY-ID between *EVENTS-LAUNCH* and *EVENTS-PEER*."
  (events-context
   :rallies (list (make-event-rally :id rally-id :project *events-rally-project*
                                    :referee "doctrine-rv" :reference "RV-042"
                                    :round-limit limit
                                    :parties (list *events-launch* *events-peer*)))))

(defun events-rally-events (fact &key (context (events-rally-context)))
  "The events of the rally FACT alone."
  (events-of fact :context context))

(defun events-rally-expect (event name &rest extra)
  "Check that EVENT is the rally event NAME with the rally's fields, then the pairs EXTRA, in order."
  (let* ((parsed (events-json event))
         (pairs (view-json-object-pairs parsed)))
    (is (equal (append '("type" "event" "at" "rally" "project" "referee" "reference" "parties")
                       (loop for (key) on extra by #'cddr collect key))
               (mapcar #'car pairs))
        "the ~A event's fields in order" name)
    (is (equal name (view-json-get parsed "event")))
    (is (equal (list *events-rally* *events-rally-project* "doctrine-rv" "RV-042")
               (mapcar (lambda (key) (view-json-get parsed key))
                       '("rally" "project" "referee" "reference")))
        "the rally, its stored project, referee and reference")
    (is (equal (list (list *events-launch* "postal.2") (list *events-peer* "postal.14"))
               (map 'list (lambda (party)
                            (list (view-json-get party "launch") (view-json-get party "name")))
                    (view-json-get parsed "parties")))
        "both parties as full launch ID and name, the opener first")
    (loop for (key value) on extra by #'cddr
          do (is (equal value (view-json-get parsed key)) "~A of ~A" key name))
    parsed))

(test rally-opened-turn-passed-rally-stalled-referee-faulted-and-rally-ended-carry-their-fields
  ;; A wrong implementation that reads the project from a launch, gives a pass no round or limit or
  ;; direction, or lets a refusal pass as an end fails.
  (flet ((one (fact name &rest extra)
           (let ((events (events-rally-events fact)))
             (is (= 1 (length events)) "~S: one event" (first fact))
             (apply #'events-rally-expect (first events) name extra))))
    (one (list :rally-opened :rally *events-rally* :state :binding :referee "doctrine-rv"
                             :reference "RV-042" :worktree "/w" :project "postal" :round-limit 20
                             :holder nil :parties '())
         "rally-opened")
    (one (list :turn-passed :rally *events-rally* :from *events-launch* :holder *events-peer*
                            :passes 5)
         "turn-passed" "from" *events-launch* "to" *events-peer* "round" 3 "limit" 20)
    (one (list :rally-nudged :rally *events-rally* :nudges 1) "rally-nudged")
    (one (list :rally-paused :rally *events-rally* :delivery (events-uuid #x1000 3))
         "rally-paused")
    (one (list :rally-state-changed :rally *events-rally* :state :stalled) "rally-stalled")
    (one (list :rally-state-changed :rally *events-rally* :state :open) "rally-resumed")
    (one (list :referee-faulted :rally *events-rally* :generation 2 :code "bad-json")
         "referee-faulted" "code" "bad-json")
    (one (list :rally-ended :rally *events-rally* :reason :limit :refusal nil :passes 40)
         "rally-ended" "reason" "limit")
    (one (list :rally-ended :rally *events-rally* :reason :refused :refusal :worktree :passes 0)
         "rally-refused")))

(test the-facts-of-a-rally-that-are-not-the-human-s-give-no-event
  ;; A wrong implementation that shows the referee's questions, an answer without a change, a stop
  ;; fact or a party's act fails.
  (let ((silent (list (list :referee-asked :rally *events-rally* :generation 1)
                      (list :referee-again :rally *events-rally*)
                      (list :referee-answered :rally *events-rally* :generation 1)
                      (list :rally-bound :rally *events-rally* :holder *events-launch*)
                      (list :rally-noticed :rally *events-rally* :delivery (events-uuid #x1000 4))
                      (list :stop-attempted :rally *events-rally* :launch *events-launch*
                            :attempt (events-uuid #x7000 1) :hold 0 :generation nil)
                      (list :stop-resolved :launch *events-launch* :attempt (events-uuid #x7000 1)
                                           :outcome :allowed)
                      (list :stop-refused :rally *events-rally* :refusals 1)
                      (list :stop-allowed :rally *events-rally*)
                      (list :party-acted :rally *events-rally* :launch *events-launch*))))
    (dolist (fact silent)
      (is (null (events-rally-events fact)) "~S gives no event" (first fact)))))

(test a-rally-fact-with-the-rally-missing-from-the-context-gives-null-fields-not-an-error
  ;; A rally that the context lacks must not break the stream of the other events.
  (let ((event (first (events-rally-events (list :rally-nudged :rally *events-rally* :nudges 1)
                                           :context (events-context)))))
    (is (eq 'null (view-json-get (events-json event) "project")))))

(in-package #:postal-broker/tests)
(in-suite :human)

;;;; VT-2: tail, the event stream, and its subscribers over real sockets and a database.

;;; Helpers. The broker's subscribers and socket-server slots are reached through their
;;; symbols, so this file compiles before those production slots exist.

(defun tail-subscribers (broker)
  (funcall (symbol-function 'postal-broker/broker::broker-subscribers) broker))

(defun tail-server-outbox-events (server)
  (funcall (symbol-function 'postal-broker/socket-server::socket-server-outbox-events)
           server))

(defun tail-server-outbox-bytes (server)
  (funcall (symbol-function 'postal-broker/socket-server::socket-server-outbox-bytes)
           server))

(defun tail-post (server owner connection message &rest options)
  "Call the socket server's POST, which gains :BOUNDED in this phase."
  (apply (symbol-function 'postal-broker/socket-server:post)
         server owner connection message options))

(defun call-with-outbox-connection (work &rest settings)
  "Call WORK with a busy connection on a socket server made with SETTINGS."
  (with-runtime-directory (directory)
    (let* ((notes (make-notes))
           (hold (make-hold))
           (id (make-launch directory "a@1-2"))
           (server (apply (symbol-function 'postal-broker/socket-server:make-socket-server)
                          directory
                          (lambda (owner connection)
                            (declare (ignore owner))
                            (note connection notes)
                            (let ((line (next-line connection)))
                              (when line
                                (when (string= "hold" (text line))
                                  (sb-thread:signal-semaphore (hold-reached hold))
                                  (sb-thread:wait-on-semaphore (hold-released hold)
                                                              :timeout 20))
                                (answer connection (text-result (text line))))
                              (echo id connection)))
                          (lambda (owner text)
                            (declare (ignore owner))
                            (note text notes))
                          (append (list :hello-limit 30 :answer-limit 30) settings))))
      (unwind-protect
           (progn
             (is (null (open-launch-socket server id)))
             (with-client (client (socket-path id directory))
               (send client (format nil "hold~%"))
               (await-held hold)
               (funcall work server id (first (car notes)) client hold)))
        (release hold)
        (dolist (launch (open-launches server))
          (close-launch-socket server launch))
        (wait-until (lambda () (null (threads-of ""))) 2)))))

(defmacro with-outbox-connection ((server id connection client hold &rest settings)
                                   &body body)
  `(call-with-outbox-connection
    (lambda (,server ,id ,connection ,client ,hold)
      (declare (ignorable ,server ,id ,connection ,client ,hold))
      ,@body)
    ,@settings))

(defun tail-line-within (client seconds)
  "The next line at CLIENT, :END, or :NOTHING when none comes within SECONDS."
  (if (or (listen (sb-bsd-sockets:socket-make-stream client))
          (sb-sys:wait-until-fd-usable (descriptor-of client) :input seconds nil))
      (receive client)
      :nothing))

(defun tail-answer-value (client history &key full label)
  "The value of the answer to a tail request on CLIENT with HISTORY and FULL."
  (let* ((fields (if full
                     (list "history" history "full" t)
                     (list "history" history)))
         (answer (exchange client (request-line "tail" fields)))
         (value (value-of answer)))
    (is (hash-table-p value) "~A: tail answered with a result: ~S"
        (or label "tail") (plain answer))
    value))

(defun tail-event-p (event name)
  (and (hash-table-p event)
       (equal "event" (get-field event "type"))
       (or (null name) (equal name (get-field event "event")))))

(defun tail-receive-event (client &key (seconds 2) (label "event") name)
  "Read an event line from CLIENT, checking that it is an event, and NAME when given."
  (let* ((line (tail-line-within client seconds))
         (parsed (and (stringp line) (com.inuoe.jzon:parse line)))
         (event-p (tail-event-p parsed nil)))
    (is (eq t event-p) "~A: expected an event line, got ~S" label
        (if (stringp line) (plain parsed) line))
    (when event-p
      (when name
        (is (equal name (get-field parsed "event"))
            "~A: the event is ~A: ~S" label name (plain parsed)))
      parsed)))

(defun tail-collect-until (client predicate &key (limit 50) (seconds 2))
  "Events from CLIENT up to and including the first that satisfies PREDICATE."
  (let ((events '()))
    (block collect
      (loop repeat limit
            for line = (tail-line-within client seconds)
            while (stringp line)
            do (let ((event (com.inuoe.jzon:parse line)))
                 (push event events)
                 (when (and (hash-table-p event) (funcall predicate event))
                   (return-from collect t)))))
    (nreverse events)))

(defun tail-drain-events (client &key (seconds 0.05))
  "Events already waiting at CLIENT, or that arrive within SECONDS."
  (loop for line = (tail-line-within client seconds)
        while (stringp line)
        collect (com.inuoe.jzon:parse line)))

(defun tail-expect-end (client &optional (label "client") (seconds 1))
  "Read whatever CLIENT has left, checking that its socket reaches end of file."
  (let ((last :nothing))
    (loop repeat 200
          do (let ((line (tail-line-within client seconds)))
               (setf last line)
               (unless (stringp line) (return last)))
          finally (return last))
    (is (eq last :end) "~A reached the end of the file: ~S" label last)
    (eq last :end)))

(defun tail-log-lines (log)
  "The broker's log lines, oldest first."
  (reverse (car log)))

(defun tail-expect-pair (event key value label)
  (if value
      (is (equal value (get-field event key)) "~A ~A: ~S" label key (plain event))
      (is (eq 'null (get-field event key)) "~A ~A is null: ~S" label key (plain event))))

(defun tail-expect-message (event message from from-project to to-project label)
  (when event
    (is (equal "message" (get-field event "event")) "~A is a message" label)
    (is (equal message (get-field event "message")) "~A message ID: ~S" label (plain event))
    (tail-expect-pair event "from" from label)
    (tail-expect-pair event "from_project" from-project label)
    (tail-expect-pair event "to" to label)
    (tail-expect-pair event "to_project" to-project label)))

(defun tail-expect-ack (event delivery message from from-project to to-project
                        retired retired-project label)
  (when event
    (is (equal "ack" (get-field event "event")) "~A is an ack" label)
    (is (equal delivery (get-field event "delivery")) "~A delivery: ~S" label (plain event))
    (is (equal message (get-field event "message")) "~A message: ~S" label (plain event))
    (tail-expect-pair event "from" from label)
    (tail-expect-pair event "from_project" from-project label)
    (tail-expect-pair event "to" to label)
    (tail-expect-pair event "to_project" to-project label)
    (tail-expect-pair event "retired" retired label)
    (tail-expect-pair event "retired_project" retired-project label)))

(defun tail-send-lines-in-thread (client lines start)
  "Wait for START, send LINES on CLIENT, and return their message IDs or an error note."
  (sb-thread:wait-on-semaphore start)
  (handler-case
      (loop for line in lines
            for answer = (exchange client line)
            for value = (value-of answer)
            collect (if (hash-table-p value)
                        (get-field value "message")
                        (list :error (plain answer))))
    (error (condition) (list :error (condition-text condition)))))

(defun tail-insert-bulk-deliveries (sender count)
  "Insert COUNT letters from SENDER to human, each with a wake, by SQL, and return their IDs."
  (pomo:execute "insert into messages (id, kind, sender, text)
                 select ('00000000-0000-4000-8001-' || lpad(n::text, 12, '0'))::uuid,
                        'message', $1, 'bulk ' || n
                 from generate_series(1, $2::int) n"
                sender count)
  (pomo:execute "insert into deliveries (id, message, recipient)
                 select ('00000000-0000-4000-8002-' || lpad(n::text, 12, '0'))::uuid,
                        ('00000000-0000-4000-8001-' || lpad(n::text, 12, '0'))::uuid,
                        'human'
                 from generate_series(1, $1::int) n"
                count)
  (pomo:execute "insert into wakes (delivery)
                 select id from deliveries
                 where id::text like '00000000-0000-4000-8002-%'")
  (pomo:query "select id::text from deliveries
               where id::text like '00000000-0000-4000-8002-%' order by id" :column))

;;;; 1. Answer and history (EX-3, EX-5).

(test tail-answers-history-then-live-and-refuses-a-second-subscription
  (with-broker (broker directory log)
    (declare (ignore log))
    (let ((worker (make-live broker directory "worker" :project "postal")))
      (with-client (worker-client (socket-path worker directory))
        (is (greeted-p worker-client))
        (let* ((requests-before (pomo:query "select count(*) from requests" :single))
               (empty (with-client (subscriber (owner-socket-path :human directory))
                        (is (owner-greeted-p subscriber :human))
                        (tail-answer-value subscriber 0 :label "empty tail"))))
          (is (hash-table-p empty))
          (when empty
            (is (equal '("events" "more") (keys-of empty)))
            (is (null (items-of (get-field empty "events"))))
            (is (null (get-field empty "more")))
            (is (= requests-before (pomo:query "select count(*) from requests" :single))
                "tail wrote a requests row")))
        (let* ((sent (loop for text in '("one" "two" "three")
                           collect (posted worker-client "human" text)))
               (messages (mapcar (lambda (value) (get-field value "message")) sent))
               (requests-before (pomo:query "select count(*) from requests" :single)))
          (with-client (subscriber (owner-socket-path :human directory))
            (is (owner-greeted-p subscriber :human))
            (let ((value (tail-answer-value subscriber 2 :label "history 2")))
              (when value
                (let ((events (items-of (get-field value "events"))))
                  (is (null (get-field value "more")) "all requested history fit")
                  (is (= 2 (length events)))
                  (is (every (lambda (event)
                               (equal "event" (get-field event "type")))
                             events)
                      "each history entry is an event object")
                  (is (equal '("two" "three")
                             (mapcar (lambda (event) (get-field event "text")) events))
                      "the newest N, oldest first")
                  (is (equal (list (second messages) (third messages))
                             (mapcar (lambda (event) (get-field event "message")) events)))))
              (is (= requests-before (pomo:query "select count(*) from requests" :single))
                  "tail wrote a requests row"))
            (let* ((fourth (posted worker-client "human" "four"))
                   (live (tail-receive-event subscriber :label "live after tail"
                                                            :name "message")))
              (when live
                (is (equal (get-field fourth "message") (get-field live "message")))
                (is (equal "four" (get-field live "text")))
                (is (equal "human" (get-field live "to")))))
            (let ((message (check-refusal subscriber
                                          (request-line "tail" (list "history" 0))
                                          "bad-message")))
              (is (equal "this connection already follows" message)))
            (is (hash-table-p (value-of (exchange subscriber (request-line "inbox" '()))))
                "a subscribed connection answers another request")))))))

;;;; 2. The history/live boundary (EX-3, RV-040 F-12).

(test tail-reads-history-and-joins-subscribers-in-one-state-lock-hold
  (with-broker (broker directory log)
    (declare (ignore log))
    (let ((worker (make-live broker directory "worker" :project "postal")))
      (with-client (worker-client (socket-path worker directory))
        (is (greeted-p worker-client))
        ;; Probe first so the red test for a missing tail fails at once rather than waiting
        ;; inside WITH-HELD-CALL for a history read that is never reached.
        (let ((supported (with-client (probe (owner-socket-path :human directory))
                           (is (owner-greeted-p probe :human))
                           (tail-answer-value probe 0 :label "tail probe"))))
          (when supported
            (wait-until (lambda () (null (tail-subscribers broker))) 1)
            (with-client (subscriber (owner-socket-path :human directory))
              (is (owner-greeted-p subscriber :human))
              (let ((send-line (request-line "send" (list "to" "human"
                                                          "text" "across the boundary")))
                    (send-answer nil)
                    (tail-answer nil))
                (with-held-call (reading 'postal-broker/store::read-history)
                  (send-line subscriber (request-line "tail" (list "history" 10)))
                  (await-held reading)
                  (send-line worker-client send-line)
                  (await-at-state-lock broker)
                  (release reading)
                  (setf tail-answer (com.inuoe.jzon:parse (receive subscriber))
                        send-answer (com.inuoe.jzon:parse (receive worker-client))))
                (let* ((value (value-of tail-answer))
                       (send-value (value-of send-answer))
                       (message (and (hash-table-p send-value)
                                     (get-field send-value "message"))))
                  (is (hash-table-p value) "tail answered: ~S" (plain tail-answer))
                  (is (hash-table-p send-value) "send accepted: ~S" (plain send-answer))
                  (when (and (hash-table-p value) (stringp message))
                    (let* ((events (items-of (get-field value "events")))
                           (history-message
                             (find-if (lambda (event)
                                        (and (equal "message" (get-field event "event"))
                                             (equal message (get-field event "message"))))
                                      events)))
                      (is (null history-message)
                          "the send that waited on the state lock is not in history")
                      (let ((live (tail-receive-event subscriber :label "boundary live"
                                                                :name "message")))
                        (when live
                          (is (equal message (get-field live "message")))
                          (is (equal "across the boundary" (get-field live "text")))))
                      (is (not (stringp (tail-line-within subscriber 0.05)))
                          "the send's event arrived live exactly once"))))))))))))

(test tail-history-and-live-partition-concurrent-sends-without-loss-or-duplicates
  (with-broker (broker directory log)
    (declare (ignore log))
    (let ((sender-a (make-live broker directory "sender-a" :project "A"))
          (sender-b (make-live broker directory "sender-b" :project "B")))
      (with-client (a-client (socket-path sender-a directory))
        (is (greeted-p a-client))
        (with-client (b-client (socket-path sender-b directory))
          (is (greeted-p b-client))
          (let ((before (posted a-client "human" "before the tail")))
            (with-client (subscriber (owner-socket-path :human directory))
              (is (owner-greeted-p subscriber :human))
              (let* ((a-lines (loop for n below 8
                                    collect (request-line
                                             "send"
                                             (list "to" "human" "text" (format nil "a ~D" n)))))
                     (b-lines (loop for n below 8
                                    collect (request-line
                                             "send"
                                             (list "to" "human" "text" (format nil "b ~D" n)))))
                     (start (sb-thread:make-semaphore))
                     (a-thread (sb-thread:make-thread
                                (lambda ()
                                  (tail-send-lines-in-thread a-client a-lines start))
                                :name "test sender a"))
                     (b-thread (sb-thread:make-thread
                                (lambda ()
                                  (tail-send-lines-in-thread b-client b-lines start))
                                :name "test sender b")))
                (sb-thread:signal-semaphore start 2)
                (let ((value (tail-answer-value subscriber 500 :label "concurrent tail")))
                  (let ((a-ids (sb-thread:join-thread a-thread :timeout 5 :default :late))
                        (b-ids (sb-thread:join-thread b-thread :timeout 5 :default :late)))
                    (is (every #'stringp a-ids) "the a sends answered: ~S" a-ids)
                    (is (every #'stringp b-ids) "the b sends answered: ~S" b-ids)
                    (when (and value (every #'stringp a-ids) (every #'stringp b-ids))
                      (let* ((all-ids (list* (get-field before "message")
                                             (append a-ids b-ids)))
                             (history-events (items-of (get-field value "events")))
                             (seen (make-hash-table :test #'equal))
                             (duplicates '()))
                        (labels ((record (event where)
                                   (when (tail-event-p event "message")
                                     (let ((id (get-field event "message")))
                                       (when (member id all-ids :test #'equal)
                                         (if (gethash id seen)
                                             (push (list id where) duplicates)
                                             (setf (gethash id seen) where)))))))
                          (dolist (event history-events)
                            (record event :history))
                          (loop until (>= (hash-table-count seen) (length all-ids))
                                do (let ((event (tail-receive-event
                                                 subscriber :seconds 2
                                                 :label "concurrent live event")))
                                     (when event (record event :live))
                                     (unless event (loop-finish))))
                          (dolist (event (tail-drain-events subscriber :seconds 0.05))
                            (record event :live))
                          (is (null duplicates)
                              "every committed message ID is seen once: ~S" duplicates)
                          (dolist (id all-ids)
                            (is (gethash id seen) "message ~A was not seen" id)))))))))))))))

;;;; 3. Leaving (EX-3).

(test a-subscriber-leaves-when-its-connection-closes
  (with-broker (broker directory log)
    (declare (ignore log))
    (let ((worker (make-live broker directory "worker" :project "postal")))
      (with-client (worker-client (socket-path worker directory))
        (is (greeted-p worker-client))
        (let ((subscribed
                (with-client (subscriber (owner-socket-path :human directory))
                  (is (owner-greeted-p subscriber :human))
                  (let ((value (tail-answer-value subscriber 0 :label "leaving tail")))
                    (when value
                      (is (= 1 (length (tail-subscribers broker)))))
                    value))))
          (when subscribed
            (wait-until (lambda () (null (tail-subscribers broker))) 1)
            (is (null (tail-subscribers broker)) "the subscriber was removed")
            (is (hash-table-p (posted worker-client "human" "after leaving"))
                "mail still goes on after the subscriber leaves")))))))

;;;; 4. Overflow (EX-4).

(test the-outbox-bounds-default-to-1000-events-and-8-mib
  (with-broker (broker directory log)
    (declare (ignore directory log))
    (let ((server (server broker)))
      (is (= 1000 (tail-server-outbox-events server)))
      (is (= (* 8 1024 1024) (tail-server-outbox-bytes server))))))

(test bounded-posts-overflow-at-the-bound-and-unbounded-posts-do-not
  ;; The event bound: the third post past two would overflow.
  (with-outbox-connection (server id connection client hold
                          :outbox-events 2 :outbox-bytes 100000)
    (is (null (tail-post server id connection (a-wake 1) :bounded t)))
    (is (null (tail-post server id connection (a-wake 2) :bounded t)))
    (is (eq :overflowed (tail-post server id connection (a-wake 3) :bounded t))))
  ;; The byte bound: one line larger than the bound overflows at once.
  (with-outbox-connection (server id connection client hold
                          :outbox-events 100 :outbox-bytes 64)
    (is (eq :overflowed
            (tail-post server id connection
                       (a-wake (make-string 100 :initial-element #\x)) :bounded t))))
  ;; A launch connection's wakes are unbounded even when the bound is tiny.
  (with-outbox-connection (server id connection client hold
                          :outbox-events 2 :outbox-bytes 1)
    (dotimes (n 5)
      (is (null (tail-post server id connection (a-wake n)))))
    (release hold)
    (is (equal (list (answer-line "hold")
                     (wake-text 0) (wake-text 1) (wake-text 2)
                     (wake-text 3) (wake-text 4))
               (receive-lines client 6)))))

(test a-subscriber-that-never-reads-is-cut-off-at-the-outbox-bound
  (with-broker (broker directory log :limits '(:outbox-events 5))
    (let ((worker (make-live broker directory "worker" :project "postal")))
      (with-client (worker-client (socket-path worker directory))
        (is (greeted-p worker-client))
        (with-client (subscriber (owner-socket-path :human directory))
          (is (owner-greeted-p subscriber :human))
          (let ((value (tail-answer-value subscriber 0 :full t :label "overflow tail")))
            (when value
              (setf (car log) '())
              (let ((body (make-string 65536 :initial-element #\x)))
                (loop repeat 60
                      while (tail-subscribers broker)
                      do (let ((answer (exchange
                                        worker-client
                                        (request-line "send"
                                                      (list "to" "human" "text" body)))))
                           (is (hash-table-p (value-of answer))
                               "the send is accepted while the subscriber overflows: ~S"
                               (plain answer)))))
              (wait-until (lambda () (null (tail-subscribers broker))) 2)
              (is (null (tail-subscribers broker)) "the overflowed subscriber was removed")
              (tail-expect-end subscriber "overflowed subscriber" 1)
              (let ((lines (remove-if-not
                            (lambda (line)
                              (or (search "subscriber" line) (search "overflow" line)))
                            (tail-log-lines log))))
                (is (= 1 (length lines))
                    "the overflow logged one line about it: ~S" (tail-log-lines log))
                (when lines
                  (is (search "dropped 1 subscriber" (first lines))
                      "the line says how many subscribers were dropped: ~S" (first lines))))
              (is (hash-table-p (posted worker-client "human" "mail goes on"))
                  "mail still goes on after the overflow"))))))))

(test a-subscriber-that-reads-events-receives-more-than-the-outbox-bound
  ;; The outbox counts reset when the connection's thread takes the outbox, so a reading
  ;; subscriber can receive more than the bound in total and stay subscribed.
  (with-broker (broker directory log :limits '(:outbox-events 5))
    (let ((worker (make-live broker directory "worker" :project "postal")))
      (with-client (worker-client (socket-path worker directory))
        (is (greeted-p worker-client))
        (with-client (subscriber (owner-socket-path :human directory))
          (is (owner-greeted-p subscriber :human))
          (let ((value (tail-answer-value subscriber 0 :label "reset tail")))
            (when value
              (dotimes (n 12)
                (let* ((sent (posted worker-client "human" (format nil "message ~D" n)))
                       (message (and (hash-table-p sent) (get-field sent "message")))
                       (event (tail-receive-event subscriber
                                                  :label (format nil "reset event ~D" n)
                                                  :name "message")))
                  (is (hash-table-p sent) "the send ~D is accepted: ~S" n (plain sent))
                  (when (and event message)
                    (is (equal message (get-field event "message"))))))
              (is (= 1 (length (tail-subscribers broker)))
                  "the reading subscriber stays subscribed")
              (is (null (remove-if-not (lambda (line) (search "overflow" line))
                                       (tail-log-lines log)))
                  "no overflow was logged: ~S" (tail-log-lines log)))))))))

;;;; 5. Slow reader (EX-4).

(test a-slow-subscriber-is-ended-by-the-write-limit-and-sends-go-on
  (with-broker (broker directory log :limits '(:answer-limit 1))
    (let ((worker (make-live broker directory "worker" :project "postal")))
      (with-client (worker-client (socket-path worker directory))
        (is (greeted-p worker-client))
        (with-client (subscriber (owner-socket-path :human directory))
          (is (owner-greeted-p subscriber :human))
          (let ((value (tail-answer-value subscriber 0 :full t :label "slow reader tail")))
            (when value
              (setf (car log) '())
              (let* ((body (make-string 65530 :initial-element #\y))
                     (start (get-internal-real-time)))
                (dotimes (n 10)
                  (let ((answer (exchange
                                 worker-client
                                 (request-line "send"
                                               (list "to" "human" "text"
                                                     (format nil "~D~A" n body))))))
                    (is (hash-table-p (value-of answer))
                        "the send ~D is accepted: ~S" n (plain answer))))
                (let ((elapsed (/ (- (get-internal-real-time) start)
                                  internal-time-units-per-second)))
                  (is (< elapsed 4)
                      "the sends did not wait for the slow subscriber: ~A s" elapsed))
                (wait-until (lambda () (null (tail-subscribers broker))) 2)
                (is (null (tail-subscribers broker)) "the slow subscriber was dropped")
                (tail-expect-end subscriber "slow subscriber" 1)
                (is (null (remove-if-not (lambda (line) (search "overflow" line))
                                         (tail-log-lines log)))
                    "the subscriber was ended by the write limit, not the outbox bound")
                (is (hash-table-p (posted worker-client "human" "after the slow reader"))
                    "mail still goes on after the slow subscriber ends")))))))))

;;;; 6. The 30 000-delivery wake (EX-4, RV-037 F-9).

(test wake-fact-over-30000-deliveries-is-delivered-then-the-next-event
  (with-broker (broker directory log)
    (declare (ignore log))
    (let ((worker (make-live broker directory "worker" :project "postal")))
      (with-client (worker-client (socket-path worker directory))
        (is (greeted-p worker-client))
        (with-client (subscriber (owner-socket-path :human directory))
          (is (owner-greeted-p subscriber :human))
          (let ((value (tail-answer-value subscriber 0 :label "big wake tail")))
            (when value
              (let* ((launch (launch-id-text worker))
                     (deliveries (tail-insert-bulk-deliveries launch 30000)))
                (is (= 30000 (length deliveries)))
                (multiple-value-bind (failures changed-p)
                    (postal-broker/broker::commit-change
                     broker nil
                     (lambda ()
                       (values (list (list :wakes-changed
                                           :launch launch
                                           :status :waiting
                                           :deliveries deliveries))
                               nil nil)))
                  (is (null failures) "the synthetic wake fact committed: ~S" failures)
                  (is (not (null changed-p)) "the change was made"))
                (let ((event (tail-receive-event subscriber :seconds 3
                                                            :label "30000 wake"
                                                            :name "wake")))
                  (when event
                    (is (equal launch (get-field event "launch")))
                    (is (eql 30000 (get-field event "count")))
                    (is (= 100 (length (items-of (get-field event "deliveries")))))
                    (is (eq t (get-field event "truncated")))
                    (is (equal "waiting" (get-field event "status")))))
                (let* ((sent (posted worker-client "human" "after the 30000 wake"))
                       (next (tail-receive-event subscriber :seconds 2
                                                           :label "next after wake"
                                                           :name "message")))
                  (when next
                    (is (equal (get-field sent "message") (get-field next "message")))))
                (is (= 1 (length (tail-subscribers broker))) "still subscribed")))))))))

;;;; 7. Context failure (EX-2, RV-037 F-11).

(test a-context-read-failure-leaves-the-change-committed-and-notifies
  ;; The savepoint keeps the transaction usable: the agent's send commits although
  ;; read-event-context fails, and the subscriber drops while the change goes on.
  (with-broker (broker directory log)
    (with-temporary-directory (scratch)
      (let* ((worker (make-live broker directory "alice" :project "postal"))
             (script (make-recorder scratch :name "rec"))
             (output (recorder-output scratch "rec")))
        (with-client (worker-client (socket-path worker directory))
          (is (greeted-p worker-client))
          (with-client (subscriber (owner-socket-path :human directory))
            (is (owner-greeted-p subscriber :human))
            (let ((value (tail-answer-value subscriber 0 :label "context failure tail")))
              (when value
                (with-notifier (notifier script (lambda (line) (declare (ignore line))))
                  (setf (postal-broker/broker::broker-notifier broker) notifier)
                  ;; One send, the agent's letter to human, runs with the subscriber attached and
                  ;; the context read failing: it must commit, be answered and notify.
                  (let ((agent-sent nil))
                    (setf (car log) '())
                    (call-with-wrapper
                        'postal-broker/store::read-event-context
                        (lambda (&rest arguments)
                          (declare (ignore arguments))
                          (pomo:execute "select 1/0"))
                        (lambda ()
                          (setf agent-sent (posted worker-client "human"
                                                   "please look at this"))))
                    (let ((message (and (hash-table-p agent-sent)
                                        (get-field agent-sent "message"))))
                      (is (stringp message) "the send is answered: ~S" agent-sent)
                      (when (stringp message)
                        (is (= 1 (pomo:query "select count(*) from messages where id = $1"
                                             message :single))
                            "the send committed past the savepoint rollback")))
                    (is (hash-table-p agent-sent) "the agent's send to human is accepted")
                    (let ((calls (await-recorder output)))
                      (is (= 1 (length calls))
                          "the notifier got the letter to human: ~S" calls)
                      (when calls
                        (is (equal "postal: alice (postal)" (nth 5 (first calls))))
                        (is (search "please look at this" (nth 6 (first calls))))))
                    (wait-until (lambda () (null (tail-subscribers broker))) 1)
                    (is (null (tail-subscribers broker)) "the subscriber was dropped")
                    (tail-expect-end subscriber "subscriber after context failure" 1)
                    (let ((lines (remove-if-not
                                  (lambda (line)
                                    (and (search "publication failed" line)
                                         (search "dropped 1 subscriber" line)))
                                  (tail-log-lines log))))
                      (is (= 1 (length lines))
                          "the context failure was logged once with its drop count: ~S"
                          (tail-log-lines log)))))))))))))

;;;; 8. Publication failure (EX-2).

(test a-publication-failure-still-answers-runs-effects-and-drops-subscribers
  (with-broker (broker directory log)
    (with-temporary-directory (scratch)
      (let* ((worker (make-live broker directory "alice" :project "postal"))
             (script (make-recorder scratch :name "rec"))
             (output (recorder-output scratch "rec")))
        (with-client (worker-client (socket-path worker directory))
          (is (greeted-p worker-client))
          (with-client (subscriber (owner-socket-path :human directory))
            (is (owner-greeted-p subscriber :human))
            (let ((value (tail-answer-value subscriber 0 :label "publication failure tail")))
              (when value
                (with-notifier (notifier script (lambda (line) (declare (ignore line))))
                  (setf (postal-broker/broker::broker-notifier broker) notifier)
                  (setf (car log) '())
                  (let ((sent nil))
                    (call-with-failure
                        'postal-broker/core/events:fact-events
                        (lambda ()
                          (setf sent (posted worker-client "human" "still delivered"))))
                    (is (hash-table-p sent) "the send is still answered: ~S" (plain sent))
                    (when (hash-table-p sent)
                      (is (= 1 (pomo:query "select count(*) from messages where id = $1"
                                           (get-field sent "message") :single))
                          "the message is stored"))
                    (let ((calls (await-recorder output)))
                      (is (= 1 (length calls)) "the notification effect ran: ~S" calls))
                    (wait-until (lambda () (null (tail-subscribers broker))) 1)
                    (is (null (tail-subscribers broker)) "the subscriber was dropped")
                    (tail-expect-end subscriber "subscriber after publication failure" 1)
                    (let ((lines (remove-if-not
                                  (lambda (line)
                                    (and (search *failure* line)
                                         (search "subscriber" line)))
                                  (tail-log-lines log))))
                      (is (= 1 (length lines))
                          "the publication failure was logged once: ~S"
                          (tail-log-lines log)))))))))))))

;;;; 9. The event's time (EX-2).

(test live-event-at-equals-the-same-message-at-in-a-later-history
  (with-broker (broker directory log)
    (declare (ignore log))
    (let ((worker (make-live broker directory "worker" :project "postal")))
      (with-client (worker-client (socket-path worker directory))
        (is (greeted-p worker-client))
        (with-client (subscriber (owner-socket-path :human directory))
          (is (owner-greeted-p subscriber :human))
          (let ((value (tail-answer-value subscriber 0 :label "at tail")))
            (when value
              (let* ((sent (posted worker-client "human" "timed"))
                     (message (get-field sent "message"))
                     (live (tail-receive-event subscriber :label "timed live"
                                                          :name "message")))
                (when live
                  (let ((at (get-field live "at")))
                    (is (equal message (get-field live "message")))
                    (is (equal at (message-sent-at message))
                        "the live event's at is the stored sent_at")
                    (with-owner-client (historian :human directory)
                      (let ((history (tail-answer-value historian 20 :label "at history")))
                        (when history
                          (let* ((events (items-of (get-field history "events")))
                                 (historical
                                   (find-if
                                    (lambda (event)
                                      (and (equal "message" (get-field event "event"))
                                           (equal message (get-field event "message"))))
                                    events)))
                            (is (hash-table-p historical)
                                "the message is in history: ~S" (plain events))
                            (when historical
                              (is (equal at (get-field historical "at"))
                                  "the live at equals the history at"))))))))))))))))

;;;; 10. History is less than live (EX-5).

(test history-is-less-than-live-for-wakes-runs-caps-and-uses-the-row-now
  (with-broker (broker directory log)
    (declare (ignore log))
    (let* ((worker (make-live broker directory "worker"
                              :project "old" :harness "old-harness" :confinement "jailed"))
           (launch (launch-id-text worker))
           (hint1 (test-uuid 900001))
           (hint2 (test-uuid 900002)))
      (with-client (subscriber (owner-socket-path :human directory))
        (is (owner-greeted-p subscriber :human))
        (let ((value (tail-answer-value subscriber 0 :label "history less tail")))
          (when value
            (with-owner-client (sender :human directory)
              (let* ((sent (posted sender worker "status now"))
                     (delivery (get-field sent "delivery"))
                     (message (get-field sent "message"))
                     (quiet-sent (posted sender worker "quiet status" "quiet" t))
                     (quiet-message (and (hash-table-p quiet-sent)
                                         (get-field quiet-sent "message"))))
                (is (stringp quiet-message) "the quiet send is answered: ~S" quiet-sent)
                (let ((event (tail-receive-event subscriber :label "live message"
                                                              :name "message")))
                  (when event
                    (is (equal "waiting" (get-field event "wake")))))
                (let ((event (tail-receive-event subscriber :label "live quiet message"
                                                              :name "message")))
                  (when event
                    (is (equal quiet-message (get-field event "message")))
                    (is (equal "quiet" (get-field event "wake")))))
                ;; A wakes-changed fact is live only.
                (multiple-value-bind (failures changed-p)
                    (postal-broker/broker::commit-change
                     broker nil
                     (lambda ()
                       (values (list (list :wakes-changed
                                           :launch launch
                                           :status :requested
                                           :deliveries (list delivery)))
                               nil nil)))
                  (is (null failures))
                  (is (not (null changed-p))))
                (let ((event (tail-receive-event subscriber :label "live wakes-changed"
                                                              :name "wake")))
                  (when event
                    (is (equal "requested" (get-field event "status")))
                    (is (eq 'null (get-field event "hint")))))
                ;; A cap change is live only.
                (multiple-value-bind (failures changed-p)
                    (postal-broker/broker::commit-change
                     broker nil
                     (lambda ()
                       (values (list (list :cap-set :launch launch :cap 7))
                               nil nil)))
                  (is (null failures))
                  (is (not (null changed-p))))
                (let ((event (tail-receive-event subscriber :label "live cap"
                                                              :name "cap")))
                  (when event
                    (is (eql 7 (get-field event "cap")))))
                ;; A retried wake: two hints, the second covering the delivery.
                (pomo:execute
                 "insert into hints (id, launch, started_at, outcome, ended_at, reason)
                  values ($1, $2, now() - interval '20 seconds', 'no-effect',
                          now() - interval '19 seconds', 'retried'),
                         ($3, $2, now() - interval '10 seconds', null, null, null)"
                 hint1 launch hint2)
                (pomo:execute "update wakes set hint = $2, attempts = 2
                               where delivery = $1"
                              delivery hint2)
                ;; A new run in another project is live only, and updates the launch row now.
                (register directory "worker" :run *new-run* :project "new"
                          :harness "codex" :confinement "unjailed")
                (check-launches broker)
                (let ((event (tail-receive-event subscriber :label "live new run"
                                                              :name "launch")))
                  (when event
                    (is (equal "new-run" (get-field event "change")))
                    (is (equal "new" (get-field event "project")))))
                ;; Later history has hint wake events without deliveries, no wakes-changed,
                ;; cap or new-run event, the row's current launch fields, and the status now.
                (with-owner-client (historian :human directory)
                  (let ((history (tail-answer-value historian 50 :label "history less")))
                    (when history
                      (let* ((events (items-of (get-field history "events")))
                             (wakes (remove-if-not
                                     (lambda (event)
                                       (tail-event-p event "wake"))
                                     events))
                             (registered
                               (find-if
                                (lambda (event)
                                  (and (tail-event-p event "launch")
                                       (equal launch (get-field event "launch"))
                                       (equal "registered" (get-field event "change"))))
                                events))
                             (ended
                               (find-if
                                (lambda (event)
                                  (and (tail-event-p event "wake-result")
                                       (equal hint1 (get-field event "hint"))))
                                events))
                             (history-message
                               (find-if
                                (lambda (event)
                                  (and (tail-event-p event "message")
                                       (equal message (get-field event "message"))))
                                events))
                             (quiet-history
                               (find-if
                                (lambda (event)
                                  (and (tail-event-p event "message")
                                       (equal quiet-message (get-field event "message"))))
                                events)))
                        (is (= 2 (length wakes))
                            "two hint-starts in history: ~S" (mapcar #'plain wakes))
                        (dolist (wake wakes)
                          (is (equal launch (get-field wake "launch")))
                          (is (equal "new" (get-field wake "project")))
                          (is (equal "attempting" (get-field wake "status")))
                          (is (eq 'null (get-field wake "count")))
                          (is (eq 'null (get-field wake "deliveries")))
                          (is (eq 'null (get-field wake "truncated"))))
                        (is (null (find-if
                                   (lambda (event)
                                     (and (tail-event-p event "wake")
                                          (equal "requested"
                                                 (get-field event "status"))))
                                   events))
                            "no wakes-changed in history")
                        (is (null (find-if (lambda (event)
                                             (tail-event-p event "cap"))
                                           events))
                            "no cap change in history")
                        (is (null (find-if
                                   (lambda (event)
                                     (and (tail-event-p event "launch")
                                          (equal launch (get-field event "launch"))
                                          (equal "new-run" (get-field event "change"))))
                                   events))
                            "no new-run in history")
                        (is (hash-table-p registered) "the registered launch is in history")
                        (when registered
                          (is (equal "new" (get-field registered "project")))
                          (is (equal "codex" (get-field registered "harness")))
                          (is (equal "unjailed" (get-field registered "confinement"))))
                        (is (hash-table-p ended) "the first hint's result is in history")
                        (when ended
                          (is (equal "no-effect" (get-field ended "outcome")))
                          (is (equal "retried" (get-field ended "reason"))))
                        (is (= 1 (length (remove-if-not
                                          (lambda (event)
                                            (tail-event-p event "launch"))
                                          events)))
                            "only the registered launch event is in history")
                        (is (hash-table-p history-message)
                            "the message is in history: ~S" (mapcar #'plain events))
                        (when history-message
                          (is (equal "requested" (get-field history-message "wake"))
                              "a history message's wake is the status now")
                          (tail-expect-message history-message message
                                               "human" nil launch "new"
                                               "history message parties"))
                        (is (hash-table-p quiet-history)
                            "the quiet message is in history: ~S" (mapcar #'plain events))
                        (when quiet-history
                          (is (equal "quiet" (get-field quiet-history "wake"))
                              "a quiet history message's wake is quiet"))))))))))))))

(test history-and-live-ack-of-a-notice-carry-the-retired-launch-and-projects
  (with-broker (broker directory log)
    (declare (ignore log))
    (with-ending-launches (broker directory end
                           (alice "alice" :project "alpha")
                           (bob "bob" :project "beta"))
      (with-client (alice-client (socket-path alice directory))
        (is (greeted-p alice-client))
        (with-client (subscriber (owner-socket-path :human directory))
          (is (owner-greeted-p subscriber :human))
          (let ((value (tail-answer-value subscriber 0 :label "notice ack tail")))
            (when value
              (let* ((sent (posted alice-client bob "hello bob"))
                     (message (get-field sent "message")))
                (retire broker end bob)
                (let* ((notice-row (first (pomo:query
                                           "select m.id::text, d.id::text
                                            from messages m
                                            join deliveries d on d.message = m.id
                                            where m.kind = 'stranded-notice'
                                              and m.notice_of = $1"
                                           message)))
                       (notice-message (first notice-row))
                       (notice-delivery (second notice-row)))
                  (is (stringp notice-message))
                  (is (stringp notice-delivery))
                  (let ((ack (value-of (ask alice-client "ack" "deliveries"
                                            (vector notice-delivery)))))
                    (is (hash-table-p ack) "the notice was acknowledged: ~S" (plain ack)))
                  (let* ((live-events
                           (tail-collect-until
                            subscriber
                            (lambda (event)
                              (and (tail-event-p event "ack")
                                   (equal notice-delivery (get-field event "delivery"))))))
                         (live-events (append live-events
                                              (tail-drain-events subscriber :seconds 0.05)))
                         (acks (remove-if-not
                                (lambda (event)
                                  (and (tail-event-p event "ack")
                                       (equal notice-delivery
                                              (get-field event "delivery"))))
                                live-events))
                         (live-message
                           (find-if (lambda (event)
                                      (and (tail-event-p event "message")
                                           (equal message (get-field event "message"))))
                                    live-events)))
                    (is (= 1 (length acks)) "the live ack arrived once: ~S"
                        (mapcar #'plain live-events))
                    (when (first acks)
                      (tail-expect-ack (first acks)
                                       notice-delivery notice-message
                                       nil nil
                                       (launch-id-text alice) "alpha"
                                       (launch-id-text bob) "beta"
                                       "live notice ack"))
                    (is (hash-table-p live-message)
                        "the live message arrived before the ack: ~S"
                        (mapcar #'plain live-events))
                    (when live-message
                      (tail-expect-message live-message message
                                           (launch-id-text alice) "alpha"
                                           (launch-id-text bob) "beta"
                                           "live message"))
                    (with-owner-client (historian :human directory)
                      (let ((history (tail-answer-value historian 50
                                                       :label "notice ack history")))
                        (when history
                          (let* ((events (items-of (get-field history "events")))
                                 (history-acks
                                   (remove-if-not
                                    (lambda (event)
                                      (and (tail-event-p event "ack")
                                           (equal notice-delivery
                                                  (get-field event "delivery"))))
                                    events))
                                 (history-message
                                   (find-if
                                    (lambda (event)
                                      (and (tail-event-p event "message")
                                           (equal message (get-field event "message"))))
                                    events)))
                            (is (= 1 (length history-acks))
                                "the notice ack is in history once: ~S"
                                (mapcar #'plain events))
                            (when (first history-acks)
                              (tail-expect-ack (first history-acks)
                                               notice-delivery notice-message
                                               nil nil
                                               (launch-id-text alice) "alpha"
                                               (launch-id-text bob) "beta"
                                               "history notice ack"))
                            (is (hash-table-p history-message)
                                "the message is in history: ~S" (mapcar #'plain events))
                            (when history-message
                              (tail-expect-message history-message message
                                                   (launch-id-text alice) "alpha"
                                                   (launch-id-text bob) "beta"
                                                   "history message"))))))))))))))))

(test two-projects-to-human-ack-each-message-and-ack-once-with-sender-project
  (with-broker (broker directory log)
    (declare (ignore log))
    (let ((sender-a (make-live broker directory "sender-a" :project "A"))
          (sender-b (make-live broker directory "sender-b" :project "B")))
      (with-client (a-client (socket-path sender-a directory))
        (is (greeted-p a-client))
        (with-client (b-client (socket-path sender-b directory))
          (is (greeted-p b-client))
          (with-client (subscriber (owner-socket-path :human directory))
            (is (owner-greeted-p subscriber :human))
            (let ((value (tail-answer-value subscriber 0 :label "two projects tail")))
              (when value
                (let* ((sent-a (posted a-client "human" "from A"))
                       (sent-b (posted b-client "human" "from B"))
                       (message-a (get-field sent-a "message"))
                       (message-b (get-field sent-b "message"))
                       (delivery-a (get-field sent-a "delivery"))
                       (delivery-b (get-field sent-b "delivery"))
                       (live-messages (list (tail-receive-event subscriber
                                                                 :label "A live message"
                                                                 :name "message")
                                            (tail-receive-event subscriber
                                                                 :label "B live message"
                                                                 :name "message"))))
                  (flet ((ack (client line)
                           (let ((answer (exchange client line)))
                             (is (hash-table-p (value-of answer))
                                 "the human's ack is accepted: ~S" (plain answer)))))
                    (with-owner-client (human :human directory)
                      (ack human (request-line "ack"
                                               (list "deliveries"
                                                     (vector delivery-a delivery-b))))))
                  (let* ((live-acks (list (tail-receive-event subscriber
                                                               :label "A live ack"
                                                               :name "ack")
                                          (tail-receive-event subscriber
                                                               :label "B live ack"
                                                               :name "ack")))
                         (live-all (append live-messages live-acks
                                           (tail-drain-events subscriber :seconds 0.05))))
                    (labels ((message-in (events id from from-project)
                               (let ((matches
                                       (remove-if-not
                                        (lambda (event)
                                          (and (tail-event-p event "message")
                                               (equal id (get-field event "message"))))
                                        events)))
                                 (is (= 1 (length matches))
                                     "message ~A from ~A once: ~S"
                                     id from-project (mapcar #'plain events))
                                 (tail-expect-message (first matches)
                                                      id from from-project
                                                      "human" nil
                                                      (format nil "live message ~A" from-project))))
                             (ack-in (events delivery message from from-project)
                               (let ((matches
                                       (remove-if-not
                                        (lambda (event)
                                          (and (tail-event-p event "ack")
                                               (equal delivery (get-field event "delivery"))))
                                        events)))
                                 (is (= 1 (length matches))
                                     "ack ~A from ~A once: ~S"
                                     delivery from-project (mapcar #'plain events))
                                 (tail-expect-ack (first matches)
                                                  delivery message
                                                  from from-project
                                                  "human" nil
                                                  nil nil
                                                  (format nil "live ack ~A" from-project)))))
                      (message-in live-all message-a (launch-id-text sender-a) "A")
                      (message-in live-all message-b (launch-id-text sender-b) "B")
                      (ack-in live-all delivery-a message-a (launch-id-text sender-a) "A")
                      (ack-in live-all delivery-b message-b (launch-id-text sender-b) "B"))
                    (with-owner-client (historian :human directory)
                      (let ((history (tail-answer-value historian 50
                                                       :label "two projects history")))
                        (when history
                          (let ((events (items-of (get-field history "events"))))
                            (labels ((message-in (id from from-project)
                                       (let ((matches
                                               (remove-if-not
                                                (lambda (event)
                                                  (and (tail-event-p event "message")
                                                       (equal id
                                                              (get-field event "message"))))
                                                events)))
                                         (is (= 1 (length matches))
                                             "history message ~A from ~A once: ~S"
                                             id from-project (mapcar #'plain events))
                                         (tail-expect-message (first matches)
                                                              id from from-project
                                                              "human" nil
                                                              (format nil
                                                                      "history message ~A"
                                                                      from-project))))
                                     (ack-in (delivery message from from-project)
                                       (let ((matches
                                               (remove-if-not
                                                (lambda (event)
                                                  (and (tail-event-p event "ack")
                                                       (equal delivery
                                                              (get-field event
                                                                         "delivery"))))
                                                events)))
                                         (is (= 1 (length matches))
                                             "history ack ~A from ~A once: ~S"
                                             delivery from-project
                                             (mapcar #'plain events))
                                         (tail-expect-ack (first matches)
                                                          delivery message
                                                          from from-project
                                                          "human" nil
                                                          nil nil
                                                          (format nil
                                                                  "history ack ~A"
                                                                  from-project)))))
                              (message-in message-a (launch-id-text sender-a) "A")
                              (message-in message-b (launch-id-text sender-b) "B")
                              (ack-in delivery-a message-a (launch-id-text sender-a) "A")
                              (ack-in delivery-b message-b (launch-id-text sender-b) "B"))))))))))))))))

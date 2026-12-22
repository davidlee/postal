(in-package #:postal-broker/core/tests)
(in-suite :core)

;;; The expected facts are written out, so that a missing or misnamed value fails.

(defparameter *launch-id* (parse-launch-id "postal.2@1707857-1797296380" "/tmp/x"))
(defparameter *new-run-uuid* "22222222-2222-4222-8222-222222222222")

(defparameter *registered*
  '(:launch-registered
    :launch "postal.2@1707857-1797296380"
    :boot "c1d7e0a4-3b52-4f0e-8a86-2f4f0b7d9e11"
    :pid-namespace 4026531836
    :start-ticks 48211734
    :run "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e"
    :project "postal"
    :worktree "/home/david/dev/postal"
    :harness "claude"
    :confinement "jailed"
    :send-cap nil)
  "The fact that follows from the registration of PARSE-EXAMPLE.")

(defparameter *registered-with-cap*
  '(:launch-registered
    :launch "postal.2@1707857-1797296380"
    :boot "c1d7e0a4-3b52-4f0e-8a86-2f4f0b7d9e11"
    :pid-namespace 4026531836
    :start-ticks 48211734
    :run "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e"
    :project "postal"
    :worktree "/home/david/dev/postal"
    :harness "claude"
    :confinement "jailed"
    :send-cap 10)
  "The fact of the registration of PARSE-EXAMPLE with a send_cap of 10.")

(defparameter *new-run-started*
  '(:run-started
    :launch "postal.2@1707857-1797296380"
    :run "22222222-2222-4222-8222-222222222222"
    :project "other"
    :worktree "/tmp/other"
    :harness "codex"
    :confinement "unjailed"
    :send-cap nil
    :conversation nil)
  "The fact that follows from the registration of NEW-RUN-FILE.")

(defparameter *new-run-started-with-cap*
  '(:run-started
    :launch "postal.2@1707857-1797296380"
    :run "22222222-2222-4222-8222-222222222222"
    :project "other"
    :worktree "/tmp/other"
    :harness "codex"
    :confinement "unjailed"
    :send-cap 10
    :conversation nil)
  "The fact of NEW-RUN-FILE with a send_cap of 10.")

(defun new-run-file (&key (run *new-run-uuid*) process send-cap)
  "A registration whose every fact about the run is new. PROCESS is an alist of changes
to the process that it names."
  (parse-example :set `(("run" . ,(json-string run))
                        ("project" . "\"other\"")
                        ("worktree" . "\"/tmp/other\"")
                        ("harness" . "\"codex\"")
                        ("confinement" . "\"unjailed\"")
                        ,@(and send-cap
                               (list (cons "send_cap" (princ-to-string send-cap))))
                        ,@process)))

(defun files-naming-another-process ()
  "Registrations of a new run, each with one other value in its process."
  (loop for change in `(("boot" . ,(json-string *other-boot-uuid*))
                        ("pid_namespace" . "4026531837")
                        ("start_ticks" . "48211735"))
        collect (new-run-file :process (list change))))

(defun every-file ()
  "What a check can find: no good file, the stored run, a new run, or another process."
  (list* nil (parse-example) (new-run-file) (files-naming-another-process)))

(defparameter *every-conclusion*
  '((:present) (:unknown) (:gone :process-ended) (:gone :rebooted))
  "What CONCLUDE can return.")

(defun example-process (&key (pid 1707857) (boot *boot-uuid*))
  (make-process-identity :pid pid :boot boot
                         :pid-namespace 4026531836 :start-ticks 48211734))

(defun stored (&key conversation retired-p turn (sends 0) send-cap cap-override project)
  "The row of the launch that PARSE-EXAMPLE registered."
  (make-stored-launch :boot *boot-uuid* :pid-namespace 4026531836
                      :start-ticks 48211734 :run *run-uuid*
                      :project project :conversation conversation :turn turn :sends sends
                      :send-cap send-cap :cap-override cap-override
                      :retired-p retired-p))

(defun state-of (stored &key attachments socket-open-p (launch-id *launch-id*))
  (make-state :launch-id launch-id :stored stored
              :attachments attachments :socket-open-p socket-open-p))

;;; The check

(defun expect-check (stored file conclusion facts &key when-closed when-open)
  "Check the decision with the socket closed and open. The last two arguments are the
effects expected. The memory must never change."
  (loop with attachments = (attached '(:a))
        with check = (apply #'make-check file conclusion)
        for (socket-open-p effects) in `((nil ,when-closed) (t ,when-open))
        for state = (state-of stored :attachments attachments
                                     :socket-open-p socket-open-p)
        do (is (equal (list facts attachments effects)
                      (multiple-value-list (decide state check)))
               "~S, ~S, ~S, socket open: ~S" stored file conclusion socket-open-p)))

(defun expect-socket-only (stored file conclusion &optional facts)
  "Check that the launch stays live: the one effect is to open a socket that is closed."
  (expect-check stored file conclusion facts :when-closed '((:open-socket))))

(defun effect-parts (effect)
  "EFFECT, with a :WAKE request as its connection, ID and conversation."
  (if (eq (first effect) :wake)
      (let ((request (third effect)))
        (list :wake (second effect)
              (wake-request-id request)
              (wake-request-conversation request)))
      effect))

(test a-retired-launch-never-becomes-live
  (dolist (file (every-file))
    (dolist (conclusion *every-conclusion*)
      (expect-check (stored :retired-p t) file conclusion '()
                    :when-closed '((:delete-files))
                    :when-open '((:delete-files))))))

(test a-gone-launch-retires
  (loop for (evidence fact)
          in '((:process-ended (:launch-retired :launch "postal.2@1707857-1797296380"
                                                :evidence :process-ended))
               (:rebooted (:launch-retired :launch "postal.2@1707857-1797296380"
                                           :evidence :rebooted)))
        do (dolist (file (every-file))
             (expect-check (stored) file (list :gone evidence) (list fact)
                           :when-closed '((:close-socket) (:delete-files))
                           :when-open '((:close-socket) (:delete-files))))))

(test a-new-run-replaces-the-facts
  (expect-socket-only (stored :conversation *conversation*) (new-run-file) '(:present)
                      (list *new-run-started*)))

(test a-live-launch-without-a-socket-opens-one
  (expect-socket-only (stored) nil '(:present))
  (expect-socket-only (stored) (parse-example) '(:present)))

(test the-same-run-changes-nothing
  (dolist (stored (list (stored :conversation *conversation*)
                        (stored :conversation *conversation* :send-cap 3)))
    (dolist (file (list (new-run-file :run *run-uuid*)
                        (new-run-file :run *run-uuid* :send-cap 10)))
      (expect-socket-only stored file '(:present)))))

(test a-registration-carries-its-send-cap
  (let ((file (parse-example :set '(("send_cap" . "10")))))
    (expect-check nil file '(:present) (list *registered-with-cap*)
                  :when-closed '((:open-socket))
                  :when-open '((:open-socket)))))

(test a-new-run-carries-its-send-cap
  (let ((stored (stored :conversation *conversation*))
        (file (new-run-file :send-cap 10)))
    (expect-socket-only stored file '(:present)
                        (list *new-run-started-with-cap*))
    (expect-accepted-hello stored (adapter-hello) file
                           (list *new-run-started-with-cap*) '(:b :a))))

(test a-file-naming-another-process-changes-nothing
  (dolist (file (files-naming-another-process))
    (expect-socket-only (stored :conversation *conversation*) file '(:present))))

(test a-present-launch-is-registered
  (expect-check nil (parse-example) '(:present) (list *registered*)
                :when-closed '((:open-socket)) :when-open '((:open-socket))))

(test a-file-of-a-gone-process-is-deleted
  (dolist (evidence '(:process-ended :rebooted))
    (expect-check nil (parse-example) (list :gone evidence) '()
                  :when-closed '((:delete-files)) :when-open '((:delete-files)))))

(test nothing-stored-and-no-good-file-does-nothing
  (dolist (conclusion *every-conclusion*)
    (expect-check nil nil conclusion '())))

(test unknown-retires-nothing
  (expect-socket-only (stored) nil '(:unknown))
  (expect-socket-only (stored) (parse-example) '(:unknown))
  (expect-socket-only (stored) (new-run-file) '(:unknown) (list *new-run-started*))
  (dolist (file (files-naming-another-process))
    (expect-socket-only (stored) file '(:unknown)))
  (dolist (file (every-file))
    (expect-check nil file '(:unknown) '())))

(test the-stored-process-is-checked-before-the-files
  (let ((other-file (first (files-naming-another-process))))
    (flet ((expect-process (expected stored file)
             (is (equalp expected (process-to-check (state-of stored) file))
                 "~S, ~S" stored file)))
      (expect-process (example-process) (stored) nil)
      (expect-process (example-process) (stored) other-file)
      (expect-process (example-process) nil (parse-example))
      (expect-process (example-process :boot *other-boot-uuid*) nil other-file)
      (expect-process nil nil nil))))

(test another-launch-id-names-another-process
  (let ((launch-id (parse-launch-id "postal.3@4242-1797296380" "/tmp/x")))
    (is (equalp (example-process :pid 4242)
                (process-to-check (state-of (stored) :launch-id launch-id) nil)))
    (is (equalp (example-process :pid 4242)
                (process-to-check (state-of nil :launch-id launch-id) (parse-example))))
    (is (equal '((:launch-retired :launch "postal.3@4242-1797296380" :evidence :rebooted))
               (decide (state-of (stored) :launch-id launch-id)
                       (make-check nil :gone :rebooted))))))

(test a-file-can-name-another-process
  (let ((live (state-of (stored))))
    (dolist (file (files-naming-another-process))
      (is (names-another-process-p live file))
      (is (not (names-another-process-p (state-of nil) file))))
    (is (not (names-another-process-p live (new-run-file))))
    (is (not (names-another-process-p live nil)))))

;;; Requests and connections

(defparameter *hello-answer*
  (format nil "{\"type\":\"result\",\"id\":~S,\"value\":{\"launch\":~S}}"
          *hello-id* "postal.2@1707857-1797296380"))

(defparameter *report-answer*
  (format nil "{\"type\":\"result\",\"id\":~S,\"value\":{}}" *report-id*))

(defun turn-report-answer (pending deliveries)
  "The whole answer line of an accepted report-turn, with PENDING and DELIVERIES."
  (format nil
          "{\"type\":\"result\",\"id\":~S,\"value\":{\"pending\":~D,\"deliveries\":~A}}"
          *report-id* pending (json-strings deliveries)))

(defun report-notice-request (deliveries)
  "A report-notice request naming DELIVERIES."
  (mail-request :report-notice "deliveries" (json-strings deliveries)))

(defun readable-effect (effect)
  "EFFECT, with an answer as the code and id of an error, or else as its line."
  (destructuring-bind (name &optional connection answer) effect
    (cond ((null answer) effect)
          ((typep answer 'protocol-error)
           (list name connection (answer-summary answer)))
          (t
           (list name connection (sb-ext:octets-to-string (message-line answer)))))))

(defun expect-request (stored input facts connections effects
                       &key (attachments (attached '(:a))))
  "Check the decision with the socket closed and open. CONNECTIONS are the attached ones
expected, newest first, and EFFECTS are as READABLE-EFFECT gives them."
  (dolist (socket-open-p '(nil t))
    (destructuring-bind (actual-facts memory actual-effects)
        (multiple-value-list
         (decide (state-of stored :attachments attachments :socket-open-p socket-open-p)
                 input))
      (is (equal (list facts connections effects)
                 (list actual-facts
                       (mapcar #'attachment-connection memory)
                       (mapcar #'readable-effect actual-effects)))
          "~S, ~S" stored input))))

(defun expect-accepted-hello (stored hello file facts connections)
  "Check the hello of connection :B, where :A is attached."
  (expect-request stored (make-hello-received :b hello file)
                  facts connections `((:answer :b ,*hello-answer*))))

(test a-retired-launch-answers-retired
  (flet ((expect-retired (id input)
           (expect-request (stored :retired-p t :conversation "another") input
                           '() '(:a) `((:answer :b (:retired ,id))
                                       (:close-connection :b)))))
    (dolist (hello (list (adapter-hello) (hook-hello)))
      (dolist (file (every-file))
        (expect-retired *hello-id* (make-hello-received :b hello file))))
    (dolist (run (list *run-uuid* *earlier-run-uuid*))
      (dolist (case (list (list (read-message :report) nil)
                          (list (read-message :report-turn) (make-turn-reads 0 '()))
                          (list (report-notice-request (numbered-uuids 1))
                                (list (open-wake 1)))))
        (destructuring-bind (request reads) case
          (expect-retired *report-id*
                          (make-report-received :b run request reads)))))))

(test another-run-clears-the-conversation
  (let ((stored (stored :conversation *conversation*)))
    (expect-accepted-hello stored (adapter-hello) (new-run-file)
                           (list *new-run-started*) '(:b :a))
    (expect-accepted-hello stored (hook-hello) (new-run-file)
                           (list *new-run-started*) '(:a))))

(test the-same-run-keeps-the-conversation
  (expect-accepted-hello (stored :conversation *conversation*) (adapter-hello)
                         (new-run-file :run *run-uuid*) '() '(:b :a)))

(test a-hello-without-a-good-file-starts-no-run
  (dolist (file (cons nil (files-naming-another-process)))
    (expect-accepted-hello (stored) (adapter-hello) file '() '(:b :a))))

(test a-hellos-own-run-starts-no-run
  (dolist (file (list nil (parse-example)))
    (expect-accepted-hello (stored) (adapter-hello :run *earlier-run-uuid*) file
                           '() '(:b :a))))

(test a-hooks-hello-does-not-attach
  (expect-accepted-hello (stored) (hook-hello) (parse-example) '() '(:a)))

(test an-adapters-hello-is-remembered
  (let* ((hello (adapter-hello))
         (memory (nth-value 1 (decide (state-of (stored))
                                      (make-hello-received :b hello nil)))))
    (is (eq hello (attachment-hello (first memory))))))

(test old-run
  (dolist (connection '(:a :b)) ; one that is attached, and a new one
    (dolist (case (list (list (read-message :report) nil)
                        (list (read-message :report-turn) (make-turn-reads 3 (numbered-uuids 1 2)))
                        (list (report-notice-request (numbered-uuids 1))
                              (list (open-wake 1)))))
      (destructuring-bind (request reads) case
        (expect-request (stored :conversation "another" :turn "old" :sends 2)
                        (make-report-received connection *earlier-run-uuid*
                                              request reads)
                        '() '(:a)
                        `((:answer ,connection (:old-run ,*report-id*))))))))

(test a-new-conversation-is-stored
  (dolist (previous (list nil "another" (string-upcase *conversation*)))
    (expect-request (stored :conversation previous)
                    (make-report-received :b *run-uuid* (read-message :report))
                    '((:conversation-changed
                       :launch "postal.2@1707857-1797296380"
                       :conversation "0199c1f2-4a5b-7c6d-8e9f-0a1b2c3d4e5f"))
                    '(:a)
                    `((:answer :b ,*report-answer*)))))

(test the-same-conversation-changes-nothing
  (expect-request (stored :conversation *conversation*)
                  (make-report-received :b *run-uuid* (read-message :report))
                  '() '(:a) `((:answer :b ,*report-answer*))))

(test another-turn-starts-a-new-count
  (let ((request (read-message :report-turn))
        (reads (make-turn-reads 0 '()))
        (answer (turn-report-answer 0 '())))
    (dolist (stored-turn (list nil "other" (string-upcase *turn-uuid*)))
      (expect-request (stored :conversation *conversation* :turn stored-turn
                              :sends 2)
                      (make-report-received :b *run-uuid* request reads)
                      `((:turn-started :launch "postal.2@1707857-1797296380"
                                       :turn ,*turn-uuid*))
                      '(:a)
                      `((:answer :b ,answer))))
    (expect-request (stored :conversation "another" :turn "other" :sends 2)
                    (make-report-received :b *run-uuid* request reads)
                    `((:conversation-changed :launch "postal.2@1707857-1797296380"
                                             :conversation ,*conversation*)
                      (:turn-started :launch "postal.2@1707857-1797296380"
                                     :turn ,*turn-uuid*))
                    '(:a)
                    `((:answer :b ,answer)))))

(test the-same-turn-keeps-the-count
  (let ((request (read-message :report-turn))
        (reads (make-turn-reads 0 '()))
        (answer (turn-report-answer 0 '())))
    (dolist (sends '(0 2 3))
      (expect-request (stored :conversation *conversation* :turn *turn-uuid*
                              :sends sends)
                      (make-report-received :b *run-uuid* request reads)
                      '() '(:a)
                      `((:answer :b ,answer))))
    (expect-request (stored :conversation "another" :turn *turn-uuid* :sends 2)
                    (make-report-received :b *run-uuid* request reads)
                    `((:conversation-changed :launch "postal.2@1707857-1797296380"
                                             :conversation ,*conversation*))
                    '(:a)
                    `((:answer :b ,answer)))))

(test a-turn-report-answers-with-what-is-pending
  (let ((request (read-message :report-turn)))
    (dolist (case (list (list 0 '())
                        (list 2 (numbered-uuids 1 2))
                        (list 250 (reverse (distinct-uuids 100)))))
      (destructuring-bind (pending oldest) case
        (dolist (stored-turn (list *turn-uuid* "other"))
          (let ((facts (and (not (equal stored-turn *turn-uuid*))
                            `((:turn-started :launch "postal.2@1707857-1797296380"
                                             :turn ,*turn-uuid*)))))
            (expect-request
             (stored :conversation *conversation* :turn stored-turn :sends 2)
             (make-report-received :b *run-uuid* request
                                   (make-turn-reads pending oldest))
             facts '(:a)
             `((:answer :b ,(turn-report-answer pending oldest))))))))))

(test a-notice-report-sees-the-open-wakes-it-names
  (let* ((open (list (open-wake 1)
                     (open-wake 2 :status :requested :attempts 1)
                     (open-wake 3 :status :attempting :attempts 1)
                     (open-wake 4)
                     (open-wake 5 :status :attempting :attempts 1 :seen-p t)))
         (request (report-notice-request (numbered-uuids 5 4 3 2 1 2 6))))
    (expect-request (stored)
                    (make-report-received :b *run-uuid* request open)
                    `((:mail-seen :launch "postal.2@1707857-1797296380"
                                  :deliveries ,(numbered-uuids 1 2 3 4))
                      (:wakes-changed :launch "postal.2@1707857-1797296380"
                                      :status :unneeded
                                      :deliveries ,(numbered-uuids 1 4)))
                    '(:a)
                    `((:answer :b ,*report-answer*)))
    (dolist (case (list (list (report-notice-request (numbered-uuids 6))
                              (list (open-wake 1)))
                        (list (report-notice-request '())
                              (list (open-wake 1)))))
      (destructuring-bind (request open) case
        (expect-request (stored)
                        (make-report-received :b *run-uuid* request open)
                        '() '(:a)
                        `((:answer :b ,*report-answer*)))))))

(test a-conversation-report-never-touches-the-turn
  (expect-request (stored :conversation "another" :turn *turn-uuid* :sends 2)
                  (make-report-received :b *run-uuid* (read-message :report))
                  `((:conversation-changed :launch "postal.2@1707857-1797296380"
                                           :conversation ,*conversation*))
                  '(:a)
                  `((:answer :b ,*report-answer*))))

(test a-closed-connection-detaches
  (dolist (stored (list (stored) (stored :retired-p t) nil))
    (loop for (closed left) in '((:a (:b)) (:b (:a)) (:hook (:b :a)))
          do (expect-request stored (make-connection-closed closed) '() left '()
                             :attachments (attached '(:a) '(:b))))))

(test a-request-needs-a-stored-launch
  (let ((state (state-of nil)))
    (dolist (file (list nil (parse-example)))
      (is (refuses-p #'decide
                     (list state (make-hello-received :b (adapter-hello) file)))))
    (is (refuses-p #'decide
                   (list state (make-report-received :b *run-uuid*
                                                     (read-message :report)))))))

;;; Mail requests. The rules themselves are in mail-test: here the facts are stamped with the
;;; launch of the state, the memory stays, and the answer is the effect.

(defun recorded-fact (request value-text)
  "The :request-recorded fact for REQUEST answered with the JSON text VALUE-TEXT, as a launch
of *LAUNCH-ID* stamps it."
  (list* :request-recorded :launch *caller-launch*
         (rest (recorded-body request (json-value value-text)))))

(defun decision-reads (kind plist)
  "The reads of a request of KIND. For list-agents and inbox, PLIST holds the one list that
they read."
  (ecase kind
    (:list-agents (make-list-agents-reads (first plist)))
    (:inbox (inbox-reads-of (first plist) (second plist)))
    ((:send :reply :ack :status :self-identify) (apply #'mail-reads kind plist))))

(defun expect-mail-answer (answer request outcome label)
  "ANSWER is the result or error that OUTCOME, (:accepted VALUE-TEXT) or (:refused CODE MESSAGE),
says for REQUEST."
  (is (json-equal
       (json-value
        (ecase (first outcome)
          (:accepted (format nil "{\"type\":\"result\",\"id\":~A,\"value\":~A}"
                             (json-string (request-id request)) (second outcome)))
          (:refused (format nil "{\"type\":\"error\",\"id\":~A,\"code\":~A,\"message\":~A}"
                            (json-string (request-id request))
                            (json-string (string-downcase (second outcome)))
                            (json-string (third outcome))))))
       (read-object (message-line answer)))
      "~A: ~A" label (sb-ext:octets-to-string (message-line answer))))

(defun expect-mail-decision (stored request reads facts outcome label
                             &key (launch-id *launch-id*) notifies)
  "Check the decision with the socket closed and open: the FACTS, the memory kept, and the
answer effect followed by NOTIFIES, each a (:notify TITLE BODY DELIVERY)."
  (let ((notifies (or notifies '())))
    (dolist (socket-open-p '(nil t))
      (let ((attachments (attached '(:a))))
        (destructuring-bind (actual-facts memory effects)
            (multiple-value-list
             (decide (state-of stored :attachments attachments :socket-open-p socket-open-p
                                      :launch-id launch-id)
                     (make-mail-received :b request reads)))
          (is (bodies-match-p facts actual-facts) "~A: facts ~S" label actual-facts)
          (is (equal '(:a) (mapcar #'attachment-connection memory)) "~A: memory" label)
          (let ((answer-effect (first effects)))
            (is (and (= (1+ (length notifies)) (length effects))
                     (eq :answer (first answer-effect))
                     (eq :b (second answer-effect))
                     (equal notifies (rest effects)))
                "~A: effects ~S" label effects)
            (when (and answer-effect (eq :answer (first answer-effect))
                       (eq :b (second answer-effect)))
              (expect-mail-answer (third answer-effect) request outcome label))))))))

(defun mail-decisions ()
  "Rows (label kind request reads facts outcome) for a live launch of *LAUNCH-ID* whose
conversation is *CONVERSATION*: each type accepted, four refused, and four replayed or in conflict."
  (let ((human (mail-request :send "to" "\"human\""))
        (send (mail-request :send))
        (reply (mail-request :reply))
        (ack (ack-request 1))
        (self (mail-request :self-identify "conversation" "{\"current\":true}"
                            "role" "\"reviewer\""))
        (replays (loop for (kind request reordered different nil nil stale) in (replay-cases)
                       for type = (request-type-name request)
                       collect `(,(format nil "a ~A that a record has" type) ,kind ,request
                                 (:record ,(mail-record type (json-value reordered)) ,@stale)
                                 () (:accepted ,*stored-result-text*))
                       collect `(,(format nil "a ~A in conflict" type) ,kind ,request
                                 (:record ,(mail-record type (json-value different)) ,@stale)
                                 () (:refused :request-conflict ,*conflict-message*)))))
    (append
     `(("agents" :list-agents ,(mail-request :list-agents) (,(list (mail-agent))) ()
        (:accepted ,(agents-value-text 0)))
       ("inbox" :inbox ,(mail-request :inbox) (,(list (letter 1))) ()
        (:accepted ,(inbox-value-text (list (letter 1)) nil)))
       ("status" :status ,(mail-request :status)
        (:sender ,*caller-launch*
         :deliveries (,(make-status-delivery
                        :id (numbered-uuid 1) :recipient *peer-launch* :state :pending
                        :wake nil :recipient-project "postal" :recipient-retired-p nil)))
        ()
        (:accepted
         ,(format nil "{\"message\":\"~A\",\"deliveries\":[{\"recipient\":\"worker@1707900-1797296400\",
  \"to_project\":\"postal\",\"to_retired\":false,\"state\":\"pending\",\"wake\":\"quiet\"}]}"
                  *message-uuid*)))
       ("send" :send ,send (:recipient :live)
        ((:message-sent :launch "postal.2@1707857-1797296380" :message ,*new-message*
                        :kind "message" :text "Please review." :quiet nil :follows nil
                        :delivery ,*new-delivery* :recipient ,*peer-launch*
                        :reply-to nil :wake t)
         (:send-counted :launch "postal.2@1707857-1797296380" :sends 1)
         ,(recorded-fact send (sent-value)))
        (:accepted ,(sent-value)))
       ("reply" :reply ,reply (:original ,(mail-original))
        ((:message-sent :launch "postal.2@1707857-1797296380" :message ,*new-message*
                        :kind "message" :text "Thanks." :quiet nil :follows ,*message-uuid*
                        :delivery ,*new-delivery* :recipient ,*peer-launch*
                        :reply-to ,*delivery-uuid* :wake t)
         (:delivery-acknowledged :launch "postal.2@1707857-1797296380"
                                 :delivery ,*delivery-uuid*)
         ,(recorded-fact reply (reply-value)))
        (:accepted ,(reply-value)))
       ("ack" :ack ,ack (:deliveries (,(owned 1)))
        ((:delivery-acknowledged :launch "postal.2@1707857-1797296380"
                                 :delivery ,(numbered-uuid 1))
         ,(recorded-fact ack (acknowledged-value 1)))
        (:accepted ,(acknowledged-value 1)))
       ("a claim for the current conversation, which is the stored one" :self-identify ,self ()
        ((:claim-set :launch "postal.2@1707857-1797296380" :role "reviewer"
                     :conversation ,*conversation*)
         ,(recorded-fact self (claimed-value-text :role "\"reviewer\"")))
        (:accepted ,(claimed-value-text :role "\"reviewer\"")))
       ("an inbox that shows a delivery with an unseen open wake"
        :inbox ,(mail-request :inbox) (,(list (letter 1) (letter 2)) ,(list (open-wake 1)))
        ((:mail-seen :launch "postal.2@1707857-1797296380" :deliveries ,(numbered-uuids 1))
         (:wakes-changed :launch "postal.2@1707857-1797296380" :status :unneeded
                         :deliveries ,(numbered-uuids 1)))
        (:accepted ,(inbox-value-text (list (letter 1) (letter 2)) nil)))
       ("a send to the human" :send ,human (:recipient :live)
        ((:message-sent :launch "postal.2@1707857-1797296380" :message ,*new-message*
                        :kind "message" :text "Please review." :quiet nil :follows nil
                        :delivery ,*new-delivery* :recipient "human"
                        :reply-to nil :wake nil)
         (:send-counted :launch "postal.2@1707857-1797296380" :sends 1)
         ,(recorded-fact human (sent-value "quiet")))
        (:accepted ,(sent-value "quiet")))
       ("a reply to nothing" :reply ,reply (:original nil) ()
        (:refused :not-yours ,*not-yours-message*))
       ("an ack of nothing" :ack ,ack (:deliveries ()) ()
        (:refused :not-yours ,*not-yours-message*))
       ("a status of a message that is not the caller's"
        :status ,(mail-request :status) (:sender ,*peer-launch* :deliveries ()) ()
        (:refused :not-yours ,*not-yours-message*))
       ("a claim of the run before the stored one" :self-identify ,self
        (:run ,*earlier-run-uuid*) () (:refused :old-run ,*old-run-message*)))
     replays)))

(test a-live-launch-decides-a-mail-request-with-the-mail-rules
  (let ((stored (stored :conversation *conversation* :project "pro<j>")))
    (loop for (label kind request plist facts outcome) in (mail-decisions)
          for notifies = (when (equal label "a send to the human")
                           (list (list :notify "postal: postal.2 (pro&lt;j&gt;)"
                                       "d:aaaaaaaa Please review."
                                       *new-delivery*)))
          do (expect-mail-decision stored request (decision-reads kind plist)
                                   facts outcome label :notifies notifies))))

(test a-mail-request-is-decided-for-the-launch-of-the-state
  (let ((launch-id (parse-launch-id "postal.3@4242-1797296380" "/tmp/x"))
        (request (ack-request 1)))
    (expect-mail-decision
     (stored) request (make-ack-reads :record nil :open-wakes ()
                                      :deliveries (list (make-stored-delivery
                                                         (numbered-uuid 1)
                                                         "postal.3@4242-1797296380" :pending
                                                         nil)))
     `((:delivery-acknowledged :launch "postal.3@4242-1797296380" :delivery ,(numbered-uuid 1))
       (:request-recorded :launch "postal.3@4242-1797296380" :request ,*mail-id* :type "ack"
                          :content ,(recorded-request-content request)
                          :result ,(json-value (acknowledged-value 1))))
     `(:accepted ,(acknowledged-value 1)) "the caller is the launch of the state"
     :launch-id launch-id)
    (expect-mail-decision
     (stored) request (make-ack-reads :record nil :deliveries (list (owned 1)) :open-wakes ())
     ()
     `(:refused :not-yours ,*not-yours-message*) "a delivery of another launch"
     :launch-id launch-id)))

(test a-retired-launch-refuses-every-mail-request-with-retired
  (loop for (nil kind request plist) in (mail-decisions)
        do (expect-request (stored :retired-p t :conversation "another")
                           (make-mail-received :b request (decision-reads kind plist))
                           '() '(:a) `((:answer :b (:retired ,*mail-id*))
                                       (:close-connection :b)))))

(test a-mail-request-needs-a-stored-launch
  (loop for (nil kind request plist) in (mail-decisions)
        do (is (refuses-p #'decide
                          (list (state-of nil)
                                (make-mail-received :b request (decision-reads kind plist))))
               "~A" (type-of request))))

(test a-mail-decision-counts-a-send-and-applies-the-cap
  (let* ((request (mail-request :send))
         (reads (decision-reads :send '(:recipient :live)))
         (message-sent `(:message-sent :launch "postal.2@1707857-1797296380"
                                       :message ,*new-message* :kind "message"
                                       :text "Please review." :quiet nil :follows nil
                                       :delivery ,*new-delivery* :recipient ,*peer-launch*
                                       :reply-to nil :wake t))
         (recorded (recorded-fact request (sent-value))))
    (expect-mail-decision
     (stored :conversation *conversation* :turn *turn-uuid* :sends 2)
     request reads
     (list message-sent
           '(:send-counted :launch "postal.2@1707857-1797296380" :sends 3)
           recorded)
     `(:accepted ,(sent-value)) "a send counts to 3")
    (expect-mail-decision
     (stored :conversation *conversation* :turn *turn-uuid* :sends 3)
     request reads '()
     `(:refused :cap-reached ,*cap-3-message*) "a send at the cap is refused")
    (expect-mail-decision
     (stored :conversation *conversation* :turn *turn-uuid* :sends 9 :send-cap 10)
     request reads
     (list message-sent
           '(:send-counted :launch "postal.2@1707857-1797296380" :sends 10)
           recorded)
     `(:accepted ,(sent-value)) "a send counts to its cap of 10")))

;;; Notifications are effects of committed mail to the human.

(test a-committed-send-to-human-gives-one-notify-effect
  (let* ((request (mail-request :send "to" "\"human\""))
         (facts `((:message-sent :launch ,*caller-launch* :message ,*new-message*
                                 :kind "message" :text "Please review." :quiet nil
                                 :follows nil :delivery ,*new-delivery*
                                 :recipient "human" :reply-to nil :wake nil)
                  (:send-counted :launch ,*caller-launch* :sends 1)
                  ,(recorded-fact request (sent-value "quiet")))))
    (expect-mail-decision
     (stored :conversation *conversation* :project "pro<j>")
     request (send-reads :recipient :live) facts
     `(:accepted ,(sent-value "quiet")) "a send to human"
     :notifies (list (list :notify "postal: postal.2 (pro&lt;j&gt;)"
                           "d:aaaaaaaa Please review."
                           *new-delivery*)))))

(test a-replayed-send-to-human-gives-no-facts-and-no-notify
  (let* ((request (mail-request :send "to" "\"human\""))
         (record (mail-record "send" (json-copy (recorded-request-content request)))))
    (expect-mail-decision
     (stored :conversation *conversation* :project "pro<j>")
     request (send-reads :record record :recipient :live) '()
     (list :accepted *stored-result-text*) "a replay of a send to human"
     :notifies '())))

(test a-send-to-another-launch-or-from-the-human-gives-no-notify
  (let* ((request (mail-request :send))
         (facts `((:message-sent :launch ,*caller-launch* :message ,*new-message*
                                 :kind "message" :text "Please review." :quiet nil
                                 :follows nil :delivery ,*new-delivery*
                                 :recipient ,*peer-launch* :reply-to nil :wake t)
                  (:send-counted :launch ,*caller-launch* :sends 1)
                  ,(recorded-fact request (sent-value)))))
    (expect-mail-decision
     (stored :conversation *conversation* :project "pro<j>")
     request (send-reads :recipient :live) facts
     `(:accepted ,(sent-value)) "a send to another launch" :notifies '()))
  (let* ((request (human-mail-request :send))
         (reads (send-reads :recipient :live))
         (message-sent `(:message-sent :launch "human" :message ,*new-message*
                                      :kind "message" :text "Please review." :quiet nil
                                      :follows nil :delivery ,*new-delivery*
                                      :recipient ,*peer-launch* :reply-to nil :wake t)))
    (expect-human-decision
     request reads
     (list message-sent (human-recorded-fact request (sent-value)))
     `(:accepted ,(sent-value)) "the human's own send")))

(test a-reply-to-the-humans-letter-gives-one-notify
  (let* ((request (mail-request :reply))
         (reads (reply-reads :original (mail-original :recipient *caller-launch*
                                                      :sender "human" :state :pending)))
         (message-sent `(:message-sent :launch ,*caller-launch* :message ,*new-message*
                                      :kind "message" :text "Thanks." :quiet nil
                                      :follows ,*message-uuid* :delivery ,*new-delivery*
                                      :recipient "human" :reply-to ,*delivery-uuid*
                                      :wake nil))
         (facts (list message-sent
                      `(:delivery-acknowledged :launch ,*caller-launch*
                                               :delivery ,*delivery-uuid*)
                      (recorded-fact request (reply-value "quiet")))))
    (expect-mail-decision
     (stored :conversation *conversation* :project "pro<j>")
     request reads facts `(:accepted ,(reply-value "quiet"))
     "a reply to the human's letter"
     :notifies (list (list :notify "postal: postal.2 (pro&lt;j&gt;)"
                           "d:aaaaaaaa Thanks."
                           *new-delivery*)))))

;;; The cap request.

(defun cap-decision (stored request &key (launch-id *launch-id*))
  "Decide cap REQUEST on STORED, and return its facts, effects and answer object."
  (let* ((attachments (attached '(:a)))
         (results (multiple-value-list
                   (decide (state-of stored :attachments attachments :launch-id launch-id)
                           (make-cap-received :c request)))))
    (destructuring-bind (facts memory effects) results
      (is (eq attachments memory) "cap leaves the memory unchanged")
      (is (and (listp effects) (= 1 (length effects)))
          "one answer effect and no close: ~S" effects)
      (is (not (some (lambda (effect) (eq (first effect) :close-connection)) effects))
          "cap never closes the connection")
      (let ((answer (first effects)))
        (is (and answer (eq :answer (first answer)) (eq :c (second answer)))
            "the answer effect on :c: ~S" answer)
        (values facts effects
                (and answer (eq :answer (first answer))
                     (read-object (message-line (third answer)))))))))

(defun expect-cap-value (object launch cap source sends turn label)
  (let ((value (and (hash-table-p object) (gethash "value" object))))
    (is (and (hash-table-p object)
             (equal "result" (gethash "type" object))
             (hash-table-p value)
             (= 5 (hash-table-count value))
             (equal launch (gethash "launch" value))
             (eql cap (gethash "cap" value))
             (equal source (gethash "source" value))
             (eql sends (gethash "sends" value))
             (eq turn (gethash "turn" value)))
        "~A: ~S" label object)))

(defun expect-cap-refusal (object code message label)
  (is (and (hash-table-p object)
           (equal "error" (gethash "type" object))
           (equal code (gethash "code" object))
           (equal message (gethash "message" object)))
      "~A: ~S" label object))

(test decide-cap-is-a-function
  (is (fboundp 'decide-cap) "DECIDE-CAP is defined"))

(test decide-cap-decides-every-branch-without-changing-memory
  (let* ((ghost (parse-launch-id *ghost-launch* "/tmp/x"))
         (request (lambda (launch set) (make-cap *mail-id* launch set))))
    ;; No stored launch, retired, absent, set, set to the same override, and clear.
    (multiple-value-bind (facts effects object)
        (cap-decision nil (funcall request *ghost-launch* 10) :launch-id ghost)
      (declare (ignore effects))
      (is (null facts))
      (expect-cap-refusal object "no-such-launch"
                          (no-such-launch-message *ghost-launch*) "no stored launch"))
    (multiple-value-bind (facts effects object)
        (cap-decision (stored :retired-p t :turn *turn-uuid* :sends 1)
                      (funcall request *caller-launch* 10))
      (declare (ignore effects))
      (is (null facts))
      (expect-cap-refusal object "recipient-retired"
                          (recipient-retired-message *caller-launch*) "retired"))
    (multiple-value-bind (facts effects object)
        (cap-decision (stored :turn nil :sends 0)
                      (funcall request *caller-launch* :absent))
      (declare (ignore effects))
      (is (null facts))
      (expect-cap-value object *caller-launch* 3 "default" 0 nil "absent, default"))
    (multiple-value-bind (facts effects object)
        (cap-decision (stored :send-cap 5 :turn *turn-uuid* :sends 2)
                      (funcall request *caller-launch* :absent))
      (declare (ignore effects))
      (is (null facts))
      (expect-cap-value object *caller-launch* 5 "launch" 2 t "absent, launch"))
    (multiple-value-bind (facts effects object)
        (cap-decision (stored :send-cap 5 :cap-override 7 :turn *turn-uuid* :sends 4)
                      (funcall request *caller-launch* :absent))
      (declare (ignore effects))
      (is (null facts))
      (expect-cap-value object *caller-launch* 7 "override" 4 t "absent, override"))
    (multiple-value-bind (facts effects object)
        (cap-decision (stored :turn *turn-uuid* :sends 3)
                      (funcall request *caller-launch* 10))
      (declare (ignore effects))
      (is (equal (list (list :cap-set :launch *caller-launch* :cap 10)) facts))
      (expect-cap-value object *caller-launch* 10 "override" 3 t "set 10"))
    (multiple-value-bind (facts effects object)
        (cap-decision (stored :send-cap 5 :cap-override 7 :turn *turn-uuid* :sends 1)
                      (funcall request *caller-launch* 7))
      (declare (ignore effects))
      (is (equal (list (list :cap-set :launch *caller-launch* :cap 7)) facts))
      (expect-cap-value object *caller-launch* 7 "override" 1 t
                        "set to the current override"))
    (multiple-value-bind (facts effects object)
        (cap-decision (stored :send-cap 5 :cap-override 7 :turn *turn-uuid* :sends 2)
                      (funcall request *caller-launch* nil))
      (declare (ignore effects))
      (is (equal (list (list :cap-set :launch *caller-launch* :cap nil)) facts))
      (expect-cap-value object *caller-launch* 5 "launch" 2 t "clear to send_cap"))
    (multiple-value-bind (facts effects object)
        (cap-decision (stored :send-cap nil :cap-override 7 :turn nil :sends 2)
                      (funcall request *caller-launch* nil))
      (declare (ignore effects))
      (is (equal (list (list :cap-set :launch *caller-launch* :cap nil)) facts))
      (expect-cap-value object *caller-launch* 3 "default" 2 nil "clear to default")))
  (let* ((attachments (attached '(:a)))
         (state (state-of (stored :send-cap 5 :turn *turn-uuid* :sends 2)
                          :attachments attachments)))
    (multiple-value-bind (facts effects)
        (decide-cap
         state (make-cap-received
                :c (make-cap *mail-id* *caller-launch* :absent)))
      (is (null facts))
      (is (= 1 (length effects)))
      (is (eq :answer (first (first effects)))))))

(test cap-changes-apply-to-the-turn-in-progress
  (let ((request (mail-request :send))
        (reads (send-reads :recipient :live)))
    ;; cap 3, sends 3 refused; set 10 makes the next counted send accepted.
    (expect-refused
     (make-launch-caller *caller-launch*
                         (stored :conversation *conversation* :turn *turn-uuid* :sends 3))
     request reads :cap-reached *cap-3-message* "cap 3, sends 3")
    (expect-accepted
     (make-launch-caller *caller-launch*
                         (stored :conversation *conversation* :turn *turn-uuid* :sends 3
                                 :cap-override 10))
     request reads (list (sent-body) '(:send-counted :sends 4)) (sent-value)
     "after set 10")
    ;; cap 10, sends 5 accepted; set 4 refuses the next counted send.
    (expect-accepted
     (make-launch-caller *caller-launch*
                         (stored :conversation *conversation* :turn *turn-uuid* :sends 5
                                 :send-cap 10))
     request reads (list (sent-body) '(:send-counted :sends 6)) (sent-value)
     "cap 10, sends 5")
    (expect-refused
     (make-launch-caller *caller-launch*
                         (stored :conversation *conversation* :turn *turn-uuid* :sends 5
                                 :send-cap 10 :cap-override 4))
     request reads :cap-reached (cap-message "this turn has sent its 4 messages.")
     "after set 4")
    ;; override 10, sends 2 accepted; cleared with send_cap NIL accepted at 2, refused at 3.
    (expect-accepted
     (make-launch-caller *caller-launch*
                         (stored :conversation *conversation* :turn *turn-uuid* :sends 2
                                 :send-cap nil :cap-override 10))
     request reads (list (sent-body) '(:send-counted :sends 3)) (sent-value)
     "override 10, sends 2")
    (expect-accepted
     (make-launch-caller *caller-launch*
                         (stored :conversation *conversation* :turn *turn-uuid* :sends 2
                                 :send-cap nil :cap-override nil))
     request reads (list (sent-body) '(:send-counted :sends 3)) (sent-value)
     "cleared, sends 2")
    (expect-refused
     (make-launch-caller *caller-launch*
                         (stored :conversation *conversation* :turn *turn-uuid* :sends 3
                                 :send-cap nil :cap-override nil))
     request reads :cap-reached *cap-3-message* "cleared, sends 3")))

;;; The human as a caller.

(defun human-mail-decision (request reads)
  "The facts, answer and answer object of decide-human for REQUEST and READS."
  (let ((results (multiple-value-list
                  (decide-human (make-human-mail-received :b request reads)))))
    (is (= 2 (length results)) "decide-human returns two values: ~S" results)
    (destructuring-bind (facts effects) results
      (is (and (listp effects) (= 1 (length effects))
               (eq :answer (first (first effects)))
               (eq :b (second (first effects))))
          "one answer effect on :b: ~S" effects)
      (let ((answer (and (= 1 (length effects)) (third (first effects)))))
        (if answer
            (values facts answer (read-object (message-line answer)))
            (values facts nil nil))))))

(defun expect-human-decision (request reads facts outcome label)
  (multiple-value-bind (actual-facts answer object)
      (human-mail-decision request reads)
    (declare (ignore object))
    (is (bodies-match-p facts actual-facts) "~A: facts ~S" label actual-facts)
    (expect-mail-answer answer request outcome label)))

(defun human-refusal (request reads)
  "The refusal code and message of decide-human, asserting that it made no facts."
  (multiple-value-bind (facts answer object)
      (human-mail-decision request reads)
    (declare (ignore answer))
    (is (null facts) "a refusal makes no facts")
    (is (and (hash-table-p object) (equal "error" (gethash "type" object)))
        "an error answer: ~S" object)
    (values (and (hash-table-p object) (gethash "code" object))
            (and (hash-table-p object) (gethash "message" object)))))

(defun human-recorded-fact (request value-text)
  "The :request-recorded fact for REQUEST answered with VALUE-TEXT, as the human stamps it."
  (list* :request-recorded :launch "human"
         (rest (recorded-body request (json-value value-text)))))

(defun ids-with-prefix (prefix count)
  "COUNT full UUIDs that begin with PREFIX."
  (loop for number from 1 to count
        collect (format nil "~A-0000-4000-8000-~12,'0D" prefix number)))

(defun string-ends-with-p (suffix string)
  (and (>= (length string) (length suffix))
       (string= suffix string :start1 0 :start2 (- (length string) (length suffix)))))

(test decide-human-sends-to-a-name-and-records-the-name
  (let* ((request (human-mail-request :send "to" (json-string "postal.14")))
         (reads (send-reads :holders (list *name-holder*) :recipient :live))
         (message-sent
           `(:message-sent :launch "human" :message ,*new-message* :kind "message"
                           :text "Please review." :quiet nil :follows nil
                           :delivery ,*new-delivery* :recipient ,*name-holder*
                           :reply-to nil :wake t)))
    (is (equal "postal.14" (gethash "to" (recorded-request-content request))))
    (expect-human-decision request reads
                           (list message-sent (human-recorded-fact request (sent-value)))
                           `(:accepted ,(sent-value)) "a human send by name")))

(test decide-human-replays-before-resolving-names-and-prefixes
  (let* ((send (human-mail-request :send "to" (json-string "postal.14")))
         (send-record (mail-record "send" (json-copy (recorded-request-content send))))
         (prefix (subseq *delivery-uuid* 0 8))
         (reply (human-mail-request :reply "delivery" (json-string prefix)))
         (reply-record (mail-record "reply" (json-copy (recorded-request-content reply))))
         (candidates (list (candidate :id *delivery-uuid*)
                           (candidate :id (first (ids-with-prefix prefix 2)))))
         (other (json-value "{\"other\":1}")))
    (dolist (holders (list nil (list *name-holder* *other-launch*)))
      (expect-human-decision send
                             (send-reads :record send-record :holders holders
                                         :recipient :live)
                             '() (list :accepted *stored-result-text*)
                             "a send replayed with another holder count"))
    (expect-human-decision send
                           (send-reads :record (mail-record "send" other)
                                       :holders (list *name-holder*) :recipient :live)
                           '() (list :refused :request-conflict *conflict-message*)
                           "a send with other content")
    (expect-human-decision reply
                           (reply-reads :record reply-record :original nil
                                        :candidates candidates)
                           '() (list :accepted *stored-result-text*)
                           "a reply replayed though its prefix is ambiguous")
    (expect-human-decision reply
                           (reply-reads :record (mail-record "reply" other) :original nil
                                        :candidates candidates)
                           '() (list :refused :request-conflict *conflict-message*)
                           "a reply with other content")))

(test decide-human-refuses-a-name-with-no-live-holder-as-no-such-name
  (multiple-value-bind (code message)
      (human-refusal (human-mail-request :send "to" (json-string "postal.14"))
                     (send-reads :holders nil :recipient nil :name-holder nil))
    (declare (ignore message))
    (is (equal "no-such-name" code))))

(test decide-human-refuses-a-name-with-two-holders-as-ambiguous-name
  (multiple-value-bind (code message)
      (human-refusal (human-mail-request :send "to" (json-string "postal.14"))
                     (send-reads :holders (list *name-holder* *other-launch*)
                                 :recipient nil))
    (is (equal "ambiguous-name" code))
    (is (search *name-holder* message))
    (is (search *other-launch* message))))

(test decide-human-refuses-an-ambiguous-reply-prefix-with-full-ids
  (let* ((prefix (subseq *delivery-uuid* 0 8))
         (ids (ids-with-prefix prefix 2))
         (request (human-mail-request :reply "delivery" (json-string prefix)))
         (reads (reply-reads :candidates (mapcar (lambda (id) (candidate :id id)) ids))))
    (multiple-value-bind (code message) (human-refusal request reads)
      (is (equal "ambiguous-id" code))
      (is (every (lambda (id) (search id message)) ids)))))

(test decide-human-lists-five-of-six-candidates-and-more
  (let* ((prefix (subseq *delivery-uuid* 0 8))
         (ids (ids-with-prefix prefix 6))
         (request (human-mail-request :reply "delivery" (json-string prefix)))
         (reads (reply-reads :candidates (mapcar (lambda (id) (candidate :id id)) ids))))
    (multiple-value-bind (code message) (human-refusal request reads)
      (is (equal "ambiguous-id" code))
      (loop for id in (subseq ids 0 5) do (is (search id message)))
      (is (not (search (sixth ids) message)))
      (is (string-ends-with-p "and more" message)))))

(test decide-human-refuses-a-reply-prefix-with-no-candidate-as-not-yours
  (multiple-value-bind (code message)
      (human-refusal (human-mail-request :reply "delivery" (json-string "abcdef"))
                     (reply-reads :candidates nil))
    (is (equal "not-yours" code))
    (is (equal *not-yours-message* message))))

(test decide-human-accepts-a-unique-reply-prefix-to-that-delivery
  (let* ((prefix (subseq *delivery-uuid* 0 8))
         (request (human-mail-request :reply "delivery" (json-string prefix)))
         (reads (reply-reads :original (mail-original :recipient "human"
                                                      :sender *peer-launch*
                                                      :state :acknowledged)
                             :candidates (list (candidate :id *delivery-uuid*)))))
    (expect-accepted +human-caller+ request reads
                     (list (replied-body :wake t)) (reply-value "waiting")
                     "a reply prefix with one candidate")))

(test decide-human-refuses-an-ambiguous-ack-prefix-and-acknowledges-unique-ones
  (let* ((prefix-1 (subseq *delivery-uuid* 0 8))
         (other-id (first (ids-with-prefix "11111111" 1)))
         (prefix-2 (subseq other-id 0 8))
         (ids (ids-with-prefix prefix-2 2))
         (request (human-mail-request :ack "deliveries"
                                      (json-strings (list prefix-1 prefix-2))))
         (ambiguous-reads
           (mail-reads :ack
                       :candidates (list (list (candidate :id *delivery-uuid*))
                                         (mapcar (lambda (id) (candidate :id id)) ids))
                       :deliveries () :open-wakes '())))
    (multiple-value-bind (code message) (human-refusal request ambiguous-reads)
      (is (equal "ambiguous-id" code))
      (is (every (lambda (id) (search id message)) ids)))
    (let* ((unique-ids (list *delivery-uuid* other-id))
           (deliveries (mapcar (lambda (id)
                                 (make-stored-delivery id "human" :pending nil))
                               unique-ids))
           (reads (mail-reads :ack
                              :candidates (list (list (candidate :id *delivery-uuid*))
                                                (list (candidate :id other-id)))
                              :deliveries deliveries :open-wakes '())))
      (expect-accepted +human-caller+ request reads
                       (mapcar (lambda (id) `(:delivery-acknowledged :delivery ,id))
                               unique-ids)
                       (format nil "{\"acknowledged\":~A}" (json-strings unique-ids))
                       "an ack whose prefixes both resolve"))))

(test decide-human-resolves-a-status-prefix-and-every-status-has-message
  (let* ((prefix (subseq *message-uuid* 0 8))
         (request (human-mail-request :status "message" (json-string prefix)))
         (reads (make-status-reads
                 :sender "human"
                 :deliveries (list (make-status-delivery
                                    :id *delivery-uuid* :recipient *peer-launch*
                                    :state :pending :wake nil
                                    :recipient-project "postal"
                                    :recipient-retired-p nil))
                 :candidates (list (candidate :id *message-uuid* :direction :to
                                              :party *peer-launch*)))))
    (expect-accepted +human-caller+ request reads ()
                     (format nil "{\"message\":\"~A\",\"deliveries\":[{\"recipient\":\"~A\",~%  \"to_project\":\"postal\",\"to_retired\":false,\"state\":\"pending\",\"wake\":\"quiet\"}]}"
                             *message-uuid* *peer-launch*)
                     "a status by prefix names its full message")
    (multiple-value-bind (code message)
        (human-refusal (human-mail-request :status "message" (json-string "abcdef"))
                       (make-status-reads :sender nil :deliveries () :candidates nil))
      (is (equal "not-yours" code))
      (is (equal *not-yours-message* message)))
    (expect-accepted (mail-caller) (mail-request :status)
                     (make-status-reads :sender *caller-launch* :deliveries ())
                     ()
                     (format nil "{\"message\":\"~A\",\"deliveries\":[]}" *message-uuid*)
                     "an agent's status value also has message")))

(test decide-human-resolves-a-follows-prefix
  (let* ((prefix (subseq *followed-message* 0 8))
         (request (human-mail-request :send "to" (json-string *peer-launch*)
                                      "follows" (json-string prefix))))
    (multiple-value-bind (code message)
        (human-refusal request (send-reads :recipient :live :follows-known-p nil
                                           :follows-candidates nil))
      (is (equal "follows-unknown" code))
      (is (equal *follows-message* message)))
    (let ((ids (ids-with-prefix prefix 2)))
      (multiple-value-bind (code message)
          (human-refusal request (send-reads :recipient :live :follows-known-p nil
                                             :follows-candidates
                                             (mapcar (lambda (id) (candidate :id id)) ids)))
        (is (equal "ambiguous-id" code))
        (is (every (lambda (id) (search id message)) ids))))
    (expect-accepted +human-caller+ request
                     (send-reads :recipient :live :follows-known-p t
                                 :follows-candidates
                                 (list (candidate :id *followed-message*)))
                     (list (sent-body :follows *followed-message*))
                     (sent-value) "a follows prefix with one candidate")))

;;; Retirement strands the mail that was not delivered.

(defun stranding-undelivered ()
  "The undelivered mail of a launch that retires: a message of a live sender, a notice, a message
of a retired sender, one of the launch itself, a message of another live sender, and a reply
of a live sender."
  (list (undelivered-example 1)
        (undelivered-example 2 :kind "stranded-notice" :sender nil :standing nil)
        (undelivered-example 3 :sender *other-launch* :standing :retired)
        (undelivered-example 4 :sender *caller-launch*)
        (undelivered-example 5 :sender *other-launch*)
        (undelivered-example 6 :reply-p t)))

(defparameter *stranding-facts*
  `((:delivery-stranded :launch "postal.2@1707857-1797296380" :delivery ,(numbered-uuid 1))
    (:notice-sent :launch "postal.2@1707857-1797296380" :message ,(numbered-uuid 201)
                  :notice-of ,(numbered-uuid 101) :delivery ,(numbered-uuid 301)
                  :recipient "worker@1707900-1797296400" :wake t)
    (:delivery-stranded :launch "postal.2@1707857-1797296380" :delivery ,(numbered-uuid 2))
    (:delivery-stranded :launch "postal.2@1707857-1797296380" :delivery ,(numbered-uuid 3))
    (:delivery-stranded :launch "postal.2@1707857-1797296380" :delivery ,(numbered-uuid 4))
    (:delivery-stranded :launch "postal.2@1707857-1797296380" :delivery ,(numbered-uuid 5))
    (:notice-sent :launch "postal.2@1707857-1797296380" :message ,(numbered-uuid 205)
                  :notice-of ,(numbered-uuid 105) :delivery ,(numbered-uuid 305)
                  :recipient "scout@1707950-1797296450" :wake t)
    (:delivery-stranded :launch "postal.2@1707857-1797296380" :delivery ,(numbered-uuid 6))
    (:notice-sent :launch "postal.2@1707857-1797296380" :message ,(numbered-uuid 206)
                  :notice-of ,(numbered-uuid 106) :delivery ,(numbered-uuid 306)
                  :recipient "worker@1707900-1797296400" :wake nil))
  "The :delivery-stranded and :notice-sent facts for STRANDING-UNDELIVERED.")

(defun checked-with-mail (file conclusion undelivered)
  "The check of FILE and CONCLUSION, which is a list as in *EVERY-CONCLUSION*, that also read
UNDELIVERED."
  (make-check file (first conclusion) (second conclusion) undelivered))

(test a-gone-launch-strands-its-undelivered-mail-as-it-retires
  (loop for evidence in '(:process-ended :rebooted)
        do (dolist (file (every-file))
             (dolist (socket-open-p '(nil t))
               (let ((attachments (attached '(:a))))
                 (is (equal `((,(list :launch-retired :launch "postal.2@1707857-1797296380"
                                      :evidence evidence)
                               ,@*stranding-facts*)
                              ,attachments ((:close-socket) (:delete-files)))
                            (multiple-value-list
                             (decide (state-of (stored) :attachments attachments
                                                        :socket-open-p socket-open-p)
                                     (checked-with-mail file (list :gone evidence)
                                                        (stranding-undelivered)))))
                     "~S, ~S" evidence file))))))

(test a-launch-that-retires-with-nothing-undelivered-strands-nothing
  (is (equal '((:launch-retired :launch "postal.2@1707857-1797296380" :evidence :rebooted))
             (decide (state-of (stored))
                     (checked-with-mail nil '(:gone :rebooted) '())))))

(test only-the-retirement-of-a-live-launch-strands-mail
  (loop for (label stored) in `(("live" ,(stored)) ("retired" ,(stored :retired-p t))
                                ("not stored" nil))
        do (dolist (file (every-file))
             (dolist (conclusion *every-conclusion*)
               (unless (and (string= label "live") (eq :gone (first conclusion)))
                 (let ((state (state-of stored :attachments (attached '(:a)))))
                   (is (equal (multiple-value-list
                               (decide state (apply #'make-check file conclusion)))
                              (multiple-value-list
                               (decide state (checked-with-mail file conclusion
                                                                (stranding-undelivered)))))
                       "~A, ~S, ~S" label file conclusion)))))))

;;; Retirement settles the wakes of the launch that retires.

(defparameter *retiring-launch* "postal.2@1707857-1797296380")

(test a-retiring-launch-notifies-the-human-of-its-stranded-letter
  (let* ((attachments (attached '(:a)))
         (state (state-of (stored :project "pro<j>") :attachments attachments))
         (results (multiple-value-list
                   (decide state
                           (checked-with-mail
                            (parse-example) '(:gone :process-ended)
                            (list (undelivered-example 1 :sender "human" :standing :live))))))
         (facts (first results))
         (memory (second results))
         (effects (third results))
         (notice-title "postal: postal.2 retired (pro&lt;j&gt;)")
         (notice-body (format nil "d:~A your message m:~A was not acknowledged"
                              (subseq (numbered-uuid 301) 0 8)
                              (subseq (numbered-uuid 101) 0 8))))
    (is (equal `((:launch-retired :launch ,*retiring-launch* :evidence :process-ended)
                 (:delivery-stranded :launch ,*retiring-launch*
                                     :delivery ,(numbered-uuid 1))
                 (:notice-sent :launch ,*retiring-launch*
                               :message ,(numbered-uuid 201)
                               :notice-of ,(numbered-uuid 101)
                               :delivery ,(numbered-uuid 301)
                               :recipient "human" :wake nil))
               facts))
    (is (eq attachments memory))
    (is (equal `((:close-socket) (:delete-files)
                 (:notify ,notice-title ,notice-body ,(numbered-uuid 301)))
               effects))))

(defun checked-with-wakes (file conclusion wake-reads &optional undelivered)
  "The check of FILE and CONCLUSION, as in *EVERY-CONCLUSION*, that also read WAKE-READS."
  (make-check file (first conclusion) (second conclusion) undelivered wake-reads))

(defun retired-facts (evidence &rest more)
  "The facts of a retirement with the evidence, then those of the stranding, then MORE."
  (append (list (list :launch-retired :launch *retiring-launch* :evidence evidence))
          *stranding-facts*
          more))

(defun expect-retirement (evidence wake-reads facts label)
  "Check that the launch, with the file of each kind, retires with FACTS and the same effects."
  (dolist (file (every-file))
    (dolist (socket-open-p '(nil t))
      (let ((attachments (attached '(:a))))
        (is (equal (list facts attachments '((:close-socket) (:delete-files)))
                   (multiple-value-list
                    (decide (state-of (stored) :attachments attachments
                                               :socket-open-p socket-open-p)
                            (checked-with-wakes file (list :gone evidence) wake-reads
                                                (stranding-undelivered)))))
            "~A, ~S, ~S, ~S" label evidence file socket-open-p)))))

(test a-launch-that-retires-settles-its-waiting-wakes-after-stranding
  (dolist (evidence '(:process-ended :rebooted))
    (expect-retirement
     evidence
     (wake-reads-fixture (list (open-wake 11) (open-wake 12)) :hint nil :new-hint *new-hint*)
     (retired-facts evidence
                    `(:wakes-changed :launch ,*retiring-launch* :status :unneeded
                                     :deliveries ,(numbered-uuids 11 12)))
     "waiting wakes, no hint")
    (expect-retirement
     evidence
     (wake-reads-fixture (list (open-wake 11 :status :requested :attempts 1)
                               (open-wake 12 :status :failed :attempts 3)
                               (open-wake 13 :status :uncertain :attempts 1))
                         :hint (hint-fixture "h1" :outcome :requested :age 0)
                         :new-hint *new-hint*)
     (retired-facts evidence)
     "wakes that no longer wait")
    (expect-retirement
     evidence (wake-reads-fixture '() :hint nil :new-hint nil) (retired-facts evidence)
     "no open wake")
    (expect-retirement evidence nil (retired-facts evidence) "no reads of wakes")))

(test a-launch-that-retires-ends-the-hint-that-has-no-result
  (dolist (evidence '(:process-ended :rebooted))
    (let* ((open (list (open-wake 11 :status :attempting :attempts 1) (open-wake 12)
                       (open-wake 13 :status :attempting :attempts 1 :seen-p t) (open-wake 14)))
           (reads (wake-reads-fixture open :hint (hint-fixture "h1" :outcome nil :age 5)
                                           :new-hint *new-hint*))
           (base (attached '(:a :wake :any) '(:b :wake :any)))
           (attachments (carry-hint (carry-hint base :a "h1") :b "other"))
           (b-before (find :b attachments :key #'attachment-connection))
           (result (multiple-value-list
                    (decide (state-of (stored) :attachments attachments)
                            (checked-with-wakes nil (list :gone evidence) reads
                                                (stranding-undelivered)))))
           (facts (first result))
           (memory (second result))
           (effects (third result))
           (reason (hint-ended-reason facts)))
      (is (broker-reason-p reason "retired") "~S" reason)
      (is (equal (bodies-with-hint-reason
                  (retired-facts evidence
                                 `(:hint-ended :launch ,*retiring-launch* :hint "h1"
                                               :outcome :uncertain :reason "x")
                                 `(:wakes-changed :launch ,*retiring-launch* :status :uncertain
                                                  :deliveries ,(numbered-uuids 11 13))
                                 `(:wakes-changed :launch ,*retiring-launch* :status :unneeded
                                                  :deliveries ,(numbered-uuids 12 14)))
                  reason)
                 facts)
          "~S" evidence)
      (is (equal '(:b :a) (mapcar #'attachment-connection memory)))
      (is (null (hint-carrier memory "h1")))
      (is (eq :b (hint-carrier memory "other")))
      (is (eq b-before (find :b memory :key #'attachment-connection)))
      (is (eq :a (hint-carrier attachments "h1")))
      (is (equal '((:close-socket) (:delete-files)) effects)))))

(test retired-and-new-run-checks-ignore-wakes
  (let ((reads (wake-reads-fixture (list (open-wake 11) (open-wake 12 :status :requested
                                                                      :attempts 1))
                                   :hint nil :new-hint *new-hint*)))
    (loop for (label stored) in `(("retired" ,(stored :retired-p t))
                                  ("not stored" nil))
          do (dolist (file (every-file))
               (dolist (conclusion *every-conclusion*)
                 (let ((state (state-of stored :attachments (attached '(:a :wake :any)))))
                   (is (equal (multiple-value-list
                               (decide state (apply #'make-check file conclusion)))
                              (multiple-value-list
                               (decide state (checked-with-wakes file conclusion reads))))
                       "~A, ~S, ~S" label file conclusion)))))
    (dolist (conclusion (remove-if (lambda (c) (eq :gone (first c))) *every-conclusion*))
      (let ((state (state-of (stored) :attachments (attached '(:a :wake :any)))))
        (is (equal (multiple-value-list
                    (decide state (make-check (new-run-file) (first conclusion)
                                              (second conclusion))))
                   (multiple-value-list
                    (decide state (checked-with-wakes (new-run-file) conclusion reads))))
            "new run, ~S" conclusion)))
    (let ((state (state-of (stored) :attachments (attached '(:a :wake :any)))))
      (is (not (equal (multiple-value-list (decide state (make-check nil :present)))
                      (multiple-value-list
                       (decide state (checked-with-wakes nil '(:present) reads)))))
          "a live check does not ignore its wakes"))))

;;; The check's step, a result, and what a new run or a retirement does

(test a-check-starts-a-hint-and-posts-a-wake
  (let* ((open (list (open-wake 11) (open-wake 12 :status :requested :attempts 1)))
         (reads (wake-reads-fixture open :hint nil :new-hint *new-hint*))
         (expected-facts
           `((:hint-started :launch "postal.2@1707857-1797296380" :hint ,*new-hint*
                            :deliveries ,(numbered-uuids 11)))))
    (dolist (conclusion '(:present :unknown))
      (dolist (file (list nil (parse-example)))
        (dolist (conversation (list *conversation* nil))
          (dolist (socket-open-p '(nil t))
            (let* ((attachments (attached '(:a :started 100 :wake :any)
                                          '(:b :started 50 :wake :any)))
                   (b-before (find :b attachments :key #'attachment-connection))
                   (state (state-of (stored :conversation conversation)
                                    :attachments attachments
                                    :socket-open-p socket-open-p))
                   (result (multiple-value-list
                            (decide state (make-check file conclusion nil nil reads))))
                   (facts (first result))
                   (memory (second result))
                   (effects (mapcar #'effect-parts (third result)))
                   (expected-effects
                     `(,@(unless socket-open-p '((:open-socket)))
                       (:wake :a ,*new-hint* ,conversation))))
              (is (equal expected-facts facts) "~S ~S ~S ~S"
                  conclusion file conversation socket-open-p)
              (is (equal expected-effects effects) "~S ~S ~S ~S"
                  conclusion file conversation socket-open-p)
              (is (equal '(:b :a) (mapcar #'attachment-connection memory)))
              (is (eq :a (hint-carrier memory *new-hint*)))
              (is (eq b-before (find :b memory :key #'attachment-connection)))
              (is (null (hint-carrier attachments *new-hint*))))))))))

(test a-check-ends-a-hint-without-a-result
  (let* ((open (list (open-wake 11 :status :attempting :attempts 1) (open-wake 12)))
         (expected `((:hint-ended :launch "postal.2@1707857-1797296380" :hint "h1"
                                   :outcome :uncertain :reason "x")
                      (:wakes-changed :launch "postal.2@1707857-1797296380"
                                      :status :uncertain
                                      :deliveries ,(numbered-uuids 11)))))
    (let ((attachments (attached '(:a :wake :any) '(:b :wake :any)))
          (reads (wake-reads-fixture
                  open :hint (hint-fixture "h1" :outcome nil :age 0)
                  :new-hint *new-hint*)))
      (dolist (socket-open-p '(nil t))
        (let* ((state (state-of (stored) :attachments attachments
                                        :socket-open-p socket-open-p))
               (result (multiple-value-list
                        (decide state (make-check nil :present nil nil reads)))))
          (expect-broker-end-bodies (first result) expected "connection")
          (is (equal (if socket-open-p '() '((:open-socket))) (third result)))
          (is (eq attachments (second result))))))
    (let* ((base (attached '(:a :wake :any) '(:b :wake :any)))
           (attachments (carry-hint (carry-hint base :a "h1") :b "other"))
           (b-before (find :b attachments :key #'attachment-connection))
           (reads (wake-reads-fixture
                   open :hint (hint-fixture "h1" :outcome nil :age 30)
                   :new-hint *new-hint*)))
      (dolist (socket-open-p '(nil t))
        (let* ((state (state-of (stored) :attachments attachments
                                        :socket-open-p socket-open-p))
               (result (multiple-value-list
                        (decide state (make-check nil :present nil nil reads))))
               (memory (second result)))
          (expect-broker-end-bodies (first result) expected "30 s")
          (is (equal (if socket-open-p '() '((:open-socket))) (third result)))
          (is (equal '(:b :a) (mapcar #'attachment-connection memory)))
          (is (null (hint-carrier memory "h1")))
          (is (eq :b (hint-carrier memory "other")))
          (is (eq b-before (find :b memory :key #'attachment-connection)))
          (is (eq :a (hint-carrier attachments "h1"))))))))

(test a-new-run-ignores-wakes
  (let* ((waiting-reads (wake-reads-fixture
                         (list (open-wake 11)) :hint nil :new-hint *new-hint*))
         (hint-reads (wake-reads-fixture
                      (list (open-wake 11 :status :attempting :attempts 1)
                            (open-wake 12))
                      :hint (hint-fixture "h1" :outcome nil :age 0)
                      :new-hint *new-hint*)))
    (dolist (reads (list waiting-reads hint-reads))
      (dolist (conclusion '(:present :unknown))
        (dolist (socket-open-p '(nil t))
          (let* ((attachments (attached '(:a :wake :any)))
                 (state (state-of (stored :conversation *conversation*)
                                  :attachments attachments
                                  :socket-open-p socket-open-p))
                 (result (multiple-value-list
                          (decide state (make-check (new-run-file) conclusion
                                                    nil nil reads)))))
            (is (equal (list *new-run-started*) (first result)))
            (is (eq attachments (second result)))
            (is (equal (if socket-open-p '() '((:open-socket))) (third result)))))))))

(test a-check-without-wake-reads-or-open-wakes-changes-nothing
  (dolist (reads (list nil (wake-reads-fixture '() :hint nil :new-hint nil)))
    (dolist (conclusion '(:present :unknown))
      (dolist (socket-open-p '(nil t))
        (let* ((attachments (attached '(:a :wake :any)))
               (state (state-of (stored :conversation *conversation*)
                                :attachments attachments
                                :socket-open-p socket-open-p))
               (result (multiple-value-list
                        (decide state (make-check nil conclusion nil nil reads)))))
          (is (equal '() (first result)))
          (is (eq attachments (second result)))
          (is (equal (if socket-open-p '() '((:open-socket))) (third result))))))))

(test a-wake-result-counts-only-from-its-carrier
  (let* ((hint-id (hint-uuid 7))
         (open (list (open-wake 11 :status :attempting :attempts 1)
                     (open-wake 12 :status :attempting :attempts 3)
                     (open-wake 13 :status :attempting :attempts 1 :seen-p t)
                     (open-wake 14)))
         (reads (wake-reads-fixture
                 open :hint (hint-fixture hint-id :age 0) :new-hint *new-hint*))
         (base (attached '(:a :wake :any) '(:b :wake :any)))
         (carrier (carry-hint (carry-hint base :a hint-id) :b "other"))
         (b-before (find :b carrier :key #'attachment-connection))
         (expected-facts
           `((:hint-ended :launch "postal.2@1707857-1797296380"
                          :hint ,hint-id :outcome :requested :reason nil)
             (:wakes-changed :launch "postal.2@1707857-1797296380"
                             :status :requested
                             :deliveries ,(numbered-uuids 11 12 13)))))
    (dolist (socket-open-p '(nil t))
      (let* ((state (state-of (stored) :attachments carrier
                                       :socket-open-p socket-open-p))
             (result (multiple-value-list
                      (decide state
                              (make-wake-result-received
                               :a (make-wake-result hint-id :requested nil) reads))))
             (memory (second result)))
        (is (equal expected-facts (first result)))
        (is (equal '() (third result)))
        (is (equal '(:b :a) (mapcar #'attachment-connection memory)))
        (is (null (hint-carrier memory hint-id)))
        (is (eq :b (hint-carrier memory "other")))
        (is (eq b-before (find :b memory :key #'attachment-connection)))
        (is (eq :a (hint-carrier carrier hint-id)))))
    (let ((attachments (carry-hint base :a hint-id)))
      (dolist (socket-open-p '(nil t))
        (let* ((state (state-of (stored) :attachments attachments
                                        :socket-open-p socket-open-p))
               (result (multiple-value-list
                        (decide state
                                (make-wake-result-received
                                 :b (make-wake-result hint-id :no-effect "no effect")
                                 reads)))))
          (is (equal '() (first result)))
          (is (equal attachments (second result)))
          (is (equal '() (third result))))))
    (let* ((attachments (carry-hint
                         (attached (list :a :run *earlier-run-uuid* :wake :any))
                         :a hint-id))
           (state (state-of (stored) :attachments attachments))
           (result (multiple-value-list
                    (decide state
                            (make-wake-result-received
                             :a (make-wake-result hint-id :requested nil) reads)))))
      (is (equal expected-facts (first result)))
      (is (null (hint-carrier (second result) hint-id)))
      (is (equal '() (third result))))
    (let* ((request-id (hint-uuid 8))
           (request (make-wake-result request-id :uncertain "late"))
           (state (state-of (stored :retired-p t) :attachments carrier))
           (result (multiple-value-list
                    (decide state (make-wake-result-received :b request reads)))))
      (is (equal '() (first result)))
      (is (equal carrier (second result)))
      (is (equal (list (list :answer :b (list :retired request-id))
                       (list :close-connection :b))
                 (mapcar #'readable-effect (third result)))))))

;;; A caller's mistake signals an error, and never looks like a process that has gone.

(test evidence-belongs-to-gone
  (is (refuses-p #'make-check '(nil :gone)))
  (is (refuses-p #'make-check '(nil nil)))
  (is (refuses-p #'make-check '(nil :gone :no-process)))
  (is (refuses-p #'make-check '(nil :present :rebooted)))
  (is (refuses-p #'make-check '(nil :unknown :process-ended))))

(test a-state-needs-its-parts
  (is (needs-every-argument-p #'make-stored-launch
                              (list :boot *boot-uuid* :pid-namespace 1
                                    :start-ticks 1 :run *run-uuid*)))
  (is (needs-every-argument-p #'make-state
                              (list :launch-id *launch-id* :stored nil
                                    :attachments '() :socket-open-p nil))))

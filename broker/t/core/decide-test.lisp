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
    :confinement "jailed")
  "The fact that follows from the registration of PARSE-EXAMPLE.")

(defparameter *new-run-started*
  '(:run-started
    :launch "postal.2@1707857-1797296380"
    :run "22222222-2222-4222-8222-222222222222"
    :project "other"
    :worktree "/tmp/other"
    :harness "codex"
    :confinement "unjailed"
    :conversation nil)
  "The fact that follows from the registration of NEW-RUN-FILE.")

(defun new-run-file (&key (run *new-run-uuid*) process)
  "A registration whose every fact about the run is new. PROCESS is an alist of changes
to the process that it names."
  (parse-example :set `(("run" . ,(json-string run))
                        ("project" . "\"other\"")
                        ("worktree" . "\"/tmp/other\"")
                        ("harness" . "\"codex\"")
                        ("confinement" . "\"unjailed\"")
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

(defun stored (&key conversation retired-p)
  "The row of the launch that PARSE-EXAMPLE registered."
  (make-stored-launch :boot *boot-uuid* :pid-namespace 4026531836
                      :start-ticks 48211734 :run *run-uuid*
                      :conversation conversation :retired-p retired-p))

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
  (expect-socket-only (stored :conversation *conversation*)
                      (new-run-file :run *run-uuid*) '(:present)))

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

(defun readable-effect (effect)
  "EFFECT, with an answer as the code and id of an error, or else as its line."
  (destructuring-bind (name &optional connection answer) effect
    (cond ((null answer) effect)
          ((typep answer 'protocol-error)
           (list name connection (answer-summary answer)))
          (t
           (list name connection (sb-ext:octets-to-string (answer-line answer)))))))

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
      (expect-retired *report-id*
                      (make-report-received :b run (read-message :report))))))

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

(test a-report-from-an-earlier-run-is-refused
  (dolist (connection '(:a :b)) ; one that is attached, and a new one
    (dolist (conversation (list *conversation* "another"))
      (expect-request (stored :conversation conversation)
                      (make-report-received connection *earlier-run-uuid*
                                            (read-message :report))
                      '() '(:a)
                      `((:answer ,connection (:old-run ,*report-id*)))))))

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

(in-package #:postal-broker/tests)
(in-suite :broker)

;;;; Requests over real sockets: the answers, what they change, and what they do beside a check.

;;; Answers

(defun refusal-p (answer code &optional (id *request-id*))
  "Whether ANSWER is the error CODE for the request ID."
  (and (equal code (code-of answer))
       (equal id (gethash "id" answer))))

(defun call-noting-attachments (broker id work)
  "Call WORK, and return how many connections were attached at each answer that the broker gave."
  (let ((counts (make-notes)))
    (call-with-notes-of-calls '(answer)
                              (lambda (&rest call)
                                (declare (ignore call))
                                (note (length (connections-in-memory broker id)) counts))
                              work)
    (reverse (car counts))))

(test a-report-of-an-earlier-run-answers-old-run
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a")))
      (with-clients (clients 3 (socket-path id directory))
        (destructuring-bind (earlier later reconnected) clients
          (is (greeted-p earlier))
          (is (accepted-p earlier (report-line "first")))
          (register directory "a" :run *new-run*)
          (is (greeted-p later :role "hook" :run *new-run*))
          (is (accepted-p later (report-line "second")))
          (is (greeted-p reconnected))
          (let ((row (row id)))
            (dolist (client (list earlier reconnected earlier))
              (is (refusal-p (exchange client (report-line "late")) "old-run")))
            (is (equal row (row id)))
            (is (equal "second" (getf row :conversation)))))))))

(test an-unsupported-version-closes-the-connection
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a")))
      (with-client (client (socket-path id directory))
        (is (equal '(0) (call-noting-attachments
                         broker id
                         (lambda ()
                           (is (refusal-p (exchange client (hello-line :version 2))
                                          "unsupported-version"))))))
        (is (eq :end (receive client)))))))

(test a-refused-hello-does-not-count
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a")))
      (with-client (client (socket-path id directory))
        (dolist (line (list (hello-line :run "not a run") (hello-line :role "neither")))
          (is (refusal-p (exchange client line) "bad-message")))
        (is (null (connections-in-memory broker id)))
        (is (refusal-p (exchange client (report-line "c")) "hello-required"))
        (is (eq :end (receive client))))
      (with-client (client (socket-path id directory))
        (is (refusal-p (exchange client (hello-line :run "not a run")) "bad-message"))
        (is (greeted-p client))
        (is (accepted-p client (report-line "c")))))))

(test a-second-hello-changes-nothing
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a")))
      (with-client (client (socket-path id directory))
        (is (greeted-p client))
        (register directory "a" :run *new-run*)
        (let ((before (snapshot broker directory id)))
          (is (refusal-p (exchange client (hello-line :run *new-run*)) "bad-message"))
          (is (equal before (snapshot broker directory id))))
        (is (accepted-p client (report-line "c")) "still of the run that it named first")))))

(test only-some-errors-close-the-connection
  (with-broker (broker directory log)
    (with-client (client (socket-path (make-live broker directory "a") directory))
      (is (greeted-p client))
      (loop for (type code) in '(("send" "unknown-type") ("report-conversation" "bad-message"))
            do (is (refusal-p (exchange client (format nil "{\"type\":~S,\"id\":~S}"
                                                       type *request-id*))
                              code)))
      (is (accepted-p client (report-line "c")))
      (is (refusal-p (exchange client "not json") "bad-json" 'null))
      (is (eq :end (receive client))))))

(test a-silent-client-is-asked-for-a-hello
  (with-broker (broker directory log :limits '(:hello-limit 1/5 :answer-limit 7))
    (is (equal '(1/5 7) (limits (server broker))) "not the defaults")
    (with-client (client (socket-path (make-live broker directory "a") directory))
      (is (refused-p client "hello-required")))))

;;; Attachments

(test an-adapter-attaches-and-detaches
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a")))
      (flet ((connections () (connections-in-memory broker id)))
        (with-clients (clients 3 (socket-path id directory))
          (destructuring-bind (first hook second) clients
            (is (equal (launch-id-text id)
                       (gethash "launch" (gethash "value" (exchange first (hello-line))))))
            (is (= 1 (length (connections))))
            (is (greeted-p hook :role "hook"))
            (is (= 1 (length (connections))))
            (is (greeted-p second))
            (let ((both (connections)))
              (is (= 2 (length both)))
              (close-client hook)
              (close-client first)
              (wait-until (lambda () (= 1 (length (connections)))))
              (is (equal (list (first both)) (connections))))))
        (await-empty-memory broker)
        (await-no-connection)
        (is (null (undetached broker)))))))

(test a-connection-detaches-however-it-ends
  (dolist (end (list (lambda (broker id client)
                       (declare (ignore broker id))
                       (send-line client "not json"))
                     (lambda (broker id client)
                       (declare (ignore client))
                       (close-launch-socket (server broker) id))
                     (lambda (broker id client)
                       (declare (ignore broker id))
                       (call-with-wrapper 'read-request
                                          (lambda (&rest call)
                                            (declare (ignore call))
                                            (error 'storage-condition))
                                          (lambda ()
                                            (send-line client (report-line "c"))
                                            (await-no-connection))))))
    (with-broker (broker directory log)
      (let ((id (make-live broker directory "a")))
        (with-client (client (socket-path id directory))
          (is (greeted-p client))
          (is (= 1 (length (connections-in-memory broker id))))
          (funcall end broker id client)
          (await-empty-memory broker))))))

;;; Failures

(test a-bug-answers-internal
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a")))
      (flet ((check-internal (client failing line request-id
                              &optional (condition *failure*) (text condition))
               (setf (car log) '())
               (let ((answer (call-with-failure failing (lambda () (exchange client line))
                                                condition)))
                 (is (refusal-p answer "internal" request-id))
                 (is (equal "the broker failed to do this" (gethash "message" answer))))
               (is (= 1 (length (car log))))
               (is (logged-p (first (car log)) (launch-id-text id) text))))
        (with-clients (clients 2 (socket-path id directory))
          (destructuring-bind (client unheard) clients
            (check-internal client 'decide (hello-line) *request-id*)
            (check-internal client 'read-request (hello-line) 'null)
            (check-internal client 'read-request (hello-line) 'null 'unprintable "UNPRINTABLE")
            (is (greeted-p client))
            (check-internal client 'decide (report-line "c") *request-id*)
            (is (accepted-p client (report-line "c")))
            (is (= 1 (length (connections-in-memory broker id))))
            (check-internal unheard 'decide (hello-line) *request-id*)
            (is (= 1 (length (connections-in-memory broker id))))
            (is (refusal-p (exchange unheard (report-line "d")) "hello-required"))
            (is (eq :end (receive unheard)))))))))

(test a-failed-request-changes-nothing
  (loop for (line . failures) in `((,(hello-line) read-launch read-registration store-fact :commit)
                                   (,(report-line "later") read-launch store-fact :commit))
        do (dolist (failure failures)
             (with-broker (broker directory log)
               (let ((id (make-live broker directory "a")))
                 (with-client (client (socket-path id directory))
                   (if (equal line (hello-line))
                       (register directory "a" :run *new-run*)
                       (is (and (greeted-p client) (accepted-p client (report-line "first")))))
                   (setf (car log) '())
                   (let ((before (snapshot broker directory id)))
                     (is (refusal-p (call-with-failure failure (lambda () (exchange client line)))
                                    "internal"))
                     (is (equal before (snapshot broker directory id)) "~A, ~A" line failure)
                     (is (= 1 (length (car log))) "no fact")
                     (is (logged-p (first (car log)) *failure*))
                     (is (accepted-p client line))
                     (is (not (equal (first before) (row id))) "a change was due"))))))))

(test a-lost-reply-to-a-commit-ends-the-connection
  (loop for (line attached . committed) in `((,(hello-line) 0 :run ,*new-run*)
                                             (,(report-line "c") 1 :conversation "c"))
        do (with-broker (broker directory log)
             (let ((id (make-live broker directory "a")) (locked (make-notes)))
               (with-client (client (socket-path id directory))
                 (if (equal line (hello-line))
                     (register directory "a" :run *new-run*)
                     (is (greeted-p client)))
                 (setf (car log) '())
                 (call-with-notes-of-calls
                  '(usable-p)
                  (lambda (&rest call)
                    (declare (ignore call))
                    (note (state-lock-held-p broker) locked))
                  (lambda ()
                    (call-losing-the-reply-to-commit
                     broker
                     (lambda ()
                       (is (eq :end (exchange client line)) "~A" line)
                       (await-no-connection))))))
               (is (shows-p (row id) committed))
               (is (equal '(t) (car locked)))
               (is (= attached (length (connections-in-memory broker id))) "nothing is applied")
               (is (= 2 (length (car log))))
               (is (logged-p (second (car log)) (launch-id-text id) "a request failed"))
               (is (logged-p (first (car log)) (launch-id-text id) "detach failed"))))))

(test an-answer-that-fails-undoes-nothing
  (loop for (condition text) in `((,*failure* ,*failure*) (unprintable "UNPRINTABLE"))
        do (with-broker (broker directory log)
             (let ((id (make-live broker directory "a")) (answers (make-notes)))
               (with-client (client (socket-path id directory))
                 (is (greeted-p client))
                 (setf (car log) '())
                 (call-with-wrapper 'answer
                                    (lambda (answer connection message)
                                      (declare (ignore answer connection))
                                      (note message answers)
                                      (error condition))
                                    (lambda ()
                                      (send-line client (report-line "c"))
                                      (is (eq :end (receive client))))))
               (is (equal "c" (column id :conversation)))
               (is (= 1 (length (car answers))) "and no other after it")
               (is (= 2 (length (car log))) "the fact and the failure")
               (is (logged-p (first (car log)) (launch-id-text id) "answer failed" text))
               (await-empty-memory broker)))))

(test a-client-that-leaves-early-is-no-failure
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a")))
      (setf (car log) '())
      (with-client (client (socket-path id directory))
        (is (greeted-p client))
        (with-held-call (answer 'answer :before t)
          (send-line client (report-line "last words"))
          (await-held answer)
          (close-client client)
          (release answer)
          (await-empty-memory broker)))
      (is (equal "last words" (column id :conversation)))
      (is (= 1 (length (car log))) "only the fact"))))

;;; The file is read at each hello, under the lock

(test a-hook-can-bring-the-new-run
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a")))
      (with-clients (clients 3 (socket-path id directory))
        (destructuring-bind (earlier hook adapter) clients
          (is (greeted-p earlier))
          (is (accepted-p earlier (report-line "old")))
          (register directory "a" :run *new-run*)
          (is (greeted-p hook :role "hook" :run *new-run*))
          (is (equal '(nil nil) (list (column id :conversation) (column id :conversation-at))))
          (is (accepted-p hook (report-line "new")))
          (let ((row (row id)))
            (is (shows-p row (list :run *new-run* :conversation "new")))
            (is (accepted-p hook (report-line "new")) "the same again")
            (is (greeted-p adapter :run *new-run*))
            (check-launches broker)
            (is (equal row (row id)))))))))

(test a-report-does-not-read-the-file
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a")) (reads (make-notes)))
      (with-clients (clients 2 (socket-path id directory))
        (is (greeted-p (first clients)))
        (register directory "a" :run *new-run*)
        (call-with-notes-of-calls
         '(read-registration)
         (lambda (&rest call) (note call reads))
         (lambda ()
           (is (accepted-p (first clients) (report-line "mine")))
           (is (null (car reads)))
           (is (shows-p (row id) (list :run *run* :conversation "mine")))
           (is (greeted-p (second clients) :role "hook" :run *new-run*))
           (is (= 1 (length (car reads))))))
        (is (equal *new-run* (column id :run)))))))

(test a-hello-needs-no-good-file
  (with-broker (broker directory log)
    (let* ((id (make-live broker directory "a"))
           (file (registration-path directory id))
           (row (row id)))
      (dolist (spoil (list (lambda () (register directory "a" :later 1 :run *new-run*))
                           (lambda () (write-file file "{}"))
                           (lambda () (sb-posix:unlink file))))
        (funcall spoil)
        (dolist (role '("adapter" "hook"))
          (with-client (client (socket-path id directory))
            (is (greeted-p client :role role))
            (is (equal row (row id)))))))))

;;; Requests and checks side by side. A held call stops one thread at a known step, and SBCL says
;;; which thread waits for the state lock.

(defun start-check (broker)
  (sb-thread:make-thread (lambda () (check-launches broker)) :name "check"))

(defun await-end (thread)
  (sb-thread:join-thread thread :timeout 10))

(test a-replaced-file-never-loses-to-the-older-run
  (dolist (readers '((:hello :hello) (:hello :check) (:check :hello)))
    (with-broker (broker directory log)
      (let ((id (make-live broker directory "a")))
        (with-clients (clients 2 (socket-path id directory))
          (flet ((start (reader client)
                   "Let another thread read the file. Return a function that waits for its end."
                   (ecase reader
                     (:hello (send-line client (hello-line))
                      (lambda () (is (search "\"result\"" (receive client)))))
                     (:check (let ((check (start-check broker)))
                               (lambda () (await-end check)))))))
            (with-held-call (first-read 'read-registration)
              (let ((first-end (start (first readers) (first clients))))
                (await-held first-read)
                (register directory "a" :run *new-run*)
                (let ((second-end (start (second readers) (second clients))))
                  (await-at-state-lock broker)
                  (is (equal *run* (column id :run)))
                  (release first-read)
                  (funcall first-end)
                  (funcall second-end))))
            (is (equal *new-run* (column id :run)) "~S" readers)))))))

(test a-request-that-waits-while-its-launch-retires
  (loop for (line . greeting) in `((,(hello-line)) (,(report-line "late") :role "hook"))
        do (with-broker (broker directory log)
             (let ((id (make-ended broker directory "a")))
               (with-client (client (socket-path id directory))
                 (when greeting
                   (is (apply #'greeted-p client greeting)))
                 (with-held-call (retirement 'store-fact)
                   (with-held-call (closing 'close-launch-socket :before t)
                     (let ((check (start-check broker)))
                       (await-held retirement)
                       (is (equal '(0)
                                  (call-noting-attachments
                                   broker id
                                   (lambda ()
                                     (send-line client line)
                                     (await-at-state-lock broker)
                                     (release retirement)
                                     (await-held closing)
                                     (is (refused-p client "retired"))))))
                       (release closing)
                       (await-end check)))))
               (is (retired-p id))
               (is (null (column id :conversation)))
               (is (null (remaining-files directory id)))))))

(test an-adapter-that-attaches-just-before-the-retirement
  (with-broker (broker directory log)
    (let ((id (make-ended broker directory "a")))
      (with-client (client (socket-path id directory))
        (with-held-call (closing 'close-launch-socket :before t)
          (with-held-call (hello 'read-registration)
            (send-line client (hello-line))
            (await-held hello)
            (let ((check (start-check broker)))
              (await-at-state-lock broker)
              (release hello)
              (await-held closing)
              (is (search "\"result\"" (receive client)))
              (is (= 1 (length (connections-in-memory broker id))))
              (release closing)
              (await-end check))))
        (is (eq :end (receive client))))
      (await-empty-memory broker)
      (is (retired-p id)))))

(test a-line-read-before-the-close-is-handled-after-it
  (loop for (make attached) in '((make-ended 0) (make-live 1))
        do (with-broker (broker directory log)
             (let ((id (funcall make broker directory "a")))
               (with-client (client (socket-path id directory))
                 (is (equal (list attached)
                            (call-noting-attachments
                             broker id
                             (lambda ()
                               (with-held-call (line 'next-line)
                                 (send-line client (hello-line))
                                 (await-held line)
                                 (if (eq make 'make-ended)
                                     (check-launches broker)
                                     (close-launch-socket (server broker) id))
                                 (is (not (socket-open-p (server broker) id)))
                                 (setf (car log) '())
                                 (release line)
                                 (await-no-connection)
                                 (is (eq :end (receive client)))))))))
               (is (null (connections-in-memory broker id)))
               (is (null (car log)))))))

(test a-late-detach-removes-only-its-own-attachment
  (dolist (end (list (lambda (broker id client) ; the adapter has lost its connection
                       (declare (ignore broker id))
                       (close-client client))
                     (lambda (broker id client) ; the accept thread ends
                       (declare (ignore client))
                       (sb-bsd-sockets:socket-shutdown
                        (postal-broker/socket-server::launch-socket-listener
                         (launch-socket (server broker) id))
                        :direction :io))))
    (with-broker (broker directory log)
      (let ((id (make-live broker directory "a")))
        (with-client (old (socket-path id directory))
          (is (greeted-p old))
          (with-held-call (detach 'change-launch :before t)
            (funcall end broker id old)
            (await-held detach)
            (check-launches broker)
            (with-client (new (socket-path id directory))
              (is (greeted-p new))
              (let ((connections (connections-in-memory broker id)))
                (is (= 2 (length connections)))
                (release detach)
                (wait-until (lambda () (= 1 (length (connections-in-memory broker id)))))
                (is (equal (list (first connections)) (connections-in-memory broker id)))
                (is (accepted-p new (report-line "again")))))))))))

(test a-failed-detach-is-done-by-the-next-check
  (loop for (make condition . texts) in '((make-live error "detach failed")
                                          (make-ended error "detach failed")
                                          (make-live unprintable "detach failed" "UNPRINTABLE")
                                          (make-live storage-condition "a connection failed"))
        do (with-broker (broker directory log)
             (let ((id (funcall make broker directory "a")))
               (with-client (client (socket-path id directory))
                 (is (greeted-p client))
                 (setf (car log) '())
                 (call-with-wrapper
                  'read-launch
                  (lambda (read-launch &rest arguments)
                    (if (member sb-thread:*current-thread* (threads-of "" "connection"))
                        (error condition)
                        (apply read-launch arguments)))
                  (lambda ()
                    (if (eq make 'make-ended)
                        (check-launches broker)
                        (close-client client))
                    (await-no-connection))))
               (is (= 1 (length (connections-in-memory broker id))))
               (is (apply #'logged-p (first (car log)) (launch-id-text id) texts))
               (when (eq make 'make-ended) ; so that only the detach is left to fail
                 (call-with-failure 'read-launch
                                    (lambda ()
                                      (check-logged-once broker log "detach" *failure*))))
               (check-launches broker)
               (is (null (connections-in-memory broker id)))
               (is (null (undetached broker)))))))

(test a-failed-detach-is-kept-under-the-state-lock
  (with-broker (broker directory log)
    (with-client (client (socket-path (make-live broker directory "a") directory))
      (is (greeted-p client))
      (with-held-call (noted 'postal-broker/broker::note-launch)
        (call-with-failure 'read-launch
                           (lambda ()
                             (close-client client)
                             (await-held noted)))
        (postal-broker/broker::with-state-lock (broker)
          (release noted)
          (await-at-state-lock broker)
          (is (null (undetached broker))))
        (await-no-connection)
        (is (= 1 (length (undetached broker))))))
    (check-launches broker)
    (await-empty-memory broker)))

(test answers-are-sent-without-the-state-lock
  (with-broker (broker directory log)
    (let ((id (make-live broker directory "a")) (held (make-notes)))
      (call-with-notes-of-calls
       '(answer)
       (lambda (&rest call)
         (declare (ignore call))
         (note (state-lock-held-p broker) held))
       (lambda ()
         (with-client (client (socket-path id directory))
           (is (greeted-p client))
           (is (accepted-p client (report-line "c")))
           (is (equal "bad-message" (code-of (exchange client (hello-line)))))
           (call-with-failure
            'store-fact
            (lambda ()
              (is (equal "internal" (code-of (exchange client (report-line "d"))))))))))
      (is (equal '(nil nil nil nil) (car held))))))

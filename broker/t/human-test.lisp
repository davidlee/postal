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

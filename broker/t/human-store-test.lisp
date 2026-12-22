(in-package #:postal-broker/tests)
(in-suite :human)

(defun uuid-with-prefix (prefix number)
  "A UUID whose first eight characters are PREFIX, distinguished by NUMBER."
  (format nil "~A-0000-4000-8000-~12,'0D" prefix number))

(test migration-5-on-a-schema-4-database-gives-every-party-an-address
  (with-empty-database (name)
    (with-temporary-directory (at-0004)
      (copy-real-migrations at-0004 "0001-launches.sql" "0002-mailbox.sql"
                            "0003-wakes.sql" "0004-deliveries-by-message.sql")
      (let ((message (test-uuid 1))
            (notice (test-uuid 2))
            (delivery (test-uuid 11))
            (notice-delivery (test-uuid 12))
            (request (test-uuid 22)))
        (with-open-store (store name at-0004)
          (with-store-transaction (store)
            (insert-launch-before-0003 *registered*)
            (insert-launch-before-0003 *other-registered*)
            (insert-launch-before-0003
             (list* :launch-registered :launch "not-a-launch" (cdddr *registered*)))
            (insert-message message :sender *launch-text* :text "letter")
            (insert-delivery delivery message *other-launch-text*)
            (pomo:execute "insert into strandings (delivery) values ($1)" delivery)
            (insert-notice notice message)
            (insert-delivery notice-delivery notice *launch-text*)
            (insert-request *launch-text* request :type "send"
                            :content (format nil "{\"to\":\"~A\"}" *other-launch-text*)
                            :result "{}" :column "launch")))
        (with-open-store (store name)
          (is (equal *migration-numbers* (recorded-migrations)))
          (is (equal (sort (list "human" "not-a-launch" *launch-text* *other-launch-text*)
                           #'string<)
                     (pomo:query "select id from addresses order by id" :column)))
          (is (zerop (pomo:query "select count(*) from messages
                                  where sender is not null
                                    and sender not in (select id from addresses)" :single)))
          (is (zerop (pomo:query "select count(*) from deliveries
                                  where recipient not in (select id from addresses)"
                                 :single)))
          (is (null (getf (query-row "select sender from messages where id = $1" notice)
                          :sender)))
          (is (equal *launch-text*
                     (pomo:query "select address from requests where id = $1"
                                 request :single)))
          (is (equal '(:cap-override nil)
                     (query-row "select cap_override from launches where id = $1"
                                *launch-text*))))))))

(test an-older-broker-refuses-a-database-at-migration-5
  (with-empty-database (name)
    (with-open-store (store name)
      (is (equal *migration-numbers* (recorded-migrations))))
    (with-temporary-directory (at-0004)
      (copy-real-migrations at-0004 "0001-launches.sql" "0002-mailbox.sql"
                            "0003-wakes.sql" "0004-deliveries-by-message.sql")
      (signals newer-database (open-store (connection-arguments name) at-0004)))))

(test the-addresses-and-cap-override-constraints
  (with-test-database (store)
    (store-facts store *registered*)
    (each-rejected cl-postgres-error:check-violation
      (pomo:execute "update launches set cap_override = 0 where id = $1" *launch-text*)
      (pomo:execute "update launches set cap_override = 1001 where id = $1" *launch-text*))
    (dolist (cap '(1 1000))
      (pomo:execute "update launches set cap_override = $1 where id = $2" cap *launch-text*)
      (is (= cap (getf (query-row "select cap_override from launches where id = $1"
                                  *launch-text*)
                       :cap-override))))
    (signals cl-postgres-error:foreign-key-violation
      (insert-launch-before-0003
       (list* :launch-registered :launch "no-address@1-1" (cdddr *registered*))))
    (insert-message (test-uuid 1) :sender "human" :text "from the human")
    (insert-delivery (test-uuid 11) (test-uuid 1) "human")
    (is (equal "human" (getf (query-row "select sender from messages where id = $1"
                                        (test-uuid 1))
                             :sender)))
    (is (equal "human" (getf (query-row "select recipient from deliveries where id = $1"
                                        (test-uuid 11))
                             :recipient)))
    (pomo:execute "insert into addresses (id) values ($1)" "not-a-launch")
    (is (= 1 (pomo:query "select count(*) from addresses where id = $1"
                         "not-a-launch" :single)))
    (dolist (name '("messages_by_sender" "messages_by_sent_at"
                    "acknowledgements_by_at" "hints_by_started_at"))
      (is (= 1 (pomo:query "select count(*) from pg_indexes
                            where schemaname = 'public' and indexname = $1"
                           name :single))
          "~A is missing" name))))

(test registration-inserts-the-address-and-a-new-run-keeps-the-override
  (with-test-database (store)
    (flet ((cap-override ()
             (getf (query-row "select cap_override from launches where id = $1" *launch-text*)
                   :cap-override))
           (address-count ()
             (pomo:query "select count(*) from addresses" :single)))
      (store-facts store *registered*)
      (is (= 1 (pomo:query "select count(*) from addresses where id = $1"
                           *launch-text* :single)))
      (store-facts store (list :cap-set :launch *launch-text* :cap 10))
      (is (= 10 (cap-override)))
      (let ((launch (read-launch *launch-id*)))
        (is (= 10 (stored-launch-cap-override launch)))
        (is (equal "postal" (stored-launch-project launch))))
      (let ((count (address-count)))
        (store-facts store (append *run-started* (list :send-cap 25)))
        (is (= 10 (cap-override)))
        (is (= count (address-count))))
      (store-facts store (list :cap-set :launch *launch-text* :cap nil))
      (is (null (cap-override)))
      (is (null (stored-launch-cap-override (read-launch *launch-id*)))))))

(test a-request-of-human-is-stored-and-read-back
  (with-test-database (store)
    (let ((id (test-uuid 21))
          (content "{\"to\":\"postal.3@4242-1797296380\"}")
          (result "{\"message\":\"00000000-0000-4000-8000-000000000001\"}"))
      (store-facts store (list :request-recorded :launch "human" :request id
                                                      :type "send" :content content
                                                      :result result))
      (is (equal "human" (pomo:query "select address from requests where id = $1"
                                     id :single)))
      (let ((record (read-request-record "human" id)))
        (is (not (null record)))
        (is (equal "send" (request-record-type record)))
        (is (equal "postal.3@4242-1797296380"
                   (gethash "to" (request-record-content record))))
        (is (equal "00000000-0000-4000-8000-000000000001"
                   (gethash "message" (request-record-result record))))))))

(test human-is-always-live
  (with-test-database (store)
    (is (zerop (pomo:query "select count(*) from launches where id = 'human'" :single)))
    (is (eq :live (read-standing "human")))
    (is (null (read-standing *other-launch-id*)))
    (store-facts store *registered* *other-registered*)
    (is (eq :live (read-standing *launch-id*)))
    (store-facts store (list :launch-retired :launch *other-launch-text*
                             :evidence :process-ended))
    (is (eq :retired (read-standing *other-launch-id*)))))

(test the-human-s-letter-shows-the-confinement-human
  (with-test-database (store)
    (store-facts store *registered*)
    (insert-message (test-uuid 1) :sender "human" :text "hello from the human")
    (insert-delivery (test-uuid 11) (test-uuid 1) *launch-text*)
    (let ((inbox (read-inbox *launch-text* 10)))
      (is (= 1 (length inbox)))
      (let ((letter (first inbox)))
        (is (equal "human" (letter-sender letter)))
        (is (equal "human" (letter-sender-confinement letter)))))))

(test read-name-holders-lists-every-live-holder-by-id
  (with-test-database (store)
    (flet ((launch-fact (id)
             (list* :launch-registered :launch id (cdddr *registered*))))
      (let ((live-a "postal@1707857-1797296380")
            (retired "postal@1707858-1797296380")
            (live-b "postal@1707859-1797296380"))
        (store-facts store (launch-fact live-a) (launch-fact retired) (launch-fact live-b))
        (store-facts store (list :launch-retired :launch retired :evidence :process-ended))
        (is (equal (list live-a live-b) (read-name-holders "postal")))
        (is (not (member retired (read-name-holders "postal") :test #'equal)))
        (is (null (read-name-holders "no-such-name")))))))

(test prefix-reads-are-scoped-to-the-caller-and-capped-at-6
  (with-test-database (store)
    (store-facts store *registered* *other-registered*)
    (let ((human-deliveries (loop for number from 1 to 7
                                  collect (uuid-with-prefix "aaaaaaaa" number)))
          (other-delivery (uuid-with-prefix "aaaaaaaa" 8))
          (human-sent (loop for number from 1 to 7
                            collect (uuid-with-prefix "bbbbbbbb" number)))
          (other-sent (uuid-with-prefix "bbbbbbbb" 8))
          (received (uuid-with-prefix "cccccccc" 1))
          (received-delivery (uuid-with-prefix "dddddddd" 1)))
      (loop for number from 1 to 7
            for delivery in human-deliveries
            for message = (test-uuid number)
            do (insert-message message :sender *launch-text*
                                      :text (format nil "letter ~D" number))
               (insert-delivery delivery message "human"))
      (insert-message (test-uuid 8) :sender *launch-text* :text "not for the human")
      (insert-delivery other-delivery (test-uuid 8) *other-launch-text*)
      (loop for message in human-sent
            do (insert-message message :sender "human" :text "from the human"))
      (insert-message other-sent :sender *launch-text* :text "not from the human")
      (insert-message received :sender *launch-text* :text "to the human")
      (insert-delivery received-delivery received "human")
      (let ((prefixes (read-delivery-prefixes "human" (list "aaaaaaaa"))))
        (is (= 1 (length prefixes)))
        (let ((ids (first prefixes)))
          (is (= 6 (length ids)))
          (is (every (lambda (id) (member id human-deliveries :test #'equal)) ids))
          (is (not (member other-delivery ids :test #'equal)))))
      (is (equal (list (list (first human-deliveries)))
                 (read-delivery-prefixes "human" (list (first human-deliveries)))))
      (is (equal (list nil)
                 (read-delivery-prefixes "human" (list other-delivery))))
      (is (equal (list (list received-delivery) nil (list (second human-deliveries)))
                 (read-delivery-prefixes "human" (list "dddddd" other-delivery
                                                       (second human-deliveries))))
          "one list for each prefix, in their order")
      (let ((sent (read-message-prefixes "human" "bbbbbb" :sent)))
        (is (= 6 (length sent)))
        (is (every (lambda (id) (member id human-sent :test #'equal)) sent))
        (is (not (member other-sent sent :test #'equal))))
      (is (equal (list received)
                 (read-message-prefixes "human" "cccccc" :sent-or-received)))
      (is (null (read-message-prefixes "human" "cccccc" :sent)))
      (is (null (read-message-prefixes "human" other-sent :sent-or-received))
          "a message the human neither sent nor received"))))

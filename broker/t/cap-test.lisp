(in-package #:postal-broker/tests)
(in-suite :human)

;;;; The admin socket's cap: what it sets, what it refuses, and what the next send sees.
;;;; The launches columns checked below are launches.cap_override (via :cap-override of
;;;; COLUMN) and launches.send_cap (via :send-cap). The core's cap-refusal is the rule that
;;;; refuses a send at its cap; over the socket that refusal is cap-reached.

;;; Helpers

(defun cap-line (launch &optional (set :absent))
  "The request line of a cap of LAUNCH (a name or a launch ID). SET :ABSENT leaves the set field
out, NIL sends null (clear), and an integer sets the cap to it."
  (let ((launch (id-text launch)))
    (cond ((eq set :absent)
           (request-line "cap" (list "launch" launch)))
          ((null set)
           (format nil "{\"type\":\"cap\",\"id\":~A,\"launch\":~A,\"set\":null}"
                   (com.inuoe.jzon:stringify (next-request-id))
                   (com.inuoe.jzon:stringify launch)))
          (t
           (request-line "cap" (list "launch" launch "set" set))))))

(defun answer-value (client line)
  "The value table of the answer to LINE on CLIENT, which must be a result."
  (let* ((answer (exchange client line))
         (value (value-of answer)))
    (is (hash-table-p value) "~S was not answered with a result: ~S"
        line (plain answer))
    value))

(defun cap-of (client launch &optional (set :absent))
  "Ask the admin CLIENT to cap LAUNCH with SET, and return the answer's value table."
  (answer-value client (cap-line launch set)))

(defun check-cap-value (value launch cap source sends turn)
  "Check VALUE, a cap answer's value table, has exactly its five fields with these values."
  (is (equal (list "cap" "launch" "sends" "source" "turn") (keys-of value))
      "the fields of the cap value: ~S" (plain value))
  (is (equal (list (id-text launch) cap source sends turn)
             (list (get-field value "launch") (get-field value "cap")
                   (get-field value "source") (get-field value "sends")
                   (get-field value "turn")))
      "the cap value: ~S" (plain value)))

(defun check-cap-refusal (client line code probe &key message)
  "Check that LINE gets the error CODE on the admin CLIENT, and that a cap request for the live
PROBE on that same connection is then answered. Return the error's message."
  (let* ((id (line-id line))
         (answer (exchange client line))
         (text (get-field answer "message")))
    (is (refusal-p answer code id) "~A: ~S" code (plain answer))
    (when message
      (is (equal message text) "the message of ~A" code))
    (is (hash-table-p (cap-of client probe))
        "the admin connection was not kept after ~A" code)
    text))

;;;; VT-1: the three rows of section 7: raising, lowering and clearing the cap.

(test a-raised-cap-lets-the-capped-launch-send
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice")))
      (with-owner-client (admin :admin directory)
        (with-greeted (directory (launch a))
          (check-cap-value (cap-of admin "alice") a 3 "default" 0 nil)
          (is (null (column a :cap-override)))
          (is (hash-table-p (value-of (exchange launch (turn-line "conv" "turn-1")))))
          (dotimes (n 3)
            (is (hash-table-p
                 (value-of (exchange launch
                                     (request-line "send"
                                                   (send-fields a (format nil "one ~D" n))))))
                "a send below the default cap is accepted"))
          (let ((line (request-line "send" (send-fields a "fourth"))))
            (is (refusal-p (exchange launch line) "cap-reached" (line-id line))))
          (is (= 3 (launch-sends a)))
          (check-cap-value (cap-of admin "alice" 10) a 10 "override" 3 t)
          (is (eql 10 (column a :cap-override)) "the cap is stored on the launch")
          (is (hash-table-p
               (value-of (exchange launch
                                   (request-line "send" (send-fields a "after cap")))))
              "a send below the raised cap is accepted")
          (is (= 4 (launch-sends a))))))))

(test a-lowered-cap-refuses-until-the-next-turn
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice" :send-cap 10)))
      (with-owner-client (admin :admin directory)
        (with-greeted (directory (launch a))
          (is (eql 10 (column a :send-cap)))
          (check-cap-value (cap-of admin "alice") a 10 "launch" 0 nil)
          (is (hash-table-p (value-of (exchange launch (turn-line "conv" "turn-1")))))
          (dotimes (n 5)
            (is (hash-table-p
                 (value-of (exchange launch
                                     (request-line "send"
                                                   (send-fields a (format nil "one ~D" n))))))))
          (is (= 5 (launch-sends a)))
          (check-cap-value (cap-of admin a 4) a 4 "override" 5 t)
          (is (eql 4 (column a :cap-override)))
          (let ((line (request-line "send" (send-fields a "refused"))))
            (is (refusal-p (exchange launch line) "cap-reached" (line-id line))
                "a lowered cap refuses the next send of the same turn"))
          (is (= 5 (launch-sends a)) "the refused send is not counted")
          (is (hash-table-p (value-of (exchange launch (turn-line "conv" "turn-2")))))
          (is (hash-table-p
               (value-of (exchange launch
                                   (request-line "send" (send-fields a "next turn")))))
              "a new turn lets the launch send again")
          (is (= 1 (launch-sends a))))))))

(test a-cleared-cap-falls-back-to-the-default-cap
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice")))
      (with-owner-client (admin :admin directory)
        (with-greeted (directory (launch a))
          (is (hash-table-p (value-of (exchange launch (turn-line "conv" "turn-1")))))
          (dotimes (n 2)
            (is (hash-table-p
                 (value-of (exchange launch
                                     (request-line "send"
                                                   (send-fields a (format nil "one ~D" n))))))))
          (check-cap-value (cap-of admin "alice" 10) a 10 "override" 2 t)
          (check-cap-value (cap-of admin a nil) a 3 "default" 2 t)
          (is (null (column a :cap-override)) "clearing stores no override")
          (is (hash-table-p
               (value-of (exchange launch
                                   (request-line "send" (send-fields a "third")))))
              "the third send is accepted below the default")
          (let ((line (request-line "send" (send-fields a "fourth"))))
            (is (refusal-p (exchange launch line) "cap-reached" (line-id line))
                "the fourth send is refused at the default"))
          (is (= 3 (launch-sends a))))))))

;;;; VT-1: the value's five fields, its sources, and an absent set writing nothing.

(test a-cap-value-shows-its-source-and-absent-writes-nothing
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice"))
          (b (make-live broker directory "bob" :send-cap 5)))
      (with-owner-client (admin :admin directory)
        (setf (car log) '())
        (check-cap-value (cap-of admin "alice") a 3 "default" 0 nil)
        (is (null (column a :cap-override)))
        (is (null (car log)) "an absent cap wrote a fact")
        (check-cap-value (cap-of admin "bob") b 5 "launch" 0 nil)
        (is (eql 5 (column b :send-cap)))
        (check-cap-value (cap-of admin "bob" 8) b 8 "override" 0 nil)
        (is (eql 8 (column b :cap-override)))
        (setf (car log) '())
        (check-cap-value (cap-of admin "bob") b 8 "override" 0 nil)
        (is (eql 8 (column b :cap-override)) "an absent cap kept the override")
        (is (null (car log)) "an absent cap with an override wrote a fact")
        (check-cap-value (cap-of admin "bob" nil) b 5 "launch" 0 nil)
        (is (null (column b :cap-override)) "a clear returns to the launch's own cap")))))

;;;; VT-1: a new run keeps the override.

(test a-new-run-keeps-the-cap-override
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice")))
      (with-owner-client (admin :admin directory)
        (check-cap-value (cap-of admin "alice" 10) a 10 "override" 0 nil)
        (is (eql 10 (column a :cap-override)))
        (register directory "alice" :run *new-run* :send-cap 2)
        (check-launches broker)
        (is (eql 10 (column a :cap-override)) "a new run kept the override")
        (is (eql 2 (column a :send-cap)) "the new run brought its own cap")
        (is (null (column a :turn)))
        (is (zerop (column a :sends)))
        (check-cap-value (cap-of admin "alice") a 10 "override" 0 nil)))))

;;;; VT-1: the refusals, each followed by an answered request on the same admin connection.

(test cap-refusals-name-the-cause-and-keep-the-admin-connection
  (with-broker (broker directory log)
    (with-ending-launches (broker directory end
                           (twin-postal "twin" :project "postal")
                           (twin-other "twin" :project "other")
                           (b "bob")
                           (keeper "keeper"))
      (let ((ghost (parse-launch-id "ghost@1-2" directory)))
        (with-owner-client (admin :admin directory)
          (check-cap-refusal admin (cap-line "nobody" 10) "no-such-name" keeper)
          (let ((message (check-cap-refusal admin (cap-line "twin" 10)
                                            "ambiguous-name" keeper)))
            (is (search (launch-id-text twin-postal) message)
                "the message names the first holder")
            (is (search (launch-id-text twin-other) message)
                "the message names the second holder"))
          (check-cap-refusal admin (cap-line "human" 10) "bad-message" keeper)
          (check-cap-refusal admin (cap-line ghost 10) "no-such-launch" keeper)
          (retire broker end b)
          (check-cap-refusal admin (cap-line b 10) "recipient-retired" keeper)
          (check-cap-refusal admin (cap-line "bob" 10) "no-such-name" keeper))))))

;;;; VT-1: a cap writes no row of requests.

(test a-cap-writes-no-requests-row
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice")))
      (with-owner-client (admin :admin directory)
        (flet ((request-count ()
                 (pomo:query "select count(*) from requests" :single)))
          (let ((before (request-count)))
            (check-cap-value (cap-of admin "alice" 10) a 10 "override" 0 nil)
            (check-cap-value (cap-of admin "alice") a 10 "override" 0 nil)
            (check-cap-value (cap-of admin "alice" nil) a 3 "default" 0 nil)
            (check-cap-refusal admin (cap-line "nobody" 10) "no-such-name" a)
            (is (= before (request-count)) "a cap wrote a row of requests")))))))

;;;; VT-1: a cap and a send of one launch serialise under the state lock. Each send sees the cap
;;;; before or after the change, never a mix.

(test a-cap-and-a-send-of-one-launch-serialise
  (with-broker (broker directory log)
    (let ((a (make-live broker directory "alice" :send-cap 2)))
      (with-owner-client (admin :admin directory)
        (with-greeted (directory (launch a))
          (dotimes (n 5)
            (let ((turn (format nil "turn-~D" n)))
              (let ((cap-answer (cap-of admin a 2)))
                (is (hash-table-p cap-answer) "turn ~A: the cap is set" n)
                (is (eql 2 (get-field cap-answer "cap")))
                (is (equal "override" (get-field cap-answer "source"))))
              (is (hash-table-p (value-of (exchange launch (turn-line "conv" turn)))))
              (is (hash-table-p
                   (value-of (exchange launch
                                       (request-line "send" (send-fields a "one"))))))
              (is (= 1 (launch-sends a)))
              (let* ((send-two (request-line "send" (send-fields a "two")))
                     (cap-request (cap-line a 1))
                     (answers (race-two-requests broker launch send-two
                                                 admin cap-request :first :a))
                     (send-answer (first answers))
                     (cap-answer (second answers))
                     (value (value-of cap-answer)))
                (is (hash-table-p value)
                    "turn ~A: the cap is answered: ~S" n (plain cap-answer))
                (let ((accepted (hash-table-p (value-of send-answer))))
                  (if accepted
                      (is (= 2 (launch-sends a))
                          "turn ~A: a send that saw the old cap is counted" n)
                      (is (refusal-p send-answer "cap-reached" (line-id send-two))
                          "turn ~A: a send that saw the new cap is refused: ~S"
                          n (plain send-answer)))
                  (is (equal (list (launch-id-text a) 1 "override"
                                   (if accepted 2 1) t)
                             (list (get-field value "launch") (get-field value "cap")
                                   (get-field value "source") (get-field value "sends")
                                   (get-field value "turn")))
                      "turn ~A: the cap value agrees with the send: ~S"
                      n (plain cap-answer))
                  (is (= (if accepted 2 1) (launch-sends a))))
                (is (eql 1 (column a :cap-override)))))))))))

;;;; VT-2: the name passed to a new launch has no override.

(test the-name-passed-to-a-new-launch-has-no-override
  (with-broker (broker directory log)
    (with-ending-launches (broker directory end
                           (old-worker "worker")
                           (old-plain "plain"))
      (with-owner-client (admin :admin directory)
        (check-cap-value (cap-of admin "worker" 10) old-worker 10 "override" 0 nil)
        (check-cap-value (cap-of admin "plain" 10) old-plain 10 "override" 0 nil)
        (retire broker end old-worker old-plain)
        (let ((worker (make-live broker directory "worker" :send-cap 5))
              (plain (make-live broker directory "plain")))
          (is (not (equal (launch-id-text worker) (launch-id-text old-worker))))
          (is (null (column worker :cap-override)) "the new launch has no override")
          (is (eql 5 (column worker :send-cap)))
          (check-cap-value (cap-of admin "worker") worker 5 "launch" 0 nil)
          (is (null (column plain :cap-override)) "the new launch has no override")
          (is (null (column plain :send-cap)))
          (check-cap-value (cap-of admin "plain") plain 3 "default" 0 nil))))))

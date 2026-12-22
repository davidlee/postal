(in-package #:postal-broker/tests)
(in-suite :rally)

;;;; Rallies over a database: migration 0006, the store's guards, the facts that change a rally and
;;;; the view that reads it (SL-008 PHASE-01). Time passes only in the database: AGE-RALLY moves
;;;; a rally's timestamps back, as AGE-HINT does a hint's.

;;; Fixtures

(defparameter *rally* (test-uuid 801))
(defparameter *next-rally* (test-uuid 802))

(defun rally-opened (&rest changes)
  "The fact that opens *RALLY* as a binding rally with a referee, between the two launches of the
store tests. CHANGES, alternating keys and values, replace its keys."
  (list* :rally-opened
         (append changes
                 (list :rally *rally* :state :binding :referee "doctrine-rv" :reference "RV-042"
                       :worktree "/tmp/wt" :project "postal" :round-limit 20 :holder nil
                       :parties (list (list :launch *launch-text* :opener t :label "raiser")
                                      (list :launch *other-launch-text* :opener nil
                                            :label "responder"))))))

(defun open-without-a-referee (&rest changes)
  "The fact that opens *RALLY* with no referee, so that it starts open with *LAUNCH-TEXT* as holder."
  (apply #'rally-opened (append changes
                                (list :state :open :referee nil :reference nil :worktree nil
                                      :holder *launch-text*
                                      :parties (list (list :launch *launch-text* :opener t)
                                                     (list :launch *other-launch-text*
                                                           :opener nil))))))

(defun notice-sent (n kind recipient &key wake (rally *rally*))
  "The fact that stores the message N, a notice of KIND to RECIPIENT, with the delivery N + 10."
  (list :message-sent :launch nil :message (test-uuid n) :kind kind
                      :text (format nil "~A ~D: \"né\" ~A" kind n recipient)
                      :quiet nil :follows nil :delivery (test-uuid (+ n 10)) :recipient recipient
                      :reply-to nil :wake wake :rally rally))

(defun age-rally (rally seconds)
  "Move back by SECONDS every time that the view of RALLY takes an age from: the rally's own, both
parties' last act and their launches' turn start, the notice's delivery and wake, and the attempts."
  (flet ((back (table columns where)
           (pomo:execute (format nil "update ~A set ~{~A = ~:*~A - $2::int * interval '1 second'~^, ~}
                                      where ~A" table columns where)
                         rally seconds))
         (notice-delivery () "(select notice from rallies where id = $1)"))
    (back "rallies" '("opened_at" "hold_started_at" "notice_at" "stop_allowed_at" "answered_at")
          "id = $1")
    (back "rally_parties" '("last_act_at") "rally = $1")
    (back "launches" '("turn_at") "id in (select launch from rally_parties where rally = $1)")
    (back "messages" '("sent_at")
          (format nil "id = (select message from deliveries where id = ~A)" (notice-delivery)))
    (back "acknowledgements" '("at") (format nil "delivery = ~A" (notice-delivery)))
    (back "wakes" '("seen_at") (format nil "delivery = ~A" (notice-delivery)))
    (back "stop_attempts" '("started_at") "rally = $1")))

(defun view-plist (view)
  "The slots of VIEW that are not ages or parties, as a plist."
  (list :state (rally-view-state view) :referee (rally-view-referee view)
        :reference (rally-view-reference view) :round-limit (rally-view-round-limit view)
        :passes (rally-view-passes view) :holder (rally-view-holder view)
        :notice (rally-view-notice view) :notice-seen-p (rally-view-notice-seen-p view)
        :stop-allowed-since-notice-p (rally-view-stop-allowed-since-notice-p view)
        :refusals (rally-view-refusals view) :nudges (rally-view-nudges view)
        :asked (rally-view-asked view) :answered (rally-view-answered view)
        :ask-again-p (rally-view-ask-again-p view) :faults (rally-view-faults view)))

(defun view-shows-p (view &rest slots)
  "Whether the plist of VIEW has each of SLOTS, alternating keys and values."
  (shows-p (view-plist view) slots))

(defun rally-column (key)
  "The value of the column KEY of the row of *RALLY*, NIL when it is null."
  (getf (query-row (format nil "select ~A from rallies where id = $1"
                           (substitute #\_ #\- (string-downcase key)))
                   *rally*)
        key))

(defun party-of (view launch)
  (find launch (rally-view-parties view) :key #'rally-party-launch :test #'equal))

(defun recent-age-p (age &optional (earlier 0))
  "Whether AGE, in seconds, is that of a time EARLIER seconds before a moment ago."
  (and (realp age) (<= earlier age (+ earlier 5))))

(defmacro refused-by (condition constraint &body forms)
  "Check that FORMS signal CONDITION, from the constraint named CONSTRAINT."
  `(handler-case (progn ,@forms (fail "~S was not refused by ~A" ',forms ,constraint))
     (,condition (refusal)
       (is (equal ,constraint (cl-postgres:database-error-constraint-name refusal))
           "~S was refused by ~A" ',forms (cl-postgres:database-error-constraint-name refusal)))))

(defun insert-rally (&key (id *rally*) (state "binding") referee reference worktree holder ended
                       end-reason refusal (asked 0) (answered 0))
  "Insert a row of rallies with SQL of the test's own. The defaults make a valid binding rally."
  (pomo:execute "insert into rallies (id, state, referee, reference, worktree, project, round_limit,
                                      holder, ended_at, end_reason, refusal,
                                      asked_generation, answered_generation)
                 values ($1, $2, $3, $4, $5, 'postal', 20, $6, case when $7::boolean then now() end,
                         $8, $9, $10, $11)"
                id state (or referee :null) (or reference :null) (or worktree :null)
                (or holder :null) ended (or end-reason :null) (or refusal :null) asked answered))

;;; Migration 0006

(defparameter *migrations-before-0006*
  '("0001-launches.sql" "0002-mailbox.sql" "0003-wakes.sql" "0004-deliveries-by-message.sql"
    "0005-human.sql"))

(test migration-6-keeps-the-mail-a-request-and-the-stranded-notice ; EX-1, VT-1
  (with-empty-database (name)
    (with-temporary-directory (at-0005)
      (apply #'copy-real-migrations at-0005 *migrations-before-0006*)
      (let (counts pending notice)
        (with-open-store (store name at-0005)
          (store-facts store *registered* *other-registered*)
          (insert-message (test-uuid 1) :text "a letter")
          (insert-delivery (test-uuid 11) (test-uuid 1) *other-launch-text*)
          (pomo:execute "insert into strandings (delivery) values ($1)" (test-uuid 11))
          (insert-notice (test-uuid 2) (test-uuid 1))
          (insert-delivery (test-uuid 12) (test-uuid 2) *launch-text*)
          (insert-request *launch-text* (test-uuid 22) :content "{\"to\": \"x\"}")
          (setf counts (mailbox-counts)
                pending (pending-delivery-ids)
                notice (query-row "select kind, sender, text, notice_of::text from messages
                                   where id = $1"
                                  (test-uuid 2))))
        (with-open-store (store name)
          (is (equal *migration-numbers* (recorded-migrations)))
          (is (equal counts (mailbox-counts)))
          (is (equal pending (pending-delivery-ids)))
          (is (equal notice (query-row "select kind, sender, text, notice_of::text from messages
                                        where id = $1"
                                       (test-uuid 2))))
          (is (null (getf (query-row "select rally from messages where id = $1" (test-uuid 2))
                          :rally)))
          ;; The new check holds for the old row: an update makes the database test it again.
          (is (= 1 (pomo:execute "update messages set sent_at = sent_at where id = $1"
                                 (test-uuid 2))))
          (is (null (stored-launch-turn (read-launch *launch-id*))))
          (is (null (getf (query-row "select turn_at from launches where id = $1" *launch-text*)
                          :turn-at)))
          (dolist (table '("rallies" "rally_parties" "stop_attempts"))
            (is (pomo:table-exists-p table) "~A is missing" table))
          (dolist (index '("one_live_rally_per_launch" "one_opener_per_rally"
                           "stop_attempts_by_rally" "messages_by_rally"))
            (is (= 1 (pomo:query "select count(*) from pg_indexes
                                  where schemaname = 'public' and indexname = $1"
                                 index :single))
                "~A is missing" index)))))))

(test an-older-broker-refuses-a-database-at-migration-6 ; EX-1, VT-1
  (with-empty-database (name)
    (with-open-store (store name)
      (is (equal '(1 2 3 4 5 6) (recorded-migrations))))
    (with-temporary-directory (at-0005)
      (apply #'copy-real-migrations at-0005 *migrations-before-0006*)
      (signals newer-database (open-store (connection-arguments name) at-0005)))))

;;; The store's guards

(test the-rallies-checks-refuse-each-their-row ; EX-2
  (with-test-database (store)
    (store-facts store *registered*)
    (is (= 1 (insert-rally)) "the defaults make a valid rally")
    (pomo:execute "delete from rallies")
    (dolist (state '("binding" "open"))
      (insert-rally :state state :holder (and (string= state "open") *launch-text*))
      (pomo:execute "delete from rallies"))
    (refused-by cl-postgres-error:check-violation "rallies_check"
      (insert-rally :referee "doctrine-rv" :reference "RV-042")) ; no worktree
    (refused-by cl-postgres-error:check-violation "rallies_check1"
      (insert-rally :state "binding" :holder *launch-text*))
    (refused-by cl-postgres-error:check-violation "rallies_check1"
      (insert-rally :state "ended" :ended t :end-reason "closed" :holder *launch-text*))
    (dolist (state '("open" "paused" "stalled"))
      (refused-by cl-postgres-error:check-violation "rallies_check1"
        (insert-rally :state state)))
    (refused-by cl-postgres-error:check-violation "rallies_check2"
      (insert-rally :state "ended" :ended t))                    ; no end_reason
    (refused-by cl-postgres-error:check-violation "rallies_check3"
      (insert-rally :state "ended" :ended t :end-reason "refused")) ; no refusal
    (refused-by cl-postgres-error:check-violation "rallies_check4"
      (insert-rally :asked 1 :answered 2))
    (is (zerop (pomo:query "select count(*) from rallies" :single)) "a refused row was kept")))

(test the-party-indexes-refuse-a-second-live-rally-and-a-second-opener ; EX-2, VT-1, RV-042 F-6
  (with-test-database (store)
    (store-facts store *registered* *other-registered* (rally-opened))
    (refused-by cl-postgres-error:unique-violation "one_live_rally_per_launch"
      (store-facts store (rally-opened :rally *next-rally*)))
    (refused-by cl-postgres-error:unique-violation "one_opener_per_rally"
      (pomo:execute "update rally_parties set opener = true where launch = $1"
                    *other-launch-text*))
    (is (= 1 (pomo:query "select count(*) from rallies" :single)) "the second rally was kept")
    (store-facts store (list :rally-ended :rally *rally* :reason :closed :refusal nil :passes 0)
                 (rally-opened :rally *next-rally*))
    (is (= 2 (pomo:query "select count(*) from rallies" :single))
        "an ended rally frees its launches")))

(test the-messages-check-has-a-row-for-each-kind ; EX-1, EX-2, VT-1
  (with-test-database (store)
    (store-facts store *registered* *other-registered* (rally-opened))
    (insert-message (test-uuid 1))
    (insert-message (test-uuid 2) :rally *rally*)            ; rally mail is a message
    (insert-message (test-uuid 3) :kind "turn-notice" :sender :null :rally *rally*)
    (insert-message (test-uuid 4) :kind "rally-notice" :sender :null :rally *rally*)
    (insert-notice (test-uuid 5) (test-uuid 1))                ; a stranded notice, as before
    (dolist (kind '("turn-notice" "rally-notice"))
      (refused-by cl-postgres-error:check-violation "messages_check"
        (insert-message (test-uuid 6) :kind kind :sender :null)) ; no rally
      (refused-by cl-postgres-error:check-violation "messages_check"
        (insert-message (test-uuid 6) :kind kind :rally *rally*)) ; a sender
      (refused-by cl-postgres-error:check-violation "messages_check"
        (insert-message (test-uuid 6) :kind kind :sender :null :text :null :rally *rally*))
      (refused-by cl-postgres-error:check-violation "messages_check"
        (insert-message (test-uuid 6) :kind kind :sender :null :rally *rally*
                                      :notice-of (test-uuid 1))))
    (refused-by cl-postgres-error:check-violation "messages_check"
      (insert-message (test-uuid 6) :kind "stranded-notice" :sender :null :text :null
                                    :notice-of (test-uuid 1) :rally *rally*))
    (refused-by cl-postgres-error:check-violation "messages_check" ; before messages_kind_check
      (insert-message (test-uuid 6) :kind "rally"))
    (is (= 5 (pomo:query "select count(*) from messages" :single)) "a refused row was kept")))

;;; Facts, and the view that reads them back

(test a-binding-open-has-no-holder-and-a-bound-one-starts-its-hold ; EX-4, EX-5, VT-2
  (with-test-database (store)
    (store-facts store *registered* *other-registered*)
    (is (null (read-rally-view *rally*)))
    (is (null (read-launch-rally *launch-text*)))
    (store-facts store (rally-opened))
    (let ((view (read-rally-view *rally*)))
      (is (view-shows-p view :state :binding :holder nil :referee "doctrine-rv"
                             :reference "RV-042" :passes 0 :notice nil :notice-seen-p nil
                             :stop-allowed-since-notice-p nil :asked 0 :answered 0
                             :ask-again-p nil :faults 0 :refusals 0 :nudges 0))
      (is (= 20 (rally-view-round-limit view)))
      (is (null (rally-view-notice-age view)))
      (is (null (rally-view-answered-age view)))
      (is (equal '(("postal.2" "raiser" t) ("postal.3" "responder" nil))
                 (loop for party in (rally-view-parties view)
                       collect (list (rally-party-name party) (rally-party-label party)
                                     (rally-party-opener-p party)))))
      (is (every (lambda (party)
                   (and (null (rally-party-act-age party)) (null (rally-party-turn-age party))
                        (null (rally-party-holder-attempt party))))
                 (rally-view-parties view)))
      (is (equal *rally* (rally-view-id (read-launch-rally *launch-text*))))
      (is (equal *rally* (rally-view-id (read-launch-rally *other-launch-text*)))))
    (store-facts store (list :rally-bound :rally *rally* :holder *other-launch-text*))
    (let ((view (read-launch-rally *launch-text*)))
      (is (view-shows-p view :state :open :holder *other-launch-text* :notice nil))
      (is (recent-age-p (rally-view-notice-age view)) "the hold has no notice, so the bind is N")
      (age-rally *rally* 100)
      (is (recent-age-p (rally-view-notice-age (read-rally-view *rally*)) 100)))))

(test an-open-without-a-referee-starts-open-with-its-holder ; EX-4, EX-5, VT-2
  (with-test-database (store)
    (store-facts store *registered* *other-registered* (open-without-a-referee))
    (let ((view (read-launch-rally *other-launch-text*)))
      (is (view-shows-p view :state :open :holder *launch-text* :referee nil :reference nil
                             :notice nil))
      (is (recent-age-p (rally-view-notice-age view)) "N is the open itself")
      (is (null (rally-party-label (first (rally-view-parties view)))))
      (is (rally-column :hold-started-at)))
    (age-rally *rally* 50)
    (is (recent-age-p (rally-view-notice-age (read-rally-view *rally*)) 50))
    (store-facts store (list :rally-ended :rally *rally* :reason :party-gone :refusal nil
                                          :passes 3))
    (is (null (read-launch-rally *launch-text*)) "an ended rally is no one's live rally")
    (let ((view (read-rally-view *rally*)))
      (is (view-shows-p view :state :ended :holder nil :notice nil :passes 3 :refusals 0
                             :nudges 0 :stop-allowed-since-notice-p nil))
      (is (null (rally-view-notice-age view)))
      (is (= 2 (length (rally-view-parties view)))))
    (is (equal '("party-gone" nil nil)
               (list (rally-column :end-reason) (rally-column :refusal)
                     (rally-column :hold-started-at))))
    (is (equal '(nil nil) (pomo:query "select live from rally_parties order by launch" :column)))
    (is (rally-column :ended-at))))

(test a-turn-notice-is-stored-with-its-wake-and-a-rally-notice-without ; EX-4, VT-2
  (with-test-database (store)
    (store-facts store *registered* *other-registered* (rally-opened)
                 (notice-sent 1 "turn-notice" *launch-text* :wake :waiting)
                 (notice-sent 2 "rally-notice" *other-launch-text*)
                 (list :message-sent :launch *launch-text* :message (test-uuid 3) :kind "message"
                                     :text "rally mail" :quiet t :follows nil
                                     :delivery (test-uuid 13) :recipient *other-launch-text*
                                     :reply-to nil :wake nil :rally *rally*))
    (is (equal `(("message" ,*launch-text* t) ("rally-notice" :null t) ("turn-notice" :null t))
               (pomo:query "select kind, sender, rally = $1::uuid from messages order by kind"
                           *rally*)))
    (is (equal '(("waiting" nil)) (list (wake-state (test-uuid 11)))))
    (is (null (wake-row (test-uuid 12))) "a rally notice is quiet")
    (is (null (wake-row (test-uuid 13))))
    (is (equal (format nil "turn-notice 1: \"né\" ~A" *launch-text*)
               (pomo:query "select text from messages where id = $1" (test-uuid 1) :single)))))

(test the-hold-is-the-notice-its-sight-the-drops-and-resets-at-a-pass ; EX-4, EX-5, VT-2
  (with-test-database (store)
    (store-facts store *registered* *other-registered* (rally-opened)
                 (list :rally-bound :rally *rally* :holder *launch-text*)
                 (notice-sent 1 "turn-notice" *launch-text* :wake :waiting)
                 (list :rally-noticed :rally *rally* :delivery (test-uuid 11)))
    (let ((view (read-rally-view *rally*)))
      (is (view-shows-p view :notice (test-uuid 11) :notice-seen-p nil))
      (is (recent-age-p (rally-view-notice-age view))))
    (store-facts store (list :mail-seen :launch *launch-text* :deliveries (list (test-uuid 11))))
    (is (view-shows-p (read-rally-view *rally*) :notice-seen-p t) "seen by the wake")
    (store-facts store (notice-sent 2 "turn-notice" *launch-text* :wake :waiting)
                 (list :rally-noticed :rally *rally* :delivery (test-uuid 12)))
    (is (view-shows-p (read-rally-view *rally*) :notice (test-uuid 12) :notice-seen-p nil))
    (store-facts store (list :delivery-acknowledged :launch *launch-text*
                                                    :delivery (test-uuid 12)))
    (is (view-shows-p (read-rally-view *rally*) :notice-seen-p t) "acknowledged, wake unseen")
    (is (equal '("waiting" nil) (wake-state (test-uuid 12))))
    (store-facts store (list :rally-nudged :rally *rally* :nudges 1)
                 (list :stop-refused :rally *rally* :refusals 2)
                 (list :stop-allowed :rally *rally*))
    (is (view-shows-p (read-rally-view *rally*) :nudges 1 :refusals 2
                      :stop-allowed-since-notice-p t))
    (store-facts store (notice-sent 3 "turn-notice" *launch-text* :wake :waiting)
                 (list :rally-noticed :rally *rally* :delivery (test-uuid 13)))
    (is (view-shows-p (read-rally-view *rally*) :stop-allowed-since-notice-p nil)
        "a new notice follows the drop")
    (store-facts store (list :turn-passed :rally *rally* :holder *other-launch-text* :passes 1))
    (let ((view (read-rally-view *rally*)))
      (is (view-shows-p view :holder *other-launch-text* :passes 1 :notice nil
                             :notice-seen-p nil :nudges 0 :refusals 0
                             :stop-allowed-since-notice-p nil))
      (is (null (rally-view-notice-age view)))
      (is (rally-column :hold-started-at)))))

(test the-holder-attempt-is-the-oldest-unresolved-of-the-current-hold ; EX-4, EX-5, VT-2
  (with-test-database (store)
    (store-facts store *registered* *other-registered* (open-without-a-referee))
    (flet ((attempt (launch n hold)
             (list :stop-attempted :rally *rally* :launch launch :attempt (test-uuid n)
                                   :hold hold :generation nil))
           (resolve (launch n outcome)
             (list :stop-resolved :launch launch :attempt (test-uuid n) :outcome outcome))
           (holder-attempt (&optional (launch *launch-text*))
             (rally-party-holder-attempt (party-of (read-rally-view *rally*) launch))))
      (is (null (holder-attempt)))
      (store-facts store (attempt *launch-text* 31 0))
      (let ((attempt (holder-attempt)))
        (is (equal (test-uuid 31) (stop-attempt-id attempt)))
        (is (equal '(0 nil nil) (list (stop-attempt-hold attempt) (stop-attempt-generation attempt)
                                      (stop-attempt-outcome attempt))))
        (is (recent-age-p (stop-attempt-age attempt))))
      (store-facts store (attempt *launch-text* 32 0) (attempt *other-launch-text* 33 0))
      (is (equal (test-uuid 31) (stop-attempt-id (holder-attempt)))
          "a pending attempt followed by another is still the first")
      (is (null (holder-attempt *other-launch-text*)) "only the holder has one")
      (age-rally *rally* 30)
      (is (recent-age-p (stop-attempt-age (holder-attempt)) 30))
      (store-facts store (resolve *launch-text* 31 :refused))
      (is (equal (test-uuid 32) (stop-attempt-id (holder-attempt)))
          "the oldest that is still unresolved")
      (store-facts store (resolve *launch-text* 32 :allowed))
      (is (equal (list (test-uuid 32) :allowed)
                 (let ((attempt (holder-attempt)))
                   (list (stop-attempt-id attempt) (stop-attempt-outcome attempt))))
          "all resolved: the latest")
      (store-facts store (list :turn-passed :rally *rally* :holder *other-launch-text* :passes 1))
      (is (null (holder-attempt *other-launch-text*)) "an attempt of an earlier hold is not read")
      (store-facts store (attempt *other-launch-text* 34 1))
      (is (equal (test-uuid 34) (stop-attempt-id (holder-attempt *other-launch-text*))))
      (store-facts store (list :turn-passed :rally *rally* :holder *launch-text* :passes 2))
      (is (null (holder-attempt)))
      (is (null (holder-attempt *other-launch-text*)) "it is no longer the holder's"))))

(test the-referee-pause-and-acts-are-stored-and-read-back ; EX-4, EX-5, VT-2
  (with-test-database (store)
    (store-facts store *registered* *other-registered* (rally-opened)
                 (list :rally-bound :rally *rally* :holder *launch-text*)
                 (list :referee-asked :rally *rally* :generation 3))
    (is (view-shows-p (read-rally-view *rally*) :asked 3 :answered 0 :ask-again-p nil))
    (is (null (rally-view-answered-age (read-rally-view *rally*))))
    (store-facts store (list :referee-again :rally *rally*))
    (is (view-shows-p (read-rally-view *rally*) :ask-again-p t))
    (store-facts store (list :referee-answered :rally *rally* :generation 2))
    (let ((view (read-rally-view *rally*)))
      (is (view-shows-p view :asked 3 :answered 2 :faults 0 :ask-again-p t))
      (is (recent-age-p (rally-view-answered-age view))))
    (store-facts store (list :referee-asked :rally *rally* :generation 4))
    (is (view-shows-p (read-rally-view *rally*) :asked 4 :ask-again-p nil))
    (store-facts store (list :referee-faulted :rally *rally* :generation 3 :code "timeout")
                 (list :referee-faulted :rally *rally* :generation 4 :code "no-answer"))
    (is (view-shows-p (read-rally-view *rally*) :answered 4 :faults 2))
    (is (equal "no-answer" (rally-column :fault)))
    (store-facts store (list :referee-asked :rally *rally* :generation 5)
                 (list :referee-answered :rally *rally* :generation 5))
    (is (view-shows-p (read-rally-view *rally*) :answered 5 :faults 0))
    (is (null (rally-column :fault)))
    (age-rally *rally* 60)
    (is (recent-age-p (rally-view-answered-age (read-rally-view *rally*)) 60))
    (dolist (state '(:stalled :open))
      (store-facts store (list :rally-state-changed :rally *rally* :state state))
      (is (view-shows-p (read-rally-view *rally*) :state state :holder *launch-text*)))
    (store-facts store (notice-sent 1 "rally-notice" *launch-text*)
                 (list :rally-paused :rally *rally* :delivery (test-uuid 11)))
    (is (view-shows-p (read-rally-view *rally*) :state :paused :holder *launch-text*))
    (store-facts store (list :party-acted :rally *rally* :launch *other-launch-text*))
    (let ((view (read-rally-view *rally*)))
      (is (null (rally-party-act-age (party-of view *launch-text*))))
      (is (recent-age-p (rally-party-act-age (party-of view *other-launch-text*)))))
    (age-rally *rally* 40)
    (is (recent-age-p (rally-party-act-age (party-of (read-rally-view *rally*)
                                                     *other-launch-text*))
                      40))
    (store-facts store (list :rally-ended :rally *rally* :reason :refused :refusal :already-over
                                          :passes 0))
    (is (equal '("refused" "already-over") (list (rally-column :end-reason) (rally-column :refusal))))
    (is (view-shows-p (read-rally-view *rally*) :state :ended :holder nil))))

(test a-turn_at-before-the-notice-still-reads-as-not-started-since-it-after-aging ; EX-4, EX-5, VT-2
  (with-test-database (store)
    (flet ((not-started-since-notice-p ()
             (let ((view (read-rally-view *rally*)))
               (> (rally-party-turn-age (party-of view *launch-text*))
                  (rally-view-notice-age view)))))
      (store-facts store *registered* *other-registered*
                   (list :turn-started :launch *launch-text* :turn "t1")
                   (open-without-a-referee))
      (is (not (null (getf (query-row "select turn_at from launches where id = $1" *launch-text*)
                           :turn-at))))
      (is (not-started-since-notice-p))
      (age-rally *rally* 600)
      (is (not-started-since-notice-p) "aging moves the turn start with the notice")
      (is (recent-age-p (rally-party-turn-age (party-of (read-rally-view *rally*) *launch-text*))
                        600))
      (is (null (rally-party-turn-age (party-of (read-rally-view *rally*) *other-launch-text*))))
      (store-facts store (list :turn-started :launch *launch-text* :turn "t2"))
      (is (not (not-started-since-notice-p)) "a turn that started after N")
      (store-facts store (append *run-started* (list :send-cap 25)))
      (is (null (getf (query-row "select turn_at from launches where id = $1" *launch-text*)
                      :turn-at))
          "a new run clears turn_at with turn")
      (is (null (rally-party-turn-age (party-of (read-rally-view *rally*) *launch-text*)))))))

;;; The inbox

(test the-inbox-gives-each-kind-of-entry-its-object ; EX-6, VT-4, RV-042 F-26
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (let* ((alice-text (id-text a))
           (bob-text (id-text b))
           (stranded (get-field (posted alice b "the stranded one") "message"))
           (letter (posted bob a "a letter")))
      (store-facts pomo:*database*
                   (rally-opened :parties (list (list :launch alice-text :opener t :label "raiser")
                                                (list :launch bob-text :opener nil
                                                      :label "responder")))
                   (list :notice-sent :launch nil :message (test-uuid 41) :notice-of stranded
                                      :delivery (test-uuid 51) :recipient alice-text :wake nil)
                   (notice-sent 42 "turn-notice" alice-text :wake :waiting)
                   (notice-sent 43 "rally-notice" alice-text))
      (let ((turn-text (pomo:query "select text from messages where id = $1" (test-uuid 42)
                                   :single))
            (rally-text (pomo:query "select text from messages where id = $1" (test-uuid 43)
                                    :single)))
        (let ((read (read-inbox alice-text 10)))
          (is (= 4 (length read)))
          (is (equal '("rally-notice" "turn-notice")
                     (sort (loop for entry in read
                                 for object = (entry-object entry)
                                 when (gethash "rally" object)
                                   collect (gethash "kind" object))
                           #'string<))
              "read-inbox builds an entry-object with a rally for each rally notice"))
        (is (equal '("waiting" nil) (wake-state (test-uuid 52))))
        (let* ((entries (inbox-entries alice))
               (by-kind (lambda (kind)
                          (find kind entries :key (lambda (entry) (get-field entry "kind"))
                                             :test #'equal))))
          (is (equal '("message" "rally-notice" "stranded-notice" "turn-notice")
                     (sort (mapcar (lambda (entry) (get-field entry "kind")) entries) #'string<)))
          (is (equal (get-field letter "message") (get-field (funcall by-kind "message") "message")))
          (is (equal '("about" "delivery" "kind" "message" "recipient" "recipient_project"
                       "sent_at")
                     (keys-of (funcall by-kind "stranded-notice"))))
          (is (equal stranded (get-field (funcall by-kind "stranded-notice") "about")))
          (loop for (kind text delivery message) in (list (list "turn-notice" turn-text
                                                                (test-uuid 52) (test-uuid 42))
                                                          (list "rally-notice" rally-text
                                                                (test-uuid 53) (test-uuid 43)))
                for entry = (funcall by-kind kind)
                do (is (equal '("delivery" "kind" "message" "rally" "sent_at" "text")
                              (keys-of entry))
                       "~A has no sender" kind)
                   (is (equal (list delivery message *rally* text)
                              (mapcar (lambda (key) (get-field entry key))
                                      '("delivery" "message" "rally" "text"))))
                   (is (sent-at-p (get-field entry "sent_at")))))
        (is (equal '("unneeded" t) (wake-state (test-uuid 52))) "reading marks the wake seen")
        (is (null (wake-row (test-uuid 53))))))))

;;; The socket matrix (SL-008 PHASE-02, RV-045 F-2). Each new request type is sent over the real
;;; launch and human sockets, by each role. Where the role may send it, the answer is the row's
;;; ANSWER: "unknown-type" while the handler has not landed, and PHASE-07 and PHASE-09 switch their
;;; rows to :result. Where it may not, the answer is "wrong-socket" for good. Either way the next
;;; request on the same connection is answered.

(defparameter *matrix-rally* "3f9a21c0-5d4e-4b7a-9c18-e6a0d2b4f813")
(defparameter *matrix-launch-roles* '(:adapter :hook))

(defparameter *rally-matrix*
  `(("rally-open" ("with" "worker@1707900-1797296400") (:adapter :hook) "unknown-type")
    ("rally-close" ("rally" ,*matrix-rally*) (:adapter :hook) "unknown-type")
    ("rally-show" () (:adapter :hook :human) "unknown-type")
    ("stop-check" ("attempt" "a41c7e92-0b3d-4f65-8d1a-7c9e2f5b6a30") (:adapter :hook)
                  "unknown-type")
    ("report-interrupt" ("turn" "0199c201-3d4e-7f50-9a6b-1c2d3e4f5a6b") (:adapter :hook)
                        "unknown-type")
    ("rally-stop" ("rally" ,(subseq *matrix-rally* 0 8)) (:human) "unknown-type"))
  "Each type, valid fields, the roles that may send it and the answer to them: a code, or :RESULT.")

(defun matrix-answered-p (client)
  "Whether the next request on CLIENT's connection is answered, with a result or an error."
  (let ((line (request-line "inbox" '())))
    (equal (line-id line) (get-field (exchange client line) "id"))))

(defun matrix-row-holds-p (client role row)
  "Whether the answer of CLIENT, which has ROLE, to the type of ROW is the one that the row says."
  (destructuring-bind (type fields allowed answer) row
    (let* ((line (request-line type fields))
           (reply (exchange client line))
           (expected (if (member role allowed) answer "wrong-socket")))
      (and (equal (line-id line) (get-field reply "id"))
           (if (eq expected :result)
               (equal "result" (get-field reply "type"))
               (equal expected (code-of reply)))
           (matrix-answered-p client)))))

(test the-rally-socket-matrix-over-the-real-launch-human-and-admin-sockets
  (with-mail (broker directory (adapter id "a"))
    (with-client (hook (socket-path id directory))
      (is (greeted-p hook :role "hook"))
      (with-owner-client (human :human directory)
        (with-owner-client (admin :admin directory)
          (loop for (role client) in `((:adapter ,adapter) (:hook ,hook) (:human ,human)
                                       (:admin ,admin))
                do (dolist (row *rally-matrix*)
                     (is (matrix-row-holds-p client role row)
                         "~A of ~A" (first row) role))))))))

;;; The referee registry (PHASE-06): POSTAL_REFEREE_<NAME> read once at start

(defun registry-error-text (environment)
  "The text of the error that REFEREES signals for ENVIRONMENT, or NIL when it signals none."
  (handler-case (progn (postal-broker/main:referees environment) nil)
    (error (condition) (condition-text condition))))

(test referees-maps-each-POSTAL_REFEREE_-name-one-to-one-and-ignores-blank-values
  (is (equal '(("a-b" . "/x/a-b") ("doctrine-rv" . "/x/rv") ("one" . "/y"))
             (postal-broker/main:referees
              '("POSTAL_REFEREE_ONE= /y " "POSTAL_REFEREE_DOCTRINE_RV=/x/rv" "POSTAL_REFEREE_A_B=/x/a-b"
                "POSTAL_REFEREE_BLANK=" "POSTAL_REFEREE_SPACES=  " "POSTAL_REFEREED=/x" "PATH=/bin"
                "NO-EQUALS")))
      "names are lower case with - for _, in order, values trimmed")
  (is (null (postal-broker/main:referees '("PATH=/bin" "POSTAL_NOTIFY=/x/notify"))))
  (is (null (postal-broker/main:referees '()))))

(test referees-stops-on-a-bad-name-or-a-relative-value-naming-the-variable-RV-042-F-21
  "A bad name or a relative path stops the broker naming the variable (RV-042 F-21)."
  (loop for (environment variable) in '((("POSTAL_REFEREE_foo=/x") "POSTAL_REFEREE_foo")
                                        (("POSTAL_REFEREE_A-B=/x") "POSTAL_REFEREE_A-B")
                                        (("POSTAL_REFEREE__A=/x") "POSTAL_REFEREE__A")
                                        (("POSTAL_REFEREE_=/x") "POSTAL_REFEREE_")
                                        (("POSTAL_REFEREE_OK=/x" "POSTAL_REFEREE_REL=bin/rv")
                                         "POSTAL_REFEREE_REL"))
        for text = (registry-error-text environment)
        do (is (stringp text) "~S is refused" environment)
           (is (search variable (or text "")) "the error names ~A: ~S" variable text)))

(test a-broker-keeps-its-registry-and-referee-limit-with-defaults
  (with-broker (broker directory log)
    (is (null (postal-broker/broker:broker-referees broker)))
    (is (= 10 (postal-broker/broker:broker-referee-limit broker))))
  (with-broker (broker directory log :limits '(:referees (("rv" . "/x/rv")) :referee-limit 0.5
                                               :hello-limit 7))
    (is (equal '(("rv" . "/x/rv")) (postal-broker/broker:broker-referees broker)))
    (is (= 0.5 (postal-broker/broker:broker-referee-limit broker)))
    (is (= 7 (first (limits (server broker)))) "the socket limits still pass")))

(test a-broker-child-with-a-good-registry-starts-and-logs-the-names-RV-045-F-6
  "A broker child with a good registry starts and logs the names (RV-045 F-6)."
  (with-place (directory database)
    (with-broker-process (broker directory database
                          :environment '("POSTAL_REFEREE_DOCTRINE_RV=/bin/true"
                                         "POSTAL_REFEREE_B2=/bin/true" "POSTAL_REFEREE_OFF="))
      (is (search "referees: b2 doctrine-rv" (await-log broker "referees:")))
      (await-log broker "has started")
      (send-signal broker)
      (is (eql 0 (await-exit broker))))))

(test a-broker-child-with-a-bad-registry-refuses-to-start-naming-the-variable-RV-045-F-6
  "A broker child with POSTAL_REFEREE_foo or a relative path refuses to start (RV-045 F-6)."
  (with-place (directory database)
    (loop for (variable value) in '(("POSTAL_REFEREE_foo" "/bin/true")
                                    ("POSTAL_REFEREE_RV" "bin/true"))
          do (with-broker-process (broker directory database
                                   :environment (list (format nil "~A=~A" variable value)))
               (is (eql 1 (await-exit broker)))
               (let ((lines (loop for line = (read-line (sb-ext:process-error broker) nil)
                                  while line collect line)))
                 (is (some (lambda (line) (search variable line)) lines)
                     "the log names ~A: ~S" variable lines)
                 (is (notany (lambda (line) (search "has started" line)) lines)))))))

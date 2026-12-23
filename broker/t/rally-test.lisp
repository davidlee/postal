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
;;; ANSWER: :RESULT, since every handler has landed. Where it may
;;; not, the answer is "wrong-socket" for good. Either way the next request on the same connection is
;;; answered. The fields of a row may be a function of the caller's peer, a launch that it may open a
;;; rally with, and of the rally that its own earlier rally-open opened.

(defparameter *matrix-rally* "3f9a21c0-5d4e-4b7a-9c18-e6a0d2b4f813")

(defparameter *rally-matrix*
  `(("rally-open" ,(lambda (peer rally) (declare (ignore rally)) (list "with" peer))
                  (:adapter :hook) :result)
    ("rally-close" ,(lambda (peer rally) (declare (ignore peer))
                      (list "rally" (or rally *matrix-rally*)))
                   (:adapter :hook) :result)
    ("rally-show" ,(lambda (peer rally) (declare (ignore peer))
                    (and rally (list "rally" rally)))
                  (:adapter :hook :human) :result)
    ("stop-check" ("attempt" "a41c7e92-0b3d-4f65-8d1a-7c9e2f5b6a30") (:adapter :hook) :result)
    ("report-interrupt" ("turn" "0199c201-3d4e-7f50-9a6b-1c2d3e4f5a6b") (:adapter :hook) :result)
    ("rally-stop" ,(lambda (peer rally) (declare (ignore peer))
                    (list "rally" (subseq (or rally *matrix-rally*) 0 8)))
                 (:human) :result))
  "Each type, valid fields (or a function of the peer and the opened rally that gives them), the roles
that may send it and the answer to them: a code, or :RESULT.")

(defun matrix-answered-p (client)
  "Whether the next request on CLIENT's connection is answered, with a result or an error."
  (let ((line (request-line "inbox" '())))
    (equal (line-id line) (get-field (exchange client line) "id"))))

(defun matrix-reply (client role row peer rally)
  "The reply of CLIENT, which has ROLE, to the type of ROW, and whether it is the one that the row says
and the next request is answered."
  (destructuring-bind (type fields allowed answer) row
    (let* ((line (request-line type (if (functionp fields) (funcall fields peer rally) fields)))
           (reply (exchange client line))
           (expected (if (member role allowed) answer "wrong-socket")))
      (values reply
              (and (equal (line-id line) (get-field reply "id"))
                   (if (eq expected :result)
                       (equal "result" (get-field reply "type"))
                       (equal expected (code-of reply)))
                   (matrix-answered-p client))))))

(test the-rally-socket-matrix-over-the-real-launch-human-and-admin-sockets
  (with-mail (broker directory (adapter a "a") (adapter-peer b "b") (hooked c "c")
                     (hook-peer d "d"))
    (with-client (hook (socket-path c directory))
      (is (greeted-p hook :role "hook"))
      (with-owner-client (human :human directory)
        (with-owner-client (admin :admin directory)
          (loop for (role client peer) in `((:adapter ,adapter ,(id-text b)) (:hook ,hook ,(id-text d))
                                            (:human ,human ,(id-text b)) (:admin ,admin ,(id-text b)))
                ;; The human stops a live rally of a party that opened it.
                for rally = (and (eq role :human)
                                 (rally-of (ask adapter "rally-open" "with" (id-text b))))
                do (dolist (row *rally-matrix*)
                     (multiple-value-bind (reply holds-p) (matrix-reply client role row peer rally)
                       (is (not (null holds-p)) "~A of ~A: ~A" (first row) role (plain reply))
                       (when (and (equal "rally-open" (first row)) (member role '(:adapter :hook)))
                         (setf rally (get-field (value-of reply) "rally")))))))))))

;;; Rally requests and rally mail over real sockets, with the stored facts and the examples under
;;; protocol/examples/ (SL-008 PHASE-07, RV-045 F-25): an answer has the fields and the value types of
;;; its example.

(defun answer-shape (json)
  "The fields of JSON and the type of each value, an object as its sorted (key . shape)."
  (typecase json
    (hash-table (sort (loop for key being the hash-keys of json using (hash-value value)
                            collect (cons key (answer-shape value)))
                      #'string< :key #'car))
    (string :string)
    (vector (cons :array (map 'list #'answer-shape json)))
    (number :number)
    (null :boolean)
    (symbol (if (eq json t) :boolean :null))))

(defun example-answer (name)
  "The JSON of protocol/examples/valid-answers/NAME.json, which the client's tests read too."
  (com.inuoe.jzon:parse
   (postal-broker/core/tests::example-octets (format nil "valid-answers/~A.json" name))))

(defun like-example-p (answer name)
  "Whether ANSWER has the fields and value types of the example NAME (RV-045 F-25)."
  (let ((expected (answer-shape (example-answer name)))
        (actual (answer-shape answer)))
    (or (equal expected actual)
        (progn (format t "~&~A: ~S~% differs from the answer: ~S~%" name expected actual) nil))))

(defun entry-of-kind (answer kind)
  "The inbox entry of KIND in the answer ANSWER, or NIL."
  (find kind (items-of (get-field (value-of answer) "deliveries"))
        :key (lambda (entry) (get-field entry "kind")) :test #'equal))

(defun example-entry (kind)
  "The entry of KIND in the example inbox with both notices."
  (entry-of-kind (example-answer "result-of-inbox-with-rally-notices") kind))

(defun rally-wakes ()
  "The recipient and the kind of the message of each wake row, oldest first."
  (pomo:query "select d.recipient, m.kind from wakes w
               join deliveries d on d.id = w.delivery join messages m on m.id = d.message
               order by m.sent_at, d.id"))

(defun rally-of (answer)
  "The ID of the rally that the result ANSWER names."
  (get-field (value-of answer) "rally"))

(defun rally-turn (answer)
  "The `turn` of the rally member of the result ANSWER, and its other fields in order."
  (let ((rally (get-field (value-of answer) "rally")))
    (and rally (list (get-field rally "turn") (get-field rally "reason") (get-field rally "woken")))))

(defun message-column (text column)
  "COLUMN of the message with TEXT."
  (pomo:query (format nil "select ~A from messages where text = $1" column) text :single))

(defun delivery-wake (text)
  "The status of the wake of the delivery of the message with TEXT, NIL when it has none."
  (pomo:query "select w.status from wakes w join deliveries d on d.id = w.delivery
               join messages m on m.id = d.message where m.text = $1"
              text :single))

(defun line-and-answer (client type &rest fields)
  "A request line of TYPE with FIELDS, and the answer of CLIENT to it."
  (let ((line (request-line type fields)))
    (values line (exchange client line))))

(test a-rally-without-a-referee-opens-passes-and-ends-over-the-sockets-RV-042-F-20
  "rally-open, rally mail with each turn value and rally-close, over real sockets (RV-042 F-20)."
  (with-mail (broker directory (alice a "alice") (bob b "bob") (carol c "carol"))
    (multiple-value-bind (open-line opened) (line-and-answer alice "rally-open" "with" (id-text b)
                                                              "limit" 1)
      (let ((rally (rally-of opened)))
        (is (like-example-p opened "result-of-rally-open"))
        (is (equal "open" (get-field (value-of opened) "state")))
        (is (view-shows-p (read-rally-view rally) :state :open :holder (id-text a) :referee nil
                                                  :round-limit 1 :passes 0))
        (is (zerop (pomo:query "select count(*) from messages" :single)) "no first notice")
        ;; Retrying a request replays its result, and its ID with other content is a conflict.
        (is (equal (plain opened) (plain (exchange alice open-line))))
        (is (= 1 (pomo:query "select count(*) from rallies" :single)))
        (is (refusal-p (exchange alice (json-line (list "type" "rally-open" "id" (line-id open-line)
                                                        "with" (id-text c))))
                       "request-conflict" (line-id open-line)))
        (is (equal "rally-busy" (code-of (ask carol "rally-open" "with" (id-text a))))
            "a launch of a live rally is busy")
        ;; The holder's first message passes the turn and wakes the other party, and nothing else.
        (let ((passed (ask alice "send" "to" (id-text b) "text" "first")))
          (is (like-example-p passed "result-of-send-in-a-rally-passed"))
          (is (equal (list "passed" nil "bob") (rally-turn passed)))
          (is (equal rally (get-field (get-field (value-of passed) "rally") "id")))
          (is (equal "quiet" (get-field (value-of passed) "wake")))
          (is (equal `((,(id-text b) "turn-notice")) (rally-wakes))
              "the one wake is the turn notice of the woken party")
          (is (null (delivery-wake "first")) "rally mail never wakes")
          (is (equal rally (message-column "first" "rally::text")))
          (is (view-shows-p (read-rally-view rally) :holder (id-text b) :passes 1)))
        ;; Not the holder: unchanged.
        (let ((unchanged (ask alice "send" "to" (id-text b) "text" "second")))
          (is (like-example-p unchanged "result-of-send-in-a-rally-unchanged"))
          (is (equal '("unchanged" nil nil) (rally-turn unchanged)))
          (is (equal `((,(id-text b) "turn-notice")) (rally-wakes)) "no wake")
          (is (view-shows-p (read-rally-view rally) :holder (id-text b) :passes 1)))
        ;; The turn notice reads as an inbox entry, and reading marks its wake seen.
        (let ((inbox (ask bob "inbox")))
          (is (equalp (answer-shape (example-entry "turn-notice"))
                      (answer-shape (entry-of-kind inbox "turn-notice"))))
          (is (second (pomo:query "select w.status, w.seen_at is not null from wakes w"
                                  :row))))
        ;; The final pass of the last round ends the rally, with no wake and no turn notice.
        (let ((ended (ask bob "send" "to" (id-text a) "text" "final")))
          (is (like-example-p ended "result-of-send-in-a-rally-ended"))
          (is (equal '("ended" "limit" nil) (rally-turn ended)))
          (is (equal `((,(id-text b) "turn-notice")) (rally-wakes))
              "a final-pass send stores no wake row")
          (is (null (delivery-wake "final")))
          (is (view-shows-p (read-rally-view rally) :state :ended :holder nil :passes 2))
          (is (equal "limit" (pomo:query "select end_reason from rallies where id = $1" rally
                                         :single)))
          (is (equalp (answer-shape (example-entry "rally-notice"))
                      (answer-shape (entry-of-kind (ask alice "inbox") "rally-notice")))))
        ;; Afterwards mail is ordinary again.
        (let ((after (ask alice "send" "to" (id-text b) "text" "after")))
          (is (like-example-p after "result-of-send"))
          (is (equal "waiting" (get-field (value-of after) "wake")))
          (is (equal "waiting" (delivery-wake "after"))))
        ;; A close of an ended rally by a party, and by none (RV-042 F-24's codes).
        (let ((ended (ask alice "rally-close" "rally" rally)))
          (is (refusal-p ended "rally-ended" (get-field ended "id")))
          (is (like-example-p ended "error-rally-ended")))
        (let ((none (ask carol "rally-close" "rally" rally)))
          (is (refusal-p none "no-such-rally" (get-field none "id")))
          (is (like-example-p none "error-no-such-rally")))))))

(test rally-hooks-pause-and-close-over-the-sockets
  "stop-check, report-interrupt, reply and rally-close with a text, over real sockets: protocol/examples
and the stored facts."
  (with-mail (broker directory (alice a "alice") (bob b "bob") (carol c "carol"))
    (with-client (hook (socket-path b directory))
      (is (greeted-p hook :role "hook"))
      (let* ((rally (rally-of (ask alice "rally-open" "with" (id-text b))))
             (letter (posted alice b "round one"))
             (attempt (next-request-id))
             (turn-notice (pomo:query "select d.id from deliveries d join messages m
                                       on m.id = d.message where m.kind = 'turn-notice'" :single)))
        (is (equal `((,(id-text b) "turn-notice")) (rally-wakes)))
        (is (accepted-p bob (turn-line "conversation" "t1")))
        ;; The holder's first stop is refused, and so is its next poll of the same attempt.
        (loop repeat 2
              do (let ((held (ask hook "stop-check" "attempt" attempt)))
                   (is (like-example-p held "result-of-stop-check-hold"))
                   (is (eq t (get-field (value-of held) "hold")))
                   (is (eq nil (get-field (value-of held) "pending")))
                   (is (equal rally (get-field (value-of held) "rally")))))
        (is (equal '("refused") (pomo:query "select outcome from stop_attempts where id = $1" attempt
                                            :column)))
        (is (view-shows-p (read-rally-view rally) :refusals 1))
        ;; An interrupt pauses the rally and stands the notice's wake down; the notice stays unread.
        (let ((paused (ask hook "report-interrupt" "turn" "t1")))
          (is (like-example-p paused "result-of-report-interrupt"))
          (is (equal "paused" (get-field (value-of paused) "state")))
          (is (view-shows-p (read-rally-view rally) :state :paused))
          (is (equal "unneeded" (pomo:query "select status from wakes where delivery = $1"
                                            turn-notice :single)))
          (is (zerop (pomo:query "select count(*) from acknowledgements where delivery = $1"
                                 turn-notice :single))))
        ;; A new turn of the holder resumes it.
        (is (accepted-p bob (turn-line "conversation" "t2")))
        (is (view-shows-p (read-rally-view rally) :state :open))
        ;; Not the holder: the stop is allowed at once, and the answer still names the rally.
        (let ((allowed (ask alice "stop-check" "attempt" (next-request-id))))
          (is (like-example-p allowed "result-of-stop-check-allowed-in-a-rally"))
          (is (eq nil (get-field (value-of allowed) "hold"))))
        ;; No rally: nothing stored, an answer without the rally.
        (let ((before (pomo:query "select count(*) from stop_attempts" :single))
              (outside (ask carol "stop-check" "attempt" (next-request-id))))
          (is (like-example-p outside "result-of-stop-check-allowed"))
          (is (like-example-p (ask carol "report-interrupt" "turn" "t1")
                              "result-of-report-interrupt-outside-a-rally"))
          (is (= before (pomo:query "select count(*) from stop_attempts" :single))))
        ;; A reply of the holder passes the turn, as a send does. An old attempt is then expired.
        (let ((replied (ask bob "reply" "delivery" (get-field letter "delivery") "text" "round two")))
          (is (equal "passed" (first (rally-turn replied))))
          (is (equal "alice" (third (rally-turn replied))))
          (is (equal `((,(id-text b) "turn-notice") (,(id-text a) "turn-notice")) (rally-wakes)))
          (is (null (delivery-wake "round two"))))
        (is (like-example-p (ask hook "stop-check" "attempt" attempt)
                            "result-of-stop-check-expired"))
        ;; A close with a text sends it quietly, and ends the rally in the same change.
        (multiple-value-bind (line closed) (line-and-answer alice "rally-close" "rally" rally
                                                            "text" "wrap up")
          (is (like-example-p closed "result-of-rally-close-with-text"))
          (is (equal "closed" (get-field (value-of closed) "reason")))
          (is (equal (get-field (value-of closed) "message") (message-column "wrap up" "id::text")))
          (is (equal rally (message-column "wrap up" "rally::text")))
          (is (eq t (message-column "wrap up" "quiet")))
          (is (null (delivery-wake "wrap up")))
          (is (view-shows-p (read-rally-view rally) :state :ended))
          (is (equal "closed" (pomo:query "select end_reason from rallies where id = $1" rally
                                          :single)))
          (is (equal "unneeded" (pomo:query "select w.status from wakes w join deliveries d
                                             on d.id = w.delivery where d.recipient = $1"
                                            (id-text a) :single))
              "the end stands the pending turn notice's wake down")
          (is (equal (plain closed) (plain (exchange alice line))) "a replay gives its result")
          (is (equal "rally-ended" (code-of (ask alice "rally-close" "rally" rally)))))
        ;; An attempt of an ended rally is not held.
        (let ((late (ask hook "stop-check" "attempt" attempt)))
          (is (like-example-p late "result-of-stop-check-allowed"))
          (is (eq nil (get-field (value-of late) "hold"))))))))

(defun rally-state-and-reason (rally)
  "The state and the end reason of RALLY, as text."
  (pomo:query "select state, end_reason from rallies where id = $1" rally :row))

(test a-new-run-of-a-party-ends-the-rally-through-the-check-and-through-a-hello-RV-042-F-13
  "A new run of a party, found by the check and named by a hello, ends the rally party-gone."
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (let ((first (rally-of (ask alice "rally-open" "with" (id-text b)))))
      (register directory "alice" :run *new-run*)
      (check-launches broker)
      (is (equal '("ended" "party-gone") (rally-state-and-reason first)))
      (is (entry-of-kind (ask bob "inbox") "rally-notice") "the other party reads the end")
      (is (null (entry-of-kind (ask alice "inbox") "rally-notice")) "not the one that restarted"))
    (let ((second (rally-of (ask bob "rally-open" "with" (id-text a)))))
      (register directory "bob" :run "33333333-3333-4333-8333-333333333333")
      (with-client (restarted (socket-path b directory))
        (is (greeted-p restarted :run "33333333-3333-4333-8333-333333333333")))
      (is (equal '("ended" "party-gone") (rally-state-and-reason second))))))

(defun stored-attempts (attempt)
  "The (launch rally outcome) of each stored stop attempt with the ID ATTEMPT, by launch."
  (pomo:query "select launch, rally::text, outcome from stop_attempts where id = $1 order by launch"
              attempt))

(defun rally-end-notices (client)
  "Whether CLIENT's inbox holds a rally notice shaped as its example, the notice of an end."
  (let ((entry (entry-of-kind (ask client "inbox") "rally-notice")))
    (and entry (equalp (answer-shape (example-entry "rally-notice")) (answer-shape entry)))))

(test the-human-stops-a-rally-of-any-pair-by-prefix-or-uuid-and-settles-the-holders-notice-RV-044-F-1
  "RV-044 F-1: rally-stop on the human socket: a prefix or a UUID names the rally; the end notices and the
holder's waiting notice are settled in the same change (EX-1, EX-7, EX-5)."
  (with-mail (broker directory (alice a "alice") (bob b "bob") (carol c "carol") (dave d "dave"))
    (with-owner-client (human :human directory)
      (let ((first (rally-of (ask alice "rally-open" "with" (id-text b))))
            (second (rally-of (ask carol "rally-open" "with" (id-text d)))))
        (posted alice b "your turn")
        (is (equal "waiting" (pomo:query "select w.status from wakes w join deliveries d
                                          on d.id = w.delivery where d.recipient = $1"
                                         (id-text b) :single))
            "the holder's turn notice waits for a wake")
        ;; A prefix of a rally of a pair that is not the human's own.
        (multiple-value-bind (line stopped) (line-and-answer human "rally-stop" "rally"
                                                              (subseq first 0 8))
          (is (like-example-p stopped "result-of-rally-stop"))
          (is (equal first (get-field (value-of stopped) "rally")))
          (is (equal "stopped" (get-field (value-of stopped) "reason")))
          (is (equal '("ended" "stopped") (rally-state-and-reason first)))
          (is (equal "unneeded" (pomo:query "select w.status from wakes w join deliveries d
                                             on d.id = w.delivery where d.recipient = $1"
                                            (id-text b) :single))
              "the holder's waiting notice is unneeded, never woken")
          (is (and (rally-end-notices alice) (rally-end-notices bob)) "both parties read the end")
          (is (equal (plain stopped) (plain (exchange human line))) "a replay gives its result"))
        (is (equal "rally-ended" (code-of (ask human "rally-stop" "rally" (subseq first 0 8)))))
        (is (equal "no-such-rally" (code-of (ask human "rally-stop" "rally" "00000000"))))
        (is (view-shows-p (read-rally-view second) :state :open) "the other pair's rally stays")
        ;; A whole UUID.
        (is (equal "stopped" (get-field (value-of (ask human "rally-stop" "rally" second))
                                        "reason")))
        (is (equal '("ended" "stopped") (rally-state-and-reason second)))))))

(test retiring-a-holder-or-a-non-holder-ends-the-rally-party-gone-in-the-same-change-RV-042-F-13
  "RV-042 F-13: a retirement found by the check ends the rally of the launch in the change that retires it, whether
it held the turn or not, and the survivor reads the end (EX-4)."
  (with-broker (broker directory log)
    (with-ending-launches (broker directory end (a "alice") (b "bob") (c "carol") (d "dave"))
      (with-greeted (directory (alice a) (bob b) (carol c) (dave d))
        (let ((held (rally-of (ask alice "rally-open" "with" (id-text b))))   ; alice holds
              (waited (rally-of (ask dave "rally-open" "with" (id-text c))))) ; carol does not
          (flet ((ended-with-retirement-p (rally launch)
                   (pomo:query "select r.ended_at = l.retired_at from rallies r, launches l
                                where r.id = $1 and l.id = $2"
                               rally (id-text launch) :single)))
            (retire broker end a)
            (is (equal '("ended" "party-gone") (rally-state-and-reason held)))
            (is (ended-with-retirement-p held a) "one change: the end is stamped with the retirement")
            (is (rally-end-notices bob) "the survivor reads the end")
            (retire broker end c)
            (is (equal '("ended" "party-gone") (rally-state-and-reason waited)))
            (is (ended-with-retirement-p waited c))
            (is (rally-end-notices dave))))))))

(test a-new-run-of-a-holder-by-hello-or-of-a-non-holder-by-check-ends-the-rally-RV-042-F-13
  "RV-042 F-13, the other halves of the new-run cases: the holder's hello, and the non-holder's check (EX-4)."
  (with-mail (broker directory (alice a "alice") (bob b "bob") (carol c "carol") (dave d "dave"))
    (let ((first (rally-of (ask alice "rally-open" "with" (id-text b))))     ; alice holds
          (second (rally-of (ask carol "rally-open" "with" (id-text d)))))   ; carol holds
      (register directory "bob" :run *new-run*)
      (check-launches broker)
      (is (equal '("ended" "party-gone") (rally-state-and-reason first)))
      (is (rally-end-notices alice) "the holder reads the end")
      (register directory "carol" :run "33333333-3333-4333-8333-333333333333")
      (with-client (restarted (socket-path c directory))
        (is (greeted-p restarted :run "33333333-3333-4333-8333-333333333333")))
      (is (equal '("ended" "party-gone") (rally-state-and-reason second)))
      (is (rally-end-notices dave)))))

(test attempts-closes-and-old-ids-over-the-store-RV-042-F-16-F-18-F-24
  "One scenario over the store: the same attempt ID of both parties is two rows (RV-042 F-16), a close
replays after the rally ended and after another opened, and a fresh close of the old one is rally-ended
(RV-042 F-24), an old attempt ID is expired or not held and never re-armed, and a stop-check of an old
run stores nothing (RV-042 F-18) (EX-5)."
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (with-client (hook-a (socket-path a directory))
      (is (greeted-p hook-a :role "hook"))
      (with-client (hook-b (socket-path b directory))
        (is (greeted-p hook-b :role "hook"))
        (let* ((first (rally-of (ask alice "rally-open" "with" (id-text b))))
               (attempt (next-request-id))
               (stored `((,(id-text a) ,first "refused") (,(id-text b) ,first "allowed"))))
          (is (accepted-p bob (turn-line "conversation" "t1")))
          (is (eq nil (get-field (value-of (ask hook-b "stop-check" "attempt" attempt)) "hold")))
          (is (eq t (get-field (value-of (ask hook-a "stop-check" "attempt" attempt)) "hold")))
          (is (equal stored (stored-attempts attempt)) "one attempt ID, two rows (F-16)")
          ;; After a pass the old attempt is expired, and stays as it was.
          (posted alice b "pass")
          (is (like-example-p (ask hook-a "stop-check" "attempt" attempt)
                              "result-of-stop-check-expired"))
          (is (equal stored (stored-attempts attempt)) "never re-armed after a pass")
          ;; Close with a text, replay, then a new rally.
          (multiple-value-bind (line closed) (line-and-answer alice "rally-close" "rally" first
                                                              "text" "done")
            (is (equal (plain closed) (plain (exchange alice line))))
            (is (eq nil (get-field (value-of (ask hook-a "stop-check" "attempt" attempt)) "hold"))
                "an old attempt of an ended rally is not held")
            (let ((second (rally-of (ask bob "rally-open" "with" (id-text a)))))
              (is (not (equal first second)))
              (is (equal (plain closed) (plain (exchange alice line)))
                  "a replay after another rally opened gives the first result (F-24)")
              (let ((fresh (ask alice "rally-close" "rally" first)))
                (is (refusal-p fresh "rally-ended" (get-field fresh "id"))
                    "a fresh close of the old rally while another is live"))
              (is (view-shows-p (read-rally-view second) :state :open) "the live rally stays")
              (is (eq nil (get-field (value-of (ask hook-a "stop-check" "attempt" attempt)) "hold"))
                  "an old attempt is not held in another rally")
              (is (equal stored (stored-attempts attempt)) "never re-armed in another rally")
              ;; A stop-check of an old run stores nothing, though the launch's current run is in
              ;; a live rally of its own (RV-042 F-18).
              (register directory "alice" :run *new-run*)
              (check-launches broker)
              (is (equal '("ended" "party-gone") (rally-state-and-reason second)))
              (with-client (current (socket-path a directory))
                (is (greeted-p current :run *new-run*))
                (let ((third (rally-of (ask current "rally-open" "with" (id-text b))))
                      (rows (pomo:query "select count(*) from stop_attempts" :single)))
                  (is (view-shows-p (read-rally-view third) :state :open))
                  (is (eq nil (get-field (value-of (ask hook-a "stop-check" "attempt"
                                                        (next-request-id)))
                                         "hold")))
                  (is (= rows (pomo:query "select count(*) from stop_attempts" :single)))
                  (is (zerop (pomo:query "select count(*) from stop_attempts where rally = $1"
                                         third :single))))))))))))

(test an-ambiguous-rally-prefix-is-refused-with-its-candidates-DEC-039
  "A rally-stop whose prefix begins more than one rally answers ambiguous-id naming them, and ends
none."
  (with-mail (broker directory (alice a "alice"))
    (with-owner-client (human :human directory)
      (let ((one "aaaaaaaa-0000-4000-8000-000000000001")
            (two "aaaaaaaa-0000-4000-8000-000000000002"))
        (insert-rally :id one)
        (insert-rally :id two)
        (let ((refused (ask human "rally-stop" "rally" "aaaaaaaa")))
          (is (refusal-p refused "ambiguous-id" (get-field refused "id")))
          (is (and (search one (get-field refused "message"))
                   (search two (get-field refused "message")))
              "the message names each candidate"))
        (is (equal '("binding" "binding")
                   (pomo:query "select state from rallies order by id" :column)))
        (is (equal "no-such-rally" (code-of (ask human "rally-stop" "rally" "aaaaaaab"))))))))

;;; rally-show (SL-008 PHASE-09, EX-1)

(defun synthetic-rally-view (n)
  "A live rally view with the ID number N, a party that has a turn start and one that has none."
  (flet ((party (name opener-p label turn-age)
           (make-rally-party :launch (format nil "~A@1707990-1797296500" name) :name name
                             :opener-p opener-p :label label :turn-age turn-age)))
    (make-rally-view :id (test-uuid n) :state :open :referee "doctrine-rv" :reference "RV-042"
                     :round-limit 20 :passes 7 :holder "postal.15@1707990-1797296500"
                     :opened-at "2026-12-20T09:15:00.123Z"
                     :parties (list (party "postal.15" t "responder" 42.7d0)
                                    (party "postal.17" nil "raiser" nil)))))

(defun shown-rallies (reads &key (caller "human") rally)
  "The JSON value of the rally-show answer of CALLER to a request for RALLY over READS, and the
bytes of its line."
  (let* ((answer (postal-broker/core/views:rally-show-answer
                  (postal-broker/core/protocol:make-rally-show *matrix-rally* rally) caller reads))
         (line (postal-broker/core/protocol:message-line answer)))
    (values (value-of (com.inuoe.jzon:parse
                       (sb-ext:octets-to-string line :external-format :utf-8)))
            (length line))))

(test the-human-list-of-rally-show-is-fitted-under-the-answer-bound-with-more-RV-042-F-33
  "RV-042 F-33: rally-show for the human lists the oldest live rallies first, as many as fit the 960 KiB
answer bound, and sets `more` when it left some out. since_turn is the whole seconds since a party's
turn start, or null; round is floor(passes / 2) + 1."
  (let ((views (loop for n from 1 to 3000 collect (synthetic-rally-view n))))
    (multiple-value-bind (value bytes)
        (shown-rallies (postal-broker/core/views:make-rally-show-reads :views views))
      (let ((shown (items-of (get-field value "rallies"))))
        (is (<= bytes (* 960 1024)) "the line fits the bound")
        (is (< 1000 (length shown) 3000) "some were left out, many shown: ~D" (length shown))
        (is (eq t (get-field value "more")))
        (is (equal (loop for n from 1 to (length shown) collect (test-uuid n))
                   (mapcar (lambda (rally) (get-field rally "id")) shown))
            "oldest first, a prefix of the list")
        (let ((rally (first shown)))
          (is (equal '("end_reason" "fault" "holder" "id" "limit" "nudges" "opened_at" "parties"
                       "referee" "reference" "refusals" "round" "state")
                     (keys-of rally)))
          (is (equal '(null null) (list (get-field rally "fault") (get-field rally "end_reason"))))
          (is (= 4 (get-field rally "round")))
          (is (equal '(42 null)
                     (mapcar (lambda (party) (get-field party "since_turn"))
                             (items-of (get-field rally "parties"))))
              "since_turn is whole seconds, or null"))))
    (let ((value (shown-rallies (postal-broker/core/views:make-rally-show-reads
                                 :views (subseq views 0 2)))))
      (is (eq nil (get-field value "more")))
      (is (= 2 (length (items-of (get-field value "rallies"))))))
    (let ((reads (postal-broker/core/views:make-rally-show-reads :views (subseq views 0 2))))
      (let ((value (shown-rallies reads :caller (rally-party-launch
                                                 (first (rally-view-parties (first views)))))))
        (is (null (nth-value 1 (gethash "more" value))) "a launch's answer has no `more`")
        (is (= 2 (length (items-of (get-field value "rallies"))))))
      (is (null (items-of (get-field (shown-rallies reads :caller "other.1@1-2") "rallies")))
          "a launch sees only the rallies it is a party to"))))

(defun show-ids (client &rest fields)
  "The IDs of the rallies that CLIENT's rally-show with FIELDS lists, in order."
  (mapcar (lambda (rally) (get-field rally "id"))
          (items-of (get-field (value-of (apply #'ask client "rally-show" fields)) "rallies"))))

(defun give-a-referee (rally)
  "Make RALLY one with a referee and labels, like the rally of the examples."
  (pomo:execute "update rallies set referee = 'doctrine-rv', reference = 'RV-042', worktree = '/tmp/wt'
                 where id = $1" rally)
  (pomo:execute "update rally_parties set label = case when opener then 'responder' else 'raiser' end
                 where rally = $1" rally))

(test rally-show-gives-each-socket-only-what-it-may-see-in-the-shape-of-its-examples-RV-045-F-25
  "rally-show on a launch socket lists only the caller's live rally, and with `rally` an ended one it
was a party to; the human socket lists every live rally, oldest first, or names one by UUID or prefix,
ended or not. The answers have the fields and value types of their shared examples (RV-045 F-2, F-25)."
  (with-mail (broker directory (alice a "alice") (bob b "bob") (carol c "carol") (dave d "dave"))
    (with-owner-client (human :human directory)
      (let ((first (rally-of (ask alice "rally-open" "with" (id-text b))))
            (second (rally-of (ask carol "rally-open" "with" (id-text d)))))
        (give-a-referee first)
        (age-rally second 100)
        (pomo:execute "update launches set turn_at = now() - interval '42 seconds' where id = $1"
                      (id-text a))
        (let* ((shown (ask alice "rally-show"))
               (rally (first (items-of (get-field (value-of shown) "rallies")))))
          (is (like-example-p shown "result-of-rally-show"))
          (is (equal first (get-field rally "id")))
          (is (null (nth-value 1 (gethash "more" (value-of shown)))))
          (is (equal '("open" 1 20) (list (get-field rally "state") (get-field rally "round")
                                          (get-field rally "limit"))))
          (let ((since (mapcar (lambda (party) (get-field party "since_turn"))
                               (items-of (get-field rally "parties")))))
            (is (<= 42 (first since) 50) "since_turn of the party that started a turn")
            (is (eq 'null (second since)) "and of the one that has not")))
        (is (equal (list first) (show-ids alice "rally" first)))
        (is (equal (list first) (show-ids bob)))
        (is (equal (list second) (show-ids carol)))
        (is (equal "no-such-rally" (code-of (ask bob "rally-show" "rally" second)))
            "another pair's rally")
        (is (equal "no-such-rally" (code-of (ask alice "rally-show" "rally" *matrix-rally*)))
            "no rally")
        (is (equal (list second first) (show-ids human)) "every live rally, oldest first")
        (is (eq nil (get-field (value-of (ask human "rally-show")) "more")))
        (is (equal (list first) (show-ids human "rally" (subseq first 0 8))) "a prefix")
        (insert-rally :id "aaaaaaaa-0000-4000-8000-000000000001")
        (insert-rally :id "aaaaaaaa-0000-4000-8000-000000000002")
        (is (equal "ambiguous-id" (code-of (ask human "rally-show" "rally" "aaaaaaaa"))))
        (is (equal "no-such-rally" (code-of (ask human "rally-show" "rally" "aaaaaaab"))))
        (is (value-of (ask alice "rally-close" "rally" first)))
        (is (null (show-ids alice)) "an ended rally is no one's live rally")
        (let ((ended (ask alice "rally-show" "rally" first)))
          (is (like-example-p ended "result-of-rally-show-of-an-ended-rally"))
          (is (equal '("ended" "closed")
                     (let ((rally (first (items-of (get-field (value-of ended) "rallies")))))
                       (list (get-field rally "state") (get-field rally "end_reason"))))))
        (is (equal "no-such-rally" (code-of (ask carol "rally-show" "rally" first)))
            "an ended rally of another pair")
        (is (equal (list second) (show-ids human)))
        (is (equal (list first) (show-ids human "rally" (subseq first 0 8))) "an ended one by prefix")))))

;;; The notice kinds in the human's views (EX-2)

(defun stored-notices (&rest numbers)
  "The (kind text) of the stored messages that NUMBERS give the IDs of, in order of kind."
  (pomo:query "select kind, text from messages where id = any($1::uuid[]) order by kind"
              (coerce (mapcar #'test-uuid numbers) 'simple-vector)))

(defun kinds-and-texts (entries)
  "The (kind text) of each of ENTRIES, a JSON object that has them, in order of kind."
  (sort (loop for entry in entries collect (list (get-field entry "kind") (get-field entry "text")))
        #'string< :key #'first))

(test the-two-notice-kinds-reach-the-human-s-views-from-stored-rows-RV-042-F-26
  "RV-042 F-26: a stored turn notice and rally notice are given with their kind, their stored text and
no sender by inbox on both sockets, thread, queues, ack and tail history, from rows that the store
holds. The project of such a notice in *other-project-sql* is its rally's stored project, not any
launch's. status by message ID is unchanged (RV-042 F-25)."
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (with-owner-client (human :human directory)
      (store-facts pomo:*database*
                   (rally-opened :project "stored-project" :state :open :holder (id-text a)
                                 :parties (list (list :launch (id-text a) :opener t :label "raiser")
                                                (list :launch (id-text b) :opener nil
                                                      :label "responder")))
                   (notice-sent 61 "turn-notice" "human")
                   (notice-sent 62 "rally-notice" "human")
                   (notice-sent 63 "turn-notice" (id-text a))
                   (notice-sent 64 "rally-notice" (id-text a)))
      (let* ((stored (stored-notices 61 62))
             (alices (stored-notices 63 64))
             (notice-keys '("delivery" "kind" "message" "rally" "sent_at" "text")))
        ;; inbox, on both sockets
        (let ((entries (items-of (get-field (value-of (ask human "inbox")) "deliveries"))))
          (is (equal stored (kinds-and-texts entries)) "the human's inbox")
          (is (every (lambda (entry) (equal notice-keys (keys-of entry))) entries)
              "no sender: ~S" (mapcar #'keys-of entries)))
        (is (equal alices (kinds-and-texts (inbox-entries alice))) "a launch's inbox")
        ;; thread
        (let ((entries (view-entries (view-value human "thread" '("address" "human")))))
          (is (equal stored (kinds-and-texts entries)) "thread")
          (is (every (lambda (entry) (and (eq 'null (get-field entry "from"))
                                          (eq 'null (get-field entry "from_project"))
                                          (equal "human" (get-field entry "to"))))
                     entries)
              "thread: no sender"))
        ;; queues: the project of a notice is its rally's
        (flet ((lines (&rest fields)
                 (mapcar (lambda (line) (subseq line 0 3))
                         (queue-lines-summary (apply #'view-value human "queues" fields)))))
          (is (equal `((,(id-text a) "postal" 2) ("human" "stored-project" 2)) (lines '()))
              "queues: the human's queue takes the rally's project")
          (is (equal `((,(id-text a) "postal" 2) ("human" "stored-project" 2))
                     (lines (list "project" "stored-project")))
              "queues --project: both queues match the rally's project")
          (is (null (lines (list "project" "elsewhere")))))
        (is (equal stored (kinds-and-texts
                           (items-of (get-field (view-value human "queues" '("name" "human"))
                                                "deliveries"))))
            "queues of the human's own name")
        ;; status by message ID is unchanged
        (let ((own (ask human "status" "message"
                        (get-field (human-post human a "a letter from the human") "message")))
              (notice (ask human "status" "message" (test-uuid 61)))
              (unknown (ask human "status" "message" (test-uuid 99))))
          (is (equal "result" (get-field own "type")))
          (is (= 1 (length (items-of (get-field (value-of own) "deliveries")))))
          (is (and (code-of notice) (equal (code-of unknown) (code-of notice)))
              "a notice is no message of the human's, as before"))
        ;; ack
        (is (equal (sort (list (test-uuid 71) (test-uuid 72)) #'string<)
                   (sort (items-of (get-field (value-of (ask human "ack" "deliveries"
                                                             (vector (test-uuid 71) (test-uuid 72))))
                                              "acknowledged"))
                         #'string<))
            "ack takes the notices")
        (is (zerop (pomo:query "select count(*) from pending_deliveries where recipient = 'human'"
                               :single)))
        ;; tail history
        (let* ((events (items-of (get-field (tail-answer-value human 20) "events")))
               (by-kind (lambda (kind)
                          (find kind events :key (lambda (event) (get-field event "event"))
                                            :test #'equal))))
          (is (equal stored
                     (mapcar (lambda (kind) (list kind (get-field (funcall by-kind kind) "text")))
                             '("rally-notice" "turn-notice")))
              "tail history: each kind, not stranded-notice")
          (is (null (find "stranded-notice" events :key (lambda (event) (get-field event "event"))
                                                   :test #'equal)))
          (is (equal '("bytes" "delivery" "message" "rally" "text" "to" "to_project" "wake")
                     (sort (loop for key being the hash-keys of (funcall by-kind "turn-notice")
                                 unless (member key '("type" "event" "at") :test #'equal)
                                   collect key)
                           #'string<))
              "no sender"))))))


(test the-rally-facts-that-no-launch-makes-refuse-a-launch-in-the-store
  "*rally-facts* of decide and the store's fact signatures agree on what carries no launch."
  (dolist (name postal-broker/core/decide::*rally-facts*)
    (signals error (store-fact (list name :launch "someone@1-2")))))

(defun call-noting-effects (kind work)
  "Call WORK with a function that gives the arguments after KIND of each effect of that KIND that the
broker has carried out so far, as CARRY-OUT saw it: (rally generation) for :ask-referee."
  (let ((notes (make-notes)))
    (call-with-notes-of-calls
     '(postal-broker/broker::carry-out)
     (lambda (name broker owner effect)
       (declare (ignore name broker owner))
       (when (eq kind (first effect))
         (note (rest effect) notes)))
     (lambda () (funcall work (lambda () (reverse (car notes))))))))

(defun tick-rallies (broker)
  "Call CHECK-RALLIES once. Give what it noted: nothing when every tick went well."
  (let ((noted '()))
    (check-rallies broker (lambda (key text) (push (list key text) noted)))
    (reverse noted)))

(test a-registered-referee-runs-once-and-binds-also-when-ticked-before-its-run-RV-045-F-8-F-32
  "An unregistered referee is refused and stores nothing (RV-045 F-32). A registered stub referee runs
once for the open's ask and binds the rally, also when a tick comes between the commit and the run
(RV-045 F-8); while it binds, mail is ordinary. Once bound, an ack asks it again, and a run that
answers after the close changes nothing. A tick restarts a generation that is outstanding with no
claim: one run, and a bind. This is the stub-referee marker test of PHASE-07/VT-6 and
PHASE-16/VT-3: since PHASE-08 the stub's record of its calls is the marker, and it shows one
invocation for the :ask-referee, then a bind."
  (with-referee-broker (broker directory log stub :latched t)
    (let ((a (make-refereed-live broker directory stub "alice"))
          (b (make-refereed-live broker directory stub "bob")))
      (with-greeted (directory (alice a) (bob b))
        (call-noting-effects
         :ask-referee
         (lambda (asks)
           (flet ((no-failure-p ()
                    (notany (lambda (line) (search "failed" line)) (car log))))
             (let ((unregistered (ask alice "rally-open" "with" (id-text b) "referee" "doctrine-rv"
                                            "ref" "RV-042" "mine" "raiser" "theirs" "responder")))
               (is (refusal-p unregistered "no-such-referee" (get-field unregistered "id")))
               (is (zerop (pomo:query "select count(*) from rallies" :single))
                   "an unregistered referee stores no rally")
               (is (null (funcall asks))))
             (let ((rally nil))
               ;; The tick comes after the commit, and before the effect starts the run (RV-045 F-8).
               (with-held-call (hold 'postal-broker/broker::carry-out
                                     :before t :when #'ask-referee-effect-p)
                 (let ((opened (open-refereed alice b)))
                   (is (like-example-p opened "result-of-rally-open-binding"))
                   (setf rally (rally-of opened)))
                 (await-held hold)
                 (is (view-shows-p (read-rally-view rally) :state :binding :holder nil :asked 1
                                                           :answered 0 :referee "stub"))
                 (is (null (tick-rallies broker)) "the rally-tick of a binding rally goes well")
                 (is (null (funcall asks)) "the tick asks nothing: the generation is claimed")
                 (release hold)
                 (await-referee-run stub 1))
               (is (equal `((,rally 1)) (funcall asks)) "the ask reaches CARRY-OUT once")
               (is (accepted-p alice (request-line "inbox" '())) "the next request is answered")
               ;; While it binds, mail is ordinary.
               (let ((ordinary (posted alice b "hello")))
                 (is (equal "waiting" (get-field ordinary "wake")))
                 (is (null (get-field ordinary "rally"))))
               (posted bob a "back")
               (release-referee-run stub 1)
               (wait-until (lambda () (view-shows-p (read-rally-view rally) :state :open)))
               (is (view-shows-p (read-rally-view rally) :holder (id-text a) :asked 1 :answered 1)
                   "the referee's answer binds the rally, with the raiser holding")
               (is (equal (list (list (stub-referee-path stub) "1" "RV-042"
                                      (stub-referee-worktree stub)))
                          (referee-invocations stub))
                   "one run, with its path and the reference, in the worktree")
               ;; Once bound, an ack asks the referee, and the holder's mail goes to it.
               (let ((back (find "back" (inbox-entries alice)
                                 :key (lambda (entry) (get-field entry "text")) :test #'equal)))
                 (is (accepted-p alice (request-line "ack" (list "deliveries"
                                                                 (vector (get-field back "delivery")))))))
               (await-referee-run stub 2)
               (is (equal `((,rally 1) (,rally 2)) (funcall asks)) "an ack asks the referee")
               (is (view-shows-p (read-rally-view rally) :asked 2 :ask-again-p nil))
               (let ((to-referee (ask alice "send" "to" (id-text b) "text" "done?")))
                 (is (like-example-p to-referee "result-of-send-in-a-rally-to-the-referee"))
                 (is (equal '("referee" nil nil) (rally-turn to-referee)))
                 (is (null (delivery-wake "done?")) "the message wakes no one")
                 (is (equal `((,rally 1) (,rally 2)) (funcall asks)) "a run is outstanding")
                 (is (view-shows-p (read-rally-view rally) :ask-again-p t :passes 0
                                                           :holder (id-text a))))
               (let ((pending (ask alice "stop-check" "attempt" (next-request-id))))
                 (is (like-example-p pending "result-of-stop-check-pending"))
                 (is (eq t (get-field (value-of pending) "pending"))))
               (multiple-value-bind (line closed) (line-and-answer alice "rally-close"
                                                                   "rally" rally)
                 (is (like-example-p closed "result-of-rally-close"))
                 (is (equal (plain closed) (plain (exchange alice line))))
                 (is (view-shows-p (read-rally-view rally) :state :ended)))
               (release-referee-run stub 2)
               (wait-until (lambda () (null (referee-threads))))
               (is (view-shows-p (read-rally-view rally) :state :ended :asked 2 :answered 1)
                   "the run that answers after the close changes nothing")
               (is (no-failure-p))
               (is (accepted-p alice (request-line "inbox" '())) "the connection stays open"))
             ;; The direct tick: a generation outstanding with no claim, as after a restart.
             (store-facts pomo:*database*
                          (rally-between *next-rally* a b :referee "stub"
                                         :worktree (stub-referee-worktree stub))
                          (list :referee-asked :rally *next-rally* :generation 1))
             (is (null (tick-rallies broker)))
             (await-referee-run stub 3)
             (is (equal `((,*next-rally* 1)) (last (funcall asks)))
                 "the tick restarts generation 1")
             (is (null (tick-rallies broker)))
             (is (= 3 (length (funcall asks))) "and no tick while it runs asks again")
             (release-referee-run stub 3)
             (wait-until (lambda () (view-shows-p (read-rally-view *next-rally*) :state :open)))
             (is (= 3 (length (referee-invocations stub))) "one run for the tick")
             (is (no-failure-p)))))))))

;;; The tail's rally events (SL-008 PHASE-09, EX-3 and EX-4). The filters of `tail` are the client's
;;; (cli/format.ts): the broker's part is the fields that they read, which these tests read back.

(defparameter *third-rally* (test-uuid 803))

(defparameter *rally-event-names*
  '("rally-opened" "rally-refused" "turn-passed" "rally-nudged" "rally-paused" "rally-stalled"
    "rally-resumed" "referee-faulted" "rally-ended"))

(defun rally-events-of (events)
  "The names of those of EVENTS that are rally events, sorted."
  (sort (loop for event in events
              for name = (get-field event "event")
              when (member name *rally-event-names* :test #'equal) collect name)
        #'string<))

(defun events-named (name events)
  "Those of EVENTS that are events NAME."
  (remove name events :key (lambda (event) (get-field event "event")) :test-not #'equal))

(defun rally-between (rally a b &rest changes)
  "The fact that opens RALLY between the launches A and B, with CHANGES."
  (apply #'rally-opened :rally rally :project "stored-project"
         :parties (list (list :launch (id-text a) :opener t :label "raiser")
                        (list :launch (id-text b) :opener nil :label "responder"))
         changes))

(defun expect-rally-fields (event rally a b)
  "Check the fields that every rally EVENT of RALLY between A and B has, and the party names."
  (is (equal (list rally "stored-project" "stub" "RV-042")
             (mapcar (lambda (key) (get-field event key)) '("rally" "project" "referee" "reference")))
      "the rally, its stored project, the referee and the reference")
  (is (equal (list (list (id-text a) (name-of a)) (list (id-text b) (name-of b)))
             (map 'list (lambda (party) (list (get-field party "launch") (get-field party "name")))
                  (get-field event "parties")))
      "both parties as full launch ID and name"))

(test tail-streams-rally-events-and-builds-history-from-stored-rows-RV-042-F-27-F-28-RV-045-F-35
  "tail: --project and the parties' IDs and names are fields of each rally event, with the stored
project even after a launch changed project (RV-045 F-12, RV-042 F-27: --project matches the
rally's). History has rally-opened, rally-refused and rally-ended from their rows, and a transition
before a subscription is absent from it while one after it is streamed (RV-042 F-28). A live
referee-faulted frame is committed by commit-change after a stub rally is seeded, and a later
history lacks it (RV-045 F-35)."
  (with-mail (broker directory (alice a "alice") (bob b "bob"))
    (flet ((commit (&rest facts)
             (multiple-value-bind (failures changed-p)
                 (postal-broker/broker::commit-change broker nil
                                                      (lambda () (values facts nil nil)))
               (is (null failures))
               (is (not (null changed-p))))))
      ;; Before the subscription: one rally that passes, nudges and ends, one that is refused.
      (store-facts pomo:*database*
                   (rally-between *rally* a b :referee "stub" :reference "RV-042" :state :open
                                              :holder (id-text a))
                   (list :turn-passed :rally *rally* :holder (id-text b) :passes 1
                                      :from (id-text a))
                   (list :rally-nudged :rally *rally* :nudges 1)
                   (list :rally-ended :rally *rally* :reason :limit :refusal nil :passes 40)
                   (rally-between *next-rally* a b :referee "stub" :reference "RV-042")
                   (list :rally-ended :rally *next-rally* :reason :refused :refusal :roles-differ
                                      :passes 0))
      (pomo:execute "update launches set project = 'moved' where id = any($1::text[])"
                    (vector (id-text a) (id-text b)))
      (with-owner-client (human :human directory)
        (let ((history (items-of (get-field (tail-answer-value human 50) "events"))))
          (is (equal '("rally-ended" "rally-opened" "rally-opened" "rally-refused")
                     (rally-events-of history))
              "history: opened, refused and ended only; the pass and the nudge are live-only")
          (let ((opened (first (events-named "rally-opened" history))))
            (expect-rally-fields opened *rally* a b)
            (is (equal "stored-project" (get-field opened "project"))
                "the rally's project, not the moved launches'")
            (is (equal "limit" (get-field (first (events-named "rally-ended" history)) "reason"))))
          (is (equal *next-rally* (get-field (first (events-named "rally-refused" history)) "rally"))))
        ;; The stub rally is seeded after the subscription: no frame. The one commit then gives one.
        (store-facts pomo:*database*
                     (rally-between *third-rally* a b :referee "stub" :reference "RV-042")
                     (list :referee-asked :rally *third-rally* :generation 1))
        (commit (list :referee-faulted :rally *third-rally* :generation 1 :code "bad-json"))
        (let ((faulted (tail-receive-event human :name "referee-faulted" :label "live fault")))
          (when faulted
            (expect-rally-fields faulted *third-rally* a b)
            (is (equal "bad-json" (get-field faulted "code")))))
        ;; A pass is directional; the other events have both parties; each frame is its rally's.
        (commit (list :rally-bound :rally *third-rally* :holder (id-text a))
                (list :turn-passed :rally *third-rally* :holder (id-text b) :passes 3
                                   :from (id-text a))
                (list :rally-nudged :rally *third-rally* :nudges 1)
                (list :rally-paused :rally *third-rally* :delivery nil)
                (list :rally-state-changed :rally *third-rally* :state :stalled)
                (list :rally-state-changed :rally *third-rally* :state :open)
                (list :rally-ended :rally *third-rally* :reason :stopped :refusal nil :passes 3))
        (dolist (name '("turn-passed" "rally-nudged" "rally-paused" "rally-stalled" "rally-resumed"
                        "rally-ended"))
          (let ((event (tail-receive-event human :name name :label name)))
            (when event
              (expect-rally-fields event *third-rally* a b)
              (when (equal name "turn-passed")
                (is (equal (list (id-text a) (id-text b) 2 20)
                           (mapcar (lambda (key) (get-field event key)) '("from" "to" "round" "limit")))
                    "from the old holder to the new, in round 2 of 20"))))))
      ;; A later history has the rally's opening and end, and none of the intermediates.
      (with-owner-client (later :human directory)
        (let ((history (items-of (get-field (tail-answer-value later 50) "events"))))
          (is (equal '("rally-ended" "rally-ended" "rally-opened" "rally-opened" "rally-opened"
                       "rally-refused")
                     (rally-events-of history))
              "a later history lacks the live-only events, referee-faulted included"))))))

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

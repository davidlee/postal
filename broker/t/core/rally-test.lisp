(in-package #:postal-broker/core/tests)
(in-suite :core)

;;;; The rally view: only its shape. It holds no rules yet (SL-008 PHASE-01 EX-3, VT-5).

(defun rally-party-fixture (&rest changes)
  "A party; CHANGES, put first, replace the defaults."
  (apply #'make-rally-party (append changes '(:launch "postal.14@1-1" :name "postal.14" :opener-p t))))

(defun rally-view-fixture (&rest changes)
  "A rally view; CHANGES, put first, replace the defaults."
  (apply #'make-rally-view
         (append changes '(:id "3f9a21c0-0000-4000-8000-000000000001" :state :open :round-limit 20))))

(test a-rally-view-holds-every-slot-of-the-design ; EX-3
  (let* ((attempt (make-stop-attempt :id "a1" :hold 2 :generation 7 :age 1.5d0 :outcome :refused))
         (party (rally-party-fixture :label "raiser" :act-age 3 :turn-age 4.5d0
                                     :holder-attempt attempt))
         (view (rally-view-fixture :referee "doctrine-rv" :reference "RV-042" :passes 3
                                   :holder "postal.14@1-1" :parties (list party)
                                   :notice "d1" :notice-age 12 :notice-seen-p t
                                   :stop-allowed-since-notice-p t :refusals 1 :nudges 2
                                   :asked 5 :answered 4 :answered-age 9 :ask-again-p t
                                   :faults 1)))
    (is (equal '("a1" 2 7 1.5d0 :refused)
               (list (stop-attempt-id attempt) (stop-attempt-hold attempt)
                     (stop-attempt-generation attempt) (stop-attempt-age attempt)
                     (stop-attempt-outcome attempt))))
    (is (equal '("postal.14@1-1" "postal.14" t "raiser" 3 4.5d0)
               (list (rally-party-launch party) (rally-party-name party)
                     (rally-party-opener-p party) (rally-party-label party)
                     (rally-party-act-age party) (rally-party-turn-age party))))
    (is (eq attempt (rally-party-holder-attempt party)))
    (is (equal '("3f9a21c0-0000-4000-8000-000000000001" :open "doctrine-rv" "RV-042" 20 3
                 "postal.14@1-1" "d1" 12 t t 1 2 5 4 9 t 1)
               (list (rally-view-id view) (rally-view-state view) (rally-view-referee view)
                     (rally-view-reference view) (rally-view-round-limit view)
                     (rally-view-passes view) (rally-view-holder view) (rally-view-notice view)
                     (rally-view-notice-age view) (rally-view-notice-seen-p view)
                     (rally-view-stop-allowed-since-notice-p view) (rally-view-refusals view)
                     (rally-view-nudges view) (rally-view-asked view) (rally-view-answered view)
                     (rally-view-answered-age view) (rally-view-ask-again-p view)
                     (rally-view-faults view))))
    (is (equal (list party) (rally-view-parties view)))))

(test a-rally-view-starts-at-its-defaults ; EX-3
  (let ((view (rally-view-fixture)))
    (is (equal '(0 nil nil nil nil nil 0 0 0 0 nil nil 0)
               (list (rally-view-passes view) (rally-view-holder view) (rally-view-notice view)
                     (rally-view-notice-seen-p view)
                     (rally-view-stop-allowed-since-notice-p view)
                     (rally-view-ask-again-p view) (rally-view-refusals view)
                     (rally-view-nudges view) (rally-view-asked view) (rally-view-answered view)
                     (rally-view-notice-age view) (rally-view-answered-age view)
                     (rally-view-faults view))))
    (is (null (rally-view-parties view)))))

(test the-rally-view-structures-refuse-what-their-slots-do-not-allow ; EX-3
  (is (refuses-p #'make-rally-view '(:id "x" :round-limit 20)))        ; no state
  (is (refuses-p #'rally-view-fixture '(:state :running)))
  (is (refuses-p #'rally-view-fixture '(:round-limit 0)))
  (is (refuses-p #'rally-view-fixture '(:passes -1)))
  (is (refuses-p #'make-rally-party '(:launch "l" :name "n")))         ; no opener flag
  (is (refuses-p #'rally-party-fixture '(:holder-attempt "an attempt")))
  (is (refuses-p #'make-stop-attempt '(:id "a" :hold 0 :age 1 :outcome :pending))))

(in-package #:postal-broker/tests)
(in-suite :broker)

(test a-condition-text-never-fails
  (is (equal "It broke." (condition-text (make-condition 'simple-error
                                                         :format-control "It broke."))))
  (dolist (problem '("There is no text." storage-condition))
    (is (equal (format nil "~A, which cannot be printed" 'unprintable)
               (condition-text (make-condition 'unprintable :problem problem))))))

(test a-database-error-prints-its-code-and-message-and-no-mail
  (with-test-database (store)
    (store-facts store *registered*)
    (insert-message (test-uuid 1))
    (flet ((check (label marker trigger)
             (let ((condition
                     (handler-case
                         (progn (funcall trigger) (error "No ~A error." label))
                       (cl-postgres:database-error (condition) condition))))
               (is (search marker
                           (format nil "~A ~A" (princ-to-string condition)
                                   (or (cl-postgres:database-error-detail condition) "")))
                   "~A: the control does not hold" label)
               (let ((text (condition-text condition)))
                 (is (search (cl-postgres:database-error-code condition) text))
                 (is (search (cl-postgres:database-error-message condition) text))
                 (is (null (search marker text)))
                 (dolist (word '("DETAIL" "CONTEXT" "QUERY"))
                   (is (null (search word text)) "~A holds ~A" label word))
                 (dolist (fragment (list "insert into" "values (" "$1" "notice_of"
                                         "select" "::text::jsonb"))
                   (is (null (search fragment text :test #'char-equal))
                       "~A holds SQL ~S" label fragment))))))
      (let ((marker "mail-check-marker-7f3a"))
        (check "check" marker
               (lambda ()
                 (insert-message (test-uuid 2) :text marker
                                               :notice-of (test-uuid 1)))))
      (let ((marker "mailjsonmarker9c2e"))
        (check "json" marker
               (lambda ()
                 (pomo:query "select $1::text::jsonb" marker :single)))))
    (let ((text (condition-text (make-condition 'cl-postgres:database-error
                                                :message "It broke."))))
      (is (search "It broke." text))
      (is (null (search "NIL" text))))))

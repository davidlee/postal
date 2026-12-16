(in-package #:postal-broker/tests)
(in-suite :broker)

(test a-condition-text-never-fails
  (is (equal "It broke." (condition-text (make-condition 'simple-error
                                                         :format-control "It broke."))))
  (dolist (problem '("There is no text." storage-condition))
    (is (equal (format nil "~A, which cannot be printed" 'unprintable)
               (condition-text (make-condition 'unprintable :problem problem))))))

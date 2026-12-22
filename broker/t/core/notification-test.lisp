(in-package #:postal-broker/core/tests)
(in-suite :core)

(test markup-is-escaped
  (is (equal "a &amp; b &lt;i&gt;x&lt;/i&gt;"
             (notification-text "a & b <i>x</i>"))))

(test controls-and-bidi-controls-become-one-space-and-letters-stay
  (dolist (code '(#x0007 #x0009 #x000A #x001B #x007F #x0085 #x2028 #x2029))
    (is (equal "a b" (notification-text (format nil "a~Cb" (code-char code))))
        "U+~4,'0X becomes one space" code))
  (loop for code from #x202A to #x202E
        do (is (equal "a b" (notification-text (format nil "a~Cb" (code-char code))))
               "U+~4,'0X becomes one space" code))
  (loop for code from #x2066 to #x2069
        do (is (equal "a b" (notification-text (format nil "a~Cb" (code-char code))))
               "U+~4,'0X becomes one space" code))
  (is (equal "é日" (notification-text "é日"))))

(test a-cut-happens-before-escaping-and-counts-code-points
  (let* ((prefix (make-string 119 :initial-element #\a))
         (text (concatenate 'string prefix "&" "more"))
         (result (notification-text text 120)))
    (is (equal (concatenate 'string prefix "&amp;") result)))
  (let* ((prefix (make-string 120 :initial-element #\a))
         (result (notification-text (concatenate 'string prefix "<") 120)))
    (is (equal prefix result))
    (is (null (search "&lt;" result))))
  (let* ((prefix (concatenate 'string
                              (make-string 119 :initial-element #\a)
                              (string (code-char #x1F600))))
         (result (notification-text (concatenate 'string prefix "<") 120)))
    (is (equal prefix result))
    (is (= 120 (length result)))
    (is (null (search "&lt;" result)))))

(test both-notification-templates
  (let* ((delivery "12345678-1111-4111-8111-111111111111")
         (text (format nil "line one~%line <two>"))
         (fact (list :message-sent :launch "postal.14@1707857-1797296380"
                     :message "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1"
                     :kind "message" :text text :quiet nil :follows nil
                     :delivery delivery :recipient "human" :reply-to nil :wake nil)))
    (multiple-value-bind (title body)
        (notification fact "postal.14" "pro<j>")
      (is (equal "postal: postal.14 (pro&lt;j&gt;)" title))
      (is (equal "d:12345678 line one line &lt;two&gt;" body))))
  (let* ((delivery "abcdef12-1111-4111-8111-111111111111")
         (notice-of "12345678-1111-4111-8111-111111111111")
         (fact (list :notice-sent :launch "postal.14@1707857-1797296380"
                     :message "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1"
                     :notice-of notice-of :delivery delivery
                     :recipient "human" :wake nil)))
    (multiple-value-bind (title body)
        (notification fact "postal.14" "pro<j>")
      (is (equal "postal: postal.14 retired (pro&lt;j&gt;)" title))
      (is (equal "d:abcdef12 your message m:12345678 was not acknowledged" body)))))

(test notify-arguments-keeps-options-after-the-terminator
  (let* ((title "-u low title")
         (body "-u low body")
         (arguments (notify-arguments title body))
         (separator (position "--" arguments :test #'string=)))
    (is (equal '("-u" "critical" "-a" "postal" "--" "-u low title" "-u low body")
               arguments))
    (is (= 4 separator))
    (is (equal (list title body) (nthcdr (1+ separator) arguments)))
    (is (not (eq arguments (notify-arguments title body))))))

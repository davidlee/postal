(in-package #:postal-broker/core/tests)
(in-suite :core)

(defparameter *example-fields*
  '(("version" . "1")
    ("run" . "\"5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e\"")
    ("boot" . "\"c1d7e0a4-3b52-4f0e-8a86-2f4f0b7d9e11\"")
    ("pid_namespace" . "4026531836")
    ("start_ticks" . "48211734")
    ("project" . "\"postal\"")
    ("worktree" . "\"/home/david/dev/postal\"")
    ("harness" . "\"claude\"")
    ("confinement" . "\"jailed\"")))

(defun registration-json (&rest changes)
  "The design's example registration as JSON text, with CHANGES."
  (apply #'json-object-text *example-fields* changes))

(defun parse-example (&rest keys)
  (parse-registration (utf8-octets (apply #'registration-json keys))))

(test the-example-registration-parses
  (let ((registration (parse-example)))
    (is (typep registration 'registration))
    (is (string= *run-uuid* (registration-run registration)))
    (is (string= *boot-uuid* (registration-boot registration)))
    (is (eql 4026531836 (registration-pid-namespace registration)))
    (is (eql 48211734 (registration-start-ticks registration)))
    (is (string= "postal" (registration-project registration)))
    (is (string= "/home/david/dev/postal" (registration-worktree registration)))
    (is (string= "claude" (registration-harness registration)))
    (is (string= "jailed" (registration-confinement registration)))))

(test every-field-is-required
  (dolist (field '("version" "run" "boot" "pid_namespace" "start_ticks"
                   "project" "worktree" "harness" "confinement"))
    (multiple-value-bind (registration reason)
        (parse-example :omit (list field))
      (is (null registration))
      (is (stringp reason))
      (is (search field reason)))))

(test an-unknown-field-is-ignored
  (let ((registration
          (parse-example
           :set '(("future_field" . "{\"anything\":[1,2,3]}")
                  ("extra" . "false")))))
    (is (typep registration 'registration))
    (is (string= *run-uuid* (registration-run registration)))
    (is (string= "claude" (registration-harness registration)))))

(test a-newer-version-is-refused
  (dolist (json (list (registration-json :set '(("version" . "2")))
                      (registration-json :set '(("version" . "2"))
                                         :omit '("run" "boot" "project"))
                      "{\"version\":2}"))
    (multiple-value-bind (registration reason)
        (parse-registration (utf8-octets json))
      (is (null registration))
      (is (stringp reason))
      (is (search "newer" (string-downcase reason)))
      (is (search "version" (string-downcase reason))))))

(test a-version-other-than-one-is-bad
  (dolist (raw '("0" "-1" "\"1\"" "true" "null" "1.5"))
    (multiple-value-bind (registration reason)
        (parse-example :set (list (cons "version" raw)))
      (is (null registration))
      (is (stringp reason))
      (is (search "version" reason))
      (is (search "bad value" reason)))))

(test a-json-null-or-false-is-a-bad-value-not-missing
  (dolist (field '("run" "project"))
    (dolist (raw '("null" "false"))
      (multiple-value-bind (registration reason)
          (parse-example :set (list (cons field raw)))
        (is (null registration))
        (is (stringp reason))
        (is (search "bad value" reason))
        (is (search field reason))))))

(test run-and-boot-are-lower-case-uuids
  (dolist (field '("run" "boot"))
    (dolist (raw (list (json-string (string-upcase *run-uuid*))
                       (json-string "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5")
                       (json-string "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e0")
                       (json-string "5f0c6a52x8f0e-4b7e-9a55-0d5b7c1f2f5e")
                       "1" "true" "null"))
      (multiple-value-bind (registration reason)
          (parse-example :set (list (cons field raw)))
        (is (null registration))
        (is (stringp reason))
        (is (search field reason))))))

(test pid-namespace-is-a-bigint
  (dolist (raw '("0" "9223372036854775807"))
    (let ((registration (parse-example
                         :set (list (cons "pid_namespace" raw)))))
      (is (typep registration 'registration))
      (is (eql (parse-integer raw)
               (registration-pid-namespace registration)))))
  (dolist (raw '("-1" "9223372036854775808" "\"1\"" "true" "null" "1.5"))
    (multiple-value-bind (registration reason)
        (parse-example :set (list (cons "pid_namespace" raw)))
      (is (null registration))
      (is (stringp reason))
      (is (search "pid_namespace" reason)))))

(test start-ticks-is-a-bigint
  (dolist (raw '("0" "9223372036854775807"))
    (let ((registration (parse-example
                         :set (list (cons "start_ticks" raw)))))
      (is (typep registration 'registration))
      (is (eql (parse-integer raw)
               (registration-start-ticks registration)))))
  (dolist (raw '("-1" "9223372036854775808" "\"1\"" "true" "null" "1.5"))
    (multiple-value-bind (registration reason)
        (parse-example :set (list (cons "start_ticks" raw)))
      (is (null registration))
      (is (stringp reason))
      (is (search "start_ticks" reason)))))

(test project-is-a-clean-string-of-at-most-200-characters
  (let ((project (make-string 200 :initial-element #\p)))
    (let ((registration
            (parse-example :set (list (cons "project" (json-string project))))))
      (is (typep registration 'registration))
      (is (string= project (registration-project registration)))))
  (is (parse-example :set '(("project" . "\"\""))))
  (let ((project (chars 112 233 114)))
    (let ((registration
            (parse-example :set (list (cons "project" (json-string project))))))
      (is (typep registration 'registration))
      (is (string= project (registration-project registration)))))
  (dolist (project (list (make-string 201 :initial-element #\p)
                         (concatenate 'string "post" (chars 1) "al")
                         (concatenate 'string "post" (chars 10) "al")
                         (concatenate 'string "post" (chars 127) "al")
                         (concatenate 'string "post" (chars 159) "al")))
    (multiple-value-bind (registration reason)
        (parse-example :set (list (cons "project" (json-string project))))
      (is (null registration))
      (is (stringp reason))
      (is (search "project" reason)))))

(test worktree-is-a-clean-absolute-path
  (dolist (worktree (list "/" "/home/david/dev/postal"
                          (concatenate 'string "/" (chars 233))))
    (let ((registration
            (parse-example :set (list (cons "worktree" (json-string worktree))))))
      (is (typep registration 'registration))
      (is (string= worktree (registration-worktree registration)))))
  (dolist (worktree (list "" "relative/path" "home/x"
                          (concatenate 'string "/a" (chars 1) "b")
                          (concatenate 'string "/a" (chars 10) "b")
                          (concatenate 'string "/a" (chars 127) "b")
                          (concatenate 'string "/a" (chars 159) "b")))
    (multiple-value-bind (registration reason)
        (parse-example :set (list (cons "worktree" (json-string worktree))))
      (is (null registration))
      (is (stringp reason))
      (is (search "worktree" reason)))))

(test harness-is-a-lower-case-name
  (dolist (harness (list "a" "claude"
                         (concatenate 'string "a1-b"
                                      (make-string 28 :initial-element #\2))))
    (let ((registration
            (parse-example :set (list (cons "harness" (json-string harness))))))
      (is (typep registration 'registration))
      (is (string= harness (registration-harness registration)))))
  (dolist (harness (list "" "A" "claudE" "1abc" "-abc" "a_b"
                         (concatenate 'string "a"
                                      (make-string 32 :initial-element #\b))
                         (concatenate 'string (chars 233) "abc")
                         (concatenate 'string "a" (chars 1633))))
    (multiple-value-bind (registration reason)
        (parse-example :set (list (cons "harness" (json-string harness))))
      (is (null registration))
      (is (stringp reason))
      (is (search "harness" reason)))))

(test confinement-is-jailed-or-unjailed
  (dolist (confinement '("jailed" "unjailed"))
    (let ((registration
            (parse-example :set (list (cons "confinement"
                                            (json-string confinement))))))
      (is (typep registration 'registration))
      (is (string= confinement (registration-confinement registration)))))
  (dolist (confinement (list "Jailed" "jail" "" "unjail" "jailed " "1"))
    (multiple-value-bind (registration reason)
        (parse-example :set (list (cons "confinement"
                                        (json-string confinement))))
      (is (null registration))
      (is (stringp reason))
      (is (search "confinement" reason)))))

(test send-cap-is-an-optional-whole-number-from-1-to-1000
  (is (null (registration-send-cap (parse-example))))
  (dolist (raw '("1" "3" "1000"))
    (let ((registration
            (parse-example :set (list (cons "send_cap" raw)))))
      (is (typep registration 'registration))
      (is (eql (parse-integer raw) (registration-send-cap registration)))))
  (dolist (raw '("0" "-1" "1001" "1.5" "\"3\"" "\"\"" "true" "false"
                 "null" "[3]" "{}" "99999999999999999999"))
    (multiple-value-bind (registration reason)
        (parse-example :set (list (cons "send_cap" raw)))
      (is (null registration) "send_cap ~A" raw)
      (is (stringp reason) "send_cap ~A" raw)
      (is (search "send_cap" reason) "send_cap ~A: ~A" raw reason))))

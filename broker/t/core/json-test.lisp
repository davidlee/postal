(in-package #:postal-broker/core/tests)
(in-suite :core)

(test read-object-reads-an-object
  (let ((object (read-object (utf8-octets "{\"a\":1,\"b\":\"x\"}"))))
    (is (hash-table-p object))
    (is (eql 1 (gethash "a" object)))
    (is (equal "x" (gethash "b" object)))
    (is (eq 'equal (hash-table-test object)))))

(test read-object-reads-nested-objects-and-valid-utf-8
  (let* ((text (concatenate 'string
                            "{\"e\":" (json-string (chars #xE9 #x20AC #x1F600))
                            ",\"nested\":{\"b\":2},\"pair\":\"\\ud83d\\ude00\"}"))
         (object (read-object (utf8-octets text))))
    (is (hash-table-p object))
    (is (equal (chars #xE9 #x20AC #x1F600) (gethash "e" object)))
    (let ((nested (gethash "nested" object)))
      (is (eql 2 (and (hash-table-p nested) (gethash "b" nested)))))
    (is (equal (chars #x1F600) (gethash "pair" object)))))

(test read-object-refuses-invalid-utf-8
  (dolist (bad (list
                 (concatenated-octets "{\"a\":\"" '(#xC0 #xAF) "\"}")
                 (concatenated-octets "{\"a\":\"" '(#xE0 #x80 #xAF) "\"}")
                 (concatenated-octets "{\"a\":\"" '(#xF0 #x80 #x80 #xAF) "\"}")
                 (concatenated-octets "{\"a\":\"" '(#xED #xA0 #x80) "\"}")
                 (concatenated-octets "{\"a\":\"" '(#xED #xB0 #x80) "\"}")
                 (concatenated-octets "{\"a\":\"" '(#xF4 #x90 #x80 #x80) "\"}")
                 (concatenated-octets "{\"a\":\"" '(#x80) "\"}")
                 (concatenated-octets "{\"a\":\"" '(#xFF) "\"}")
                 (concatenated-octets "{\"a\":\"" '(#xC3) "\"}")
                 (concatenated-octets "{" '(#xC0 #xAF) ":1}")
                 (concatenated-octets "{" '(#xED #xA0 #x80) ":1}")
                 (concatenated-octets "{" '(#xFF) "}")))
    (is (null (read-object bad)))))

(test read-object-refuses-what-is-not-one-object
  (dolist (bad (list (utf8-octets "")
                     (utf8-octets "   ")
                     (utf8-octets "[1,2]")
                     (utf8-octets "[]")
                     (utf8-octets "null")
                     (utf8-octets "false")
                     (utf8-octets "0")
                     (utf8-octets "\"x\"")
                     (utf8-octets "{\"a\":1} {\"b\":2}")
                     (utf8-octets "{\"a\":1}x")
                     (utf8-octets "x{\"a\":1}")
                     (utf8-octets "{\"a\":1e400}")
                     (utf8-octets "{\"a\":}")))
    (is (null (read-object bad)))))

(test read-object-refuses-lone-surrogates
  (dolist (bad (list
                 (utf8-octets "{\"a\":\"\\ud800\"}")
                 (utf8-octets "{\"a\":\"\\udc00\"}")
                 (utf8-octets "{\"\\ud800\":1}")
                 (utf8-octets "{\"\\udc00\":1}")
                 (utf8-octets "{\"a\":{\"b\":{\"c\":\"\\ud800\"}}}")
                 (utf8-octets "{\"a\":[{\"b\":\"\\udc00\"}]}")))
    (is (null (read-object bad)))))

(test json-values-stay-distinguishable
  (let ((object (read-object
                  (utf8-octets
                   "{\"n\":null,\"f\":false,\"a\":[],\"z\":0,\"s\":\"\"}"))))
    (is (hash-table-p object))
    (is (eq 'null (gethash "n" object)))
    (multiple-value-bind (value present-p) (gethash "f" object)
      (is (null value))
      (is (not (null present-p))))
    (let ((array (gethash "a" object)))
      (is (and (vectorp array) (zerop (length array)))))
    (is (eql 0 (gethash "z" object)))
    (is (equal "" (gethash "s" object)))))

(test a-huge-exponent-is-refused-at-once
  ;; jzon computes 10 to this power before it finds the number too large. That
  ;; takes minutes or all of the memory, so without the check this test hangs.
  (dolist (number '("1e999999999" "1E+999999999" "-1.5e-999999999" "1e1000"))
    (is (null (read-object (utf8-octets (format nil "{\"a\":[~A]}" number))))))
  (dolist (text '("{\"a\":\"1e999999999\"}" "{\"a\\\"1e999999999\":1}"
                  "{\"a\":1e3}" "{\"a\":1e-0003}" "{\"a\":[true,false,12345,\"b\"]}"))
    (is (hash-table-p (read-object (utf8-octets text))))))

(defun json-value (raw)
  "The JSON value of raw JSON text, for comparing values."
  (gethash "v" (read-object (utf8-octets (format nil "{\"v\":~A}" raw)))))

(test json-equal-compares-json-values
  (is (json-equal (read-object (utf8-octets "{\"a\":1,\"b\":[true,null,\"x\"]}"))
                  (read-object (utf8-octets "{\"b\":[true,null,\"x\"],\"a\":1}"))))
  (is (not (json-equal (json-value "\"x\"") (json-value "\"X\""))))
  (dolist (pair '(("null" "false") ("null" "[]") ("null" "0")
                  ("false" "[]") ("false" "0") ("[]" "0")
                  ("false" "\"\"") ("0" "\"\"")))
    (is (not (json-equal (json-value (first pair)) (json-value (second pair))))
        "~A and ~A" (first pair) (second pair))))

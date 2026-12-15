;;;; postal-broker.asd

(defsystem "postal-broker"
  :description "The postal broker: identity, routing, delivery and wakes."
  :depends-on ("postmodern")
  ;; No code yet: it starts with launches and attachments (docs/brief-v0.1.md §9).
  :components ()
  :in-order-to ((test-op (test-op "postal-broker/tests"))))

(defsystem "postal-broker/tests"
  :description "Broker tests. They need the dev database: run them with `just test`."
  :depends-on ("postal-broker" "fiveam")
  :pathname "t/"
  :serial t
  :components ((:file "package")
               (:file "test-database")
               (:file "test-database-test"))
  :perform (test-op (o c) (symbol-call :postal-broker/tests :run-suite)))

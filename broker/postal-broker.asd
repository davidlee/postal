;;;; postal-broker.asd

(defsystem "postal-broker/core"
  :description "The pure core of the postal broker."
  :depends-on ("com.inuoe.jzon")
  :pathname "core/"
  :serial t
  :components ((:file "json")
               (:file "fields")
               (:file "launch-id")
               (:file "process")
               (:file "registration")
               (:file "protocol")
               (:file "attachments")
               (:file "decide"))
  :in-order-to ((test-op (test-op "postal-broker/core/tests"))))

(defsystem "postal-broker/core/tests"
  :description "Tests of the pure core. They need no database."
  :depends-on ("postal-broker/core" "fiveam")
  :pathname "t/core/"
  :serial t
  :components ((:file "package")
               (:file "json-test")
               (:file "fields-test")
               (:file "launch-id-test")
               (:file "process-test")
               (:file "registration-test")
               (:file "protocol-test")
               (:file "attachments-test")
               (:file "decide-test")
               (:file "examples-test"))
  :perform (test-op (o c)
             (symbol-call :postal-broker/core/tests :run-suite-or-fail :core)))

(defsystem "postal-broker"
  :description "The postal broker: identity, routing, delivery and wakes."
  :depends-on ("postmodern")
  ;; No code yet: it starts with launches and attachments (docs/brief-v0.1.md §9).
  :components ()
  :in-order-to ((test-op (test-op "postal-broker/tests"))))

(defsystem "postal-broker/tests"
  :description "Broker tests. They need the dev database: run them with `just test`."
  :depends-on ("postal-broker" "postal-broker/core/tests" "fiveam")
  :pathname "t/"
  :serial t
  :components ((:file "package")
               (:file "test-database")
               (:file "test-database-test"))
  :perform (test-op (o c) (symbol-call :postal-broker/tests :run-suite)))

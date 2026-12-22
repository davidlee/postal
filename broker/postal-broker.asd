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
               (:file "wakes")
               (:file "rally")
               (:file "mail")
               (:file "views")
               (:file "events")
               (:file "notification")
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
               (:file "wakes-test")
               (:file "rally-test")
               (:file "mail-test")
               (:file "views-test")
               (:file "events-test")
               (:file "notification-test")
               (:file "decide-test")
               (:file "examples-test"))
  :perform (test-op (o c)
             (symbol-call :postal-broker/core/tests :run-suite-or-fail :core)))

(defsystem "postal-broker"
  :description "The postal broker: identity, routing, delivery and wakes."
  :depends-on ("postmodern" "postal-broker/core" "sb-posix" "sb-bsd-sockets")
  :serial t
  :components ((:file "condition-text")
               (:file "process-runner")
               (:file "notifier")
               (:file "referee")
               (:file "store")
               (:file "runtime-files")
               (:file "processes")
               (:file "socket-server")
               (:file "broker")
               (:file "main"))
  :in-order-to ((test-op (test-op "postal-broker/tests"))))

(defsystem "postal-broker/tests"
  :description "Broker tests. They need the dev database: run them with `just test`."
  :depends-on ("postal-broker" "postal-broker/core/tests" "fiveam" "sb-posix")
  :pathname "t/"
  :serial t
  :components ((:file "package")
               (:file "temporary-directory")
               (:file "child-process")
               (:file "test-database")
               (:file "test-database-test")
               (:file "store-test")
               (:file "runtime-files-test")
               (:file "processes-test")
               (:file "process-runner-test")
               (:file "test-threads")
               (:file "condition-text-test")
               (:file "test-clients")
               (:file "socket-server-test")
               (:file "test-broker")
               (:file "outbox-test")
               (:file "check-test")
               (:file "requests-test")
               (:file "mail-test")
               (:file "wakes-test")
               (:file "broker-process")
               (:file "recorder")
               (:file "process-lifecycle-test")
               (:file "human-store-test")
               (:file "human-test")
               (:file "cap-test")
               (:file "views-test")
               (:file "notifier-test")
               (:file "tail-test")
               (:file "stub-referee")
               (:file "rally-test")
               (:file "rally-tick-test")
               (:file "referee-test"))
  :perform (test-op (o c) (symbol-call :postal-broker/tests :run-suites)))

(in-package #:postal-broker/tests)
(in-suite :broker)

;;; What the tests know about a process without the module's help

(defun stat-line (pid)
  "The content of /proc/PID/stat, or NIL. PID may also be \"self\"."
  (ignore-errors
   (with-open-file (stream (format nil "/proc/~A/stat" pid) :external-format :latin-1)
     (read-line stream))))

(defun process-name-p (pid name)
  (search (format nil "(~A)" name) (stat-line pid)))

(defun identity-of (pid &key (later 0))
  "The process that has PID now, or with LATER one that started that many ticks after it."
  (make-process-identity :pid pid :boot (boot) :pid-namespace (pid-namespace)
                         :start-ticks (+ later (stat-start-ticks (stat-line pid)))))

(defun conclusion (identity pid)
  (multiple-value-list (conclude identity (observe pid))))

(defun signal-result (pid)
  (postal-broker/core/process::observation-signal-result (observe pid)))

(test the-boot-and-the-namespace-are-read
  (is (uuid-p (boot)))
  (is (equal (boot) (uiop:read-file-line "/proc/sys/kernel/random/boot_id")))
  (is (equal (format nil "pid:[~D]" (pid-namespace))
             (sb-posix:readlink "/proc/self/ns/pid"))))

(test a-running-process-is-present
  (with-process (process "sleep" "60")
    (let ((pid (sb-ext:process-pid process)))
      (is (equal '(:present) (conclusion (identity-of pid) pid)))
      (is (equal '(:gone :process-ended) (conclusion (identity-of pid :later 1) pid))
          "another start time"))))

(test an-ended-process-not-cleared-away-is-present
  (with-process (parent "sh" "-c" "sleep 0 & echo $!; exec sleep 60")
    (let ((pid (parse-integer (hear parent))))
      (wait-until (lambda () (search ") Z " (stat-line pid))))
      (is (equal '(:present) (conclusion (identity-of pid) pid))))))

(test a-cleared-away-process-is-gone
  (with-process (process "sleep" "60")
    (let* ((pid (sb-ext:process-pid process))
           (identity (identity-of pid)))
      (end-process process)
      (is (eq :no-process (signal-result pid)))
      (is (equal '(:gone :process-ended) (conclusion identity pid))))))

(test exec-keeps-the-process
  (with-process (process "sh" "-c" "read line; exec sleep 60")
    (let* ((pid (sb-ext:process-pid process))
           (identity (identity-of pid)))
      (tell process "go")
      (wait-until (lambda () (process-name-p pid "sleep")))
      (is (equal '(:present) (conclusion identity pid))))))

(test a-name-may-hold-any-octets
  (with-process (process "sh" "-c" "printf 'a\\377)( ' > /proc/self/comm; echo; read line")
    (let ((pid (sb-ext:process-pid process)))
      (hear process)
      (is (process-name-p pid (format nil "a~C)( " (code-char #xFF))))
      (is (equal '(:present) (conclusion (identity-of pid) pid))))))

(test a-pid-that-no-process-can-have-is-not-absent
  (with-process (process "sleep" "60")
    (let* ((pid (sb-ext:process-pid process))
           (identity (identity-of pid)))
      (flet ((check-failed (pid)
               (is (eq :failed (signal-result pid)) "~D" pid)
               (is (equal '(:unknown) (conclusion identity pid)) "~D" pid)))
        (mapc #'check-failed (list 0 -1 (expt 2 31) (expt 2 32) (expt 2 64) (+ (expt 2 32) pid)))
        (end-process process)
        (check-failed (+ (expt 2 32) pid))))))

(test a-process-of-another-user-is-not-absent
  (is (eq (if (= (sb-posix:getuid) (sb-posix:stat-uid (sb-posix:stat "/proc/1")))
              :delivered                ; in a sandbox
              :failed)
          (signal-result 1))))

;;; Another PID namespace

(defun conclusions-in-a-pid-namespace (&key own-proc)
  "The pid of the first process of a new PID namespace, and what it concludes about itself, about
another running process and about a pid that nobody has there any more."
  (call-in-pid-namespace
   (lambda ()
     (flet ((conclusion-for (pid stat)
              (conclusion (make-process-identity :pid pid :boot (boot) :pid-namespace (pid-namespace)
                                                 :start-ticks (stat-start-ticks stat))
                          pid)))
       ;; In any /proc that shows the reader, /proc/self is the reader.
       (with-process (other "sh" "-c" "read -r stat < /proc/self/stat; echo \"$stat\"; read -r line")
         (list (sb-posix:getpid)
               (conclusion-for (sb-posix:getpid) (stat-line "self"))
               (conclusion-for (sb-ext:process-pid other) (hear other))
               (conclusion-for 1000 (stat-line "self"))))))
   :own-proc own-proc))

(test the-proc-of-another-pid-namespace-tells-nothing
  (is (equal '(1 (:unknown) (:unknown) (:gone :process-ended))
             (conclusions-in-a-pid-namespace)))
  (is (equal '(1 (:present) (:present) (:gone :process-ended))
             (conclusions-in-a-pid-namespace :own-proc t))))

(test an-unreadable-status-tells-nothing
  (with-process (process "sleep" "60")
    (let* ((pid (sb-ext:process-pid process))
           (identity (identity-of pid :later 1)))
      (is (equal '(:gone :process-ended) (conclusion identity pid)))
      (call-with-wrapper 'postal-broker/processes::proc-file
                         (lambda (proc-file process name)
                           (unless (equal name "status")
                             (funcall proc-file process name)))
                         (lambda ()
                           (is (equal '(:unknown) (conclusion identity pid))))))))

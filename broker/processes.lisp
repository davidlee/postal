;;;; What the broker sees of a process: the input to CONCLUDE, which decides nothing here.

(defpackage #:postal-broker/processes
  (:use #:cl)
  (:import-from #:postal-broker/core/process #:make-observation #:own-pid-namespace-p)
  (:export #:boot #:pid-namespace #:observe))

(in-package #:postal-broker/processes)

(defun boot ()
  "The ID of this boot."
  (with-open-file (stream "/proc/sys/kernel/random/boot_id")
    (read-line stream)))

(defun pid-namespace ()
  "The number of this process's PID namespace. The link reads pid:[NUMBER]."
  (let ((link (sb-posix:readlink "/proc/self/ns/pid")))
    (parse-integer link :start (1+ (position #\[ link)) :end (position #\] link))))

(defun signal-result (pid)
  "How signal 0 to PID goes. Only ESRCH means that no process has the pid. A number that
cannot be a pid is never sent: 0 and below mean groups of processes, and a number beyond
pid_t would reach another process."
  (if (typep pid '(integer 1 #.(1- (expt 2 31))))
      (handler-case (progn (sb-posix:kill pid 0)
                           :delivered)
        (sb-posix:syscall-error (condition)
          (if (= (sb-posix:syscall-errno condition) sb-posix:esrch)
              :no-process
              :failed)))
      :failed))

(defun proc-file (process name)
  "The content of /proc/PROCESS/NAME, or NIL when it cannot be read. A process may choose a
name that is not valid UTF-8, and Linux may cut one off inside a character. Latin-1 reads
any octets, and everything but the name is ASCII."
  (ignore-errors
   (uiop:read-file-string (format nil "/proc/~A/~A" process name) :external-format :latin-1)))

(defun stat (pid)
  "The content of /proc/PID/stat, or NIL when it cannot be read, or when /proc belongs to
another PID namespace than the broker's own: there PID is another process, with a start
time that says nothing about ours."
  (let ((status (proc-file "self" "status")))
    (and status
         (own-pid-namespace-p status)
         (proc-file pid "stat"))))

(defun observe (pid)
  "What there is to see of PID now. The signal comes first: when the process ends in
between, it was there and has no stat, which concludes nothing."
  (let ((signal-result (signal-result pid)))
    (make-observation :boot (boot)
                      :pid-namespace (pid-namespace)
                      :signal-result signal-result
                      :stat (stat pid))))

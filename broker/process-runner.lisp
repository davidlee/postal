;;;; The process runner: one bounded run of a program, for the notifier and the referee.
;;;;
;;;; A run is bounded as a whole. Its two pipes are drained on every pass, whoever fills them, and no
;;;; read waits for an end of file: a descendant that keeps a pipe open after the leader has exited
;;;; ends with the group, at the end of the run. So a run takes the leader's time, or LIMIT, and no more.

(defpackage #:postal-broker/process-runner
  (:use #:cl)
  (:export #:run-program-with-deadline #:+poll-interval+ #:+stdout-limit+ #:+stderr-head-limit+))

(in-package #:postal-broker/process-runner)

(defconstant +poll-interval+ 0.05
  "The most seconds between two looks at a running program, which pipe data and an end cut short.")

(defconstant +stdout-limit+ (* 64 1024)
  "The most octets of stdout that a capturing run keeps. One more ends it with :TOO-LONG.")

(defconstant +stderr-head-limit+ 200
  "The characters of stderr that a capturing run keeps, the first ones.")

(defconstant +read-size+ 4096
  "The octets read from a pipe at a time.")

(defconstant +stderr-head-octets+ (* 4 +stderr-head-limit+)
  "The octets of stderr kept, enough for +STDERR-HEAD-LIMIT+ characters of UTF-8.")

(defstruct (pipe (:constructor make-pipe (stream limit)) (:predicate nil) (:copier nil))
  "One of the program's output pipes, drained into KEPT, the first LIMIT octets of it, or none when
LIMIT is NIL. OVERFLOW says that more arrived."
  (stream nil :read-only t)
  (open-p t :type boolean)
  (limit nil :type (or null fixnum) :read-only t)
  (kept (make-array 0 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0)
   :read-only t)
  (overflow nil :type boolean))

(defun pipe-descriptor (pipe)
  (sb-sys:fd-stream-fd (pipe-stream pipe)))

(defun store-octets (pipe buffer count)
  "Keep the first COUNT octets of BUFFER in PIPE, as far as its limit goes."
  (when (pipe-limit pipe)
    (loop for index below count
          do (if (< (length (pipe-kept pipe)) (pipe-limit pipe))
                 (vector-push-extend (aref buffer index) (pipe-kept pipe))
                 (progn (setf (pipe-overflow pipe) t)
                        (return))))))

(defun drain-pipe (pipe buffer)
  "Read what PIPE has ready, once, and keep it. An end of file or an error closes the pipe's side of
the run: there is nothing more to wait for."
  (let ((count (handler-case
                   (sb-sys:with-pinned-objects (buffer)
                     (sb-posix:read (pipe-descriptor pipe) (sb-sys:vector-sap buffer)
                                    (length buffer)))
                 (sb-posix:syscall-error () 0))))
    (if (zerop count)
        (setf (pipe-open-p pipe) nil)
        (store-octets pipe buffer count))))

(defun serve-pipes (pipes buffer seconds)
  "Wait for at most SECONDS until one of the open PIPES has something to read, and drain what is
ready. Return true if any was ready."
  (let ((open (remove-if-not #'pipe-open-p pipes)))
    (if (null open)
        (progn (sleep seconds) nil)
        (labels ((serve (rest)
                   (if (null rest)
                       (sb-sys:serve-event seconds)
                       (let ((pipe (first rest)))
                         (sb-sys:with-fd-handler ((pipe-descriptor pipe) :input
                                                  (lambda (descriptor)
                                                    (declare (ignore descriptor))
                                                    (drain-pipe pipe buffer)))
                           (serve (rest rest)))))))
          (serve open)))))

(defun decoded-head (octets)
  "The first +STDERR-HEAD-LIMIT+ characters of OCTETS, read as UTF-8, with a replacement for any
octet that is not."
  (let ((text (sb-ext:octets-to-string (coerce octets '(simple-array (unsigned-byte 8) (*)))
                                       :external-format '(:utf-8 :replacement #\?))))
    (subseq text 0 (min (length text) +stderr-head-limit+))))

(defun outcome-of (process)
  "The outcome of a program that has ended: its exit code, or (:SIGNAL n)."
  (if (eq (sb-ext:process-status process) :signaled)
      (list :signal (sb-ext:process-exit-code process))
      (sb-ext:process-exit-code process)))

(defun watch-run (process pipes buffer deadline stop-p stdout)
  "Drain PIPES until PROCESS has ended and what it left is read, or something else ends the run.
Return the outcome."
  (loop
    (let ((alive (sb-ext:process-alive-p process)))
      (serve-pipes pipes buffer +poll-interval+)
      (cond ((pipe-overflow stdout)
             (return :too-long))
            ((not alive)
             (loop while (and (some #'pipe-open-p pipes) (serve-pipes pipes buffer 0)))
             (return (if (pipe-overflow stdout) :too-long (outcome-of process))))
            ((and stop-p (funcall stop-p))
             (return :stopped))
            ((>= (get-internal-real-time) deadline)
             (return :timeout))))))

(defun end-run (process)
  "Kill PROCESS's whole process group, reap its leader, and close its pipes. Nothing here may fail."
  (ignore-errors (sb-ext:process-kill process sb-posix:sigkill :process-group))
  (ignore-errors (sb-ext:process-wait process))
  (ignore-errors (sb-ext:process-close process)))

(defun run-program-with-deadline (program arguments &key directory limit capture stop-p)
  "Run PROGRAM, an absolute path, with ARGUMENTS in DIRECTORY, with no shell and as the leader of a new
process group. Until the leader has ended, LIMIT seconds have passed, or STOP-P, if any, returns true,
drain stdout and stderr together, without blocking. With CAPTURE, keep at most 64 KiB of stdout, and
the first 200 characters of stderr, and go on draining past them; a program that writes more to
stdout is cut short. Without it, discard both. At the end, whatever happened, kill the whole group
with SIGKILL, reap the leader, and close both pipes.
Return three values: the outcome, the stdout octets and the head of stderr as text. The outcome is the
exit code, (:SIGNAL n) for a program that a signal killed, :TIMEOUT, :STOPPED, :START-FAILED when the
program could not be started, or :TOO-LONG."
  (check-type limit real)
  (let ((process (handler-case
                     (sb-ext:run-program program arguments
                                         :search nil :wait nil :input nil :directory directory
                                         :output :stream :error :stream)
                   (error () nil))))
    (if (null process)
        (values :start-failed (make-array 0 :element-type '(unsigned-byte 8)) "")
        (unwind-protect
             (let* ((stdout (make-pipe (sb-ext:process-output process)
                                       (and capture +stdout-limit+)))
                    (stderr (make-pipe (sb-ext:process-error process)
                                       (and capture +stderr-head-octets+)))
                    (buffer (make-array +read-size+ :element-type '(unsigned-byte 8)))
                    (deadline (+ (get-internal-real-time)
                                 (round (* limit internal-time-units-per-second)))))
               (let ((outcome (watch-run process (list stdout stderr) buffer deadline stop-p
                                         stdout)))
                 (values outcome
                         (coerce (pipe-kept stdout) '(simple-array (unsigned-byte 8) (*)))
                         (decoded-head (pipe-kept stderr)))))
          (end-run process)))))

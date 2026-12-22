;;;; The referee's run: one thread for each, which runs the program once and hands its answer back.
;;;;
;;;; This file knows nothing of the broker. The broker resolves the program and the worktree, keeps
;;;; the claims and the threads, and says what an answer does; here the program is run, bounded by
;;;; the process runner, and its result is turned into an answer.

(defpackage #:postal-broker/referee
  (:use #:cl)
  (:import-from #:postal-broker/condition-text #:condition-text)
  (:import-from #:postal-broker/core/fields #:short-id)
  (:import-from #:postal-broker/process-runner #:run-program-with-deadline)
  (:export #:start-referee-run #:run-answer))

(in-package #:postal-broker/referee)

(defun run-answer (outcome stdout)
  "The answer of a run that ended with OUTCOME, that of RUN-PROGRAM-WITH-DEADLINE, and gave STDOUT:
the keys of MAKE-REFEREE-ANSWERED, (:EXIT status :STDOUT octets) or (:FAILURE outcome). NIL for a run
that the stop ended, which answers nothing."
  (case outcome
    (:stopped nil)
    ((:timeout :start-failed :too-long) (list :failure outcome))
    (t (list :exit outcome :stdout stdout))))

(defun run-referee (rally path reference worktree limit stop-p log)
  "Run the referee at PATH once for RALLY, and return its answer (RUN-ANSWER). Its stderr goes only
to LOG."
  (multiple-value-bind (outcome stdout stderr)
      (run-program-with-deadline path (list reference) :directory worktree :limit limit
                                                       :capture t :stop-p stop-p)
    (when (plusp (length stderr))
      (funcall log (format nil "referee of rally ~A: stderr: ~A" (short-id rally) stderr)))
    (run-answer outcome stdout)))

(defun start-referee-run (rally path reference worktree &key limit stop-p answer log start-thread)
  "Start the thread `postal referee <short ID of RALLY>` with START-THREAD, a function of a function
and a name, and return it. It runs the program at PATH, with no shell, with argv PATH and REFERENCE
only, in the directory WORKTREE, with the broker's environment, for at most LIMIT seconds or until
STOP-P returns true. Then it calls ANSWER with the run's answer, or with NIL when it has none: the
stop ended it, or the run failed, which LOG, a function of one line, is told."
  (funcall
   start-thread
   (lambda ()
     (funcall answer
              (handler-case (run-referee rally path reference worktree limit stop-p log)
                (error (condition)
                  (funcall log (format nil "referee of rally ~A: the run failed: ~A"
                                       (short-id rally) (condition-text condition)))
                  nil))))
   (format nil "postal referee ~A" (short-id rally))))

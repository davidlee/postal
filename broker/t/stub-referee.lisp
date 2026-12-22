(in-package #:postal-broker/tests)

;;;; A stub referee and a broker that has it registered (SL-008 PHASE-08). The stub is a shell script
;;;; with files beside it: it records each run, says when the run is ready, waits on a latch, and
;;;; prints the answer that the test has set. Its runs must not overlap, since a run's number is the
;;;; count of the runs recorded.

(defparameter *raiser-turn*
  "{\"turn\": \"raiser\", \"over\": false, \"parties\": [\"raiser\", \"responder\"]}"
  "A good answer of a referee: the raiser's turn, in a rally whose labels are raiser and responder.")

(defstruct (stub-referee (:constructor %make-stub-referee (directory))
                         (:predicate nil) (:copier nil))
  "A stub referee program in DIRECTORY. Run N appends its argv[0], its count of arguments, its first
argument and its working directory to `invocations`, writes its process ID to `ready-N`, waits until
`release-N` or `released` exists, then runs the shell text of the file `behaviour`, if there is one, or
else prints the file `answer` and exits 0."
  (directory nil :type string :read-only t))

(defun stub-file (stub name)
  "The path of the file NAME of STUB."
  (format nil "~A/~A" (stub-referee-directory stub) name))

(defun stub-referee-path (stub)
  (stub-file stub "referee"))

(defun stub-referee-worktree (stub)
  "A directory for the rallies of STUB to run it in. Its name has a space."
  (stub-file stub "work tree"))

(defun (setf stub-referee-answer) (text stub)
  "Make TEXT what the runs of STUB that have not yet printed print."
  (write-file (stub-file stub "answer") text)
  text)

(defun (setf stub-referee-behaviour) (script stub)
  "Make the runs of STUB that have not yet finished run the shell text SCRIPT instead of printing the
answer: a way to exit non-zero, die by a signal or print too much. NIL restores the answer."
  (let ((path (stub-file stub "behaviour")))
    (if script
        (write-file path script)
        (uiop:delete-file-if-exists path))
    script))

(defun make-stub-referee (directory &key latched (answer *raiser-turn*))
  "A stub referee in DIRECTORY, which must be empty, that prints ANSWER. A LATCHED one holds each
run until it is released."
  (let ((stub (%make-stub-referee directory)))
    (write-file (stub-referee-path stub)
                (format nil "#!/bin/sh
dir='~A'
printf '%s\\t%s\\t%s\\t%s\\n' \"$0\" \"$#\" \"$1\" \"$(pwd)\" >> \"$dir/invocations\"
n=$(($(wc -l < \"$dir/invocations\")))
echo $$ > \"$dir/ready\" && mv \"$dir/ready\" \"$dir/ready-$n\"
while [ ! -e \"$dir/release-$n\" ] && [ ! -e \"$dir/released\" ]; do sleep 0.01; done
if [ -e \"$dir/behaviour\" ]; then . \"$dir/behaviour\"; else cat \"$dir/answer\"; fi
" directory))
    (sb-posix:chmod (stub-referee-path stub) #o755)
    (sb-posix:mkdir (stub-referee-worktree stub) #o700)
    (setf (stub-referee-answer stub) answer)
    (unless latched
      (release-referee-runs stub))
    stub))

(defun referee-invocations (stub)
  "One list for each run of STUB so far: its argv[0], its count of arguments, its first argument
and its working directory."
  (let ((path (stub-file stub "invocations")))
    (and (probe-file path)
         (mapcar (lambda (line) (uiop:split-string line :separator '(#\Tab)))
                 (uiop:read-file-lines path)))))

(defun await-referee-run (stub n)
  "Wait until the run N of STUB, counting from 1, is ready. Return its process ID."
  (let ((path (stub-file stub (format nil "ready-~D" n))))
    (wait-until (lambda ()
                  (and (probe-file path)
                       (parse-integer (uiop:read-file-string path) :junk-allowed t))))))

(defun release-referee-run (stub n)
  "Let the run N of STUB answer."
  (write-file (stub-file stub (format nil "release-~D" n))))

(defun release-referee-runs (stub)
  "Let every run of STUB answer, from now on."
  (write-file (stub-file stub "released")))

(defun referee-threads ()
  "The broker's threads that run a referee."
  (threads-of "" "referee"))

(defun ask-referee-effect-p (broker owner effect)
  "Whether CARRY-OUT is called for an :ask-referee: a WHEN of WITH-HELD-CALL."
  (declare (ignore broker owner))
  (eq :ask-referee (first effect)))

(defun process-group-gone-p (pid)
  "Whether no process is left in the group that PID leads."
  (handler-case (progn (sb-posix:kill (- pid) 0) nil)
    (sb-posix:syscall-error () t)))

(defun stub-limits (stub &key (limit 5) (registered t))
  "The keys of MAKE-BROKER that register STUB as \"stub\", with LIMIT seconds for each run. With
REGISTERED NIL, the registry is empty, as after a restart that dropped the name."
  (list :referees (and registered (list (cons "stub" (stub-referee-path stub))))
        :referee-limit limit))

(defun call-with-referee-broker (work &key latched (limit 5))
  "Call WORK with a broker on which the stub referee of a new directory is registered as \"stub\",
with LIMIT seconds for each run, and with the stub. However WORK ends, the broker is stopped first,
which ends and joins its runs, and then every latch is released: a run released first could still
answer while the broker stops."
  (with-temporary-directory (scripts)
    (let ((stub (make-stub-referee scripts :latched latched)))
      (with-broker (broker directory log
                           :limits (stub-limits stub :limit limit))
        (unwind-protect (funcall work broker directory log stub)
          (stop-broker broker)
          (release-referee-runs stub))))))

(defmacro with-referee-broker ((broker directory log stub &rest settings) &body body)
  "Evaluate BODY with a broker on which STUB, a stub referee, is registered as \"stub\". SETTINGS are
those of CALL-WITH-REFEREE-BROKER: :LATCHED and :LIMIT."
  `(call-with-referee-broker (lambda (,broker ,directory ,log ,stub)
                               (declare (ignorable ,broker ,directory ,log ,stub))
                               ,@body)
                             ,@settings))

(defun make-refereed-live (broker directory stub name)
  "A live launch NAME whose worktree is that of STUB."
  (make-live broker directory name :worktree (stub-referee-worktree stub)))

(defun open-refereed (client other)
  "Ask, as CLIENT, for a rally with the launch OTHER refereed by the stub on RV-042, CLIENT the
raiser. Return the answer."
  (ask client "rally-open" "with" (id-text other) "referee" "stub" "ref" "RV-042"
              "mine" "raiser" "theirs" "responder"))

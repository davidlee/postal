;;;; Loaded before the broker's start script, by tests/testing.ts. Each line of the broker's input is a question or an
;;;; order from the test, answered with a line of JSON:
;;;;   attached ID   the instances of the adapters attached to the launch, newest first. Only the broker's memory has them.
;;;;   hang          the broker accepts connections and answers none, until the next line.
;;;; The end of the input ends the broker, at the latest when the test's process ends. So a broker that hangs ends too, which one
;;;; that SIGSTOP has stopped would not.

(require :asdf)

(handler-bind ((warning #'muffle-warning))
  (let ((*standard-output* (make-broadcast-stream)))
    (asdf:load-system "postal-broker")))

(defvar *broker* nil)

(sb-int:encapsulate 'postal-broker/broker:make-broker 'keep
                    (lambda (make-broker &rest arguments)
                      (setf *broker* (apply make-broker arguments))))

(defun say (control &rest arguments)
  (format t "~?~%" control arguments)
  (finish-output))

(defun instances (launch)
  (loop for attachment in (gethash launch (postal-broker/broker::broker-memory *broker*))
        collect (postal-broker/core/protocol:hello-instance
                 (postal-broker/core/attachments:attachment-hello attachment))))

(defun obey (line)
  (sb-thread:with-mutex ((postal-broker/broker::broker-lock *broker*))
    (cond ((string= line "hang")
           (say "{\"hangs\":true}")
           (read-line *standard-input* nil))
          (t
           (say "{\"attached\":[~{\"~A\"~^,~}]}" (instances (subseq line (length "attached "))))))))

(sb-thread:make-thread
 (lambda ()
   (loop for line = (read-line *standard-input* nil)
         while line
         do (obey line))
   (sb-ext:exit :code 99 :abort t)))

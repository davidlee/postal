(in-package #:postal-broker/tests)

;;;; Clients of a launch's socket. None of them waits without a limit.

(defun descriptor-of (socket)
  (sb-bsd-sockets:socket-file-descriptor socket))

(defun connect-client (path)
  "It never waits: when the queue is full, the connection is refused."
  (let ((client (make-instance 'sb-bsd-sockets:local-socket :type :stream)))
    (handler-bind ((error (lambda (condition)
                            (declare (ignore condition))
                            (sb-bsd-sockets:socket-close client))))
      (setf (sb-bsd-sockets:non-blocking-mode client) t)
      (sb-bsd-sockets:socket-connect client path)
      (sb-bsd-sockets:socket-make-stream client :input t :external-format :utf-8 :timeout 10)
      client)))

(defun close-client (client)
  (sb-bsd-sockets:socket-close client :abort t))

(defmacro with-open-client ((client form) &body body)
  `(let ((,client ,form))
     (unwind-protect (progn ,@body)
       (close-client ,client))))

(defmacro with-client ((client path) &body body)
  `(with-open-client (,client (connect-client ,path)) ,@body))

(defun call-with-clients (count path work)
  (let ((clients '()))
    (unwind-protect (progn (loop repeat count do (push (connect-client path) clients))
                           (funcall work clients))
      (mapc #'close-client clients))))

(defmacro with-clients ((clients count path) &body body)
  `(call-with-clients ,count ,path (lambda (,clients) ,@body)))

(defun send (client text)
  "Send TEXT, and return true unless the server closed the connection first."
  (loop with octets = (sb-ext:string-to-octets text :external-format :utf-8)
        with sent = 0
        while (< sent (length octets))
        do (let ((count (handler-case
                            (sb-bsd-sockets:socket-send
                             client (subseq octets sent (min (length octets) (+ sent 65536)))
                             nil :nosignal t :dontwait t)
                          (sb-bsd-sockets:socket-error () (return nil)))))
             (cond (count (incf sent count))
                   ((not (sb-sys:wait-until-fd-usable (descriptor-of client) :output 10 nil))
                    (error "The server reads nothing."))))
        finally (return t)))

(defun send-line (client text)
  (send client (format nil "~A~%" text)))

(defun receive (client)
  "The next line, or what there is of it before the end, or :END."
  (handler-case (values (read-line (sb-bsd-sockets:socket-make-stream client) nil :end))
    (sb-int:simple-stream-error () :end)))     ; reset, because the server left octets unread

(defun refused-p (client code)
  "Whether CLIENT gets the error CODE and then the end."
  (and (search (format nil "\"code\":~S" code) (receive client))
       (eq :end (receive client))))

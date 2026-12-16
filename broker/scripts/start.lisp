;;;; Start the broker that the environment describes: docs/development.md names the variables.
;;;;
;;;;   sbcl --noinform --non-interactive --load broker/scripts/start.lisp
;;;;
;;;; Not with --script: then SBCL ends quietly, with exit 0, when nobody reads its output any more.

(require :asdf)

(handler-bind ((warning #'muffle-warning)) ; libraries that define a thing twice
  (let ((*standard-output* (make-broadcast-stream)))
    (asdf:load-system "postal-broker")))

(uiop:symbol-call '#:postal-broker/main '#:main)

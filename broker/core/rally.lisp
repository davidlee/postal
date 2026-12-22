;;;; Rallies: the view of one that the rules read. Pure, without a clock: ages come as numbers.
;;;; It may use wakes.lisp and never mail.lisp, which calls it. It holds no rules yet.

(defpackage #:postal-broker/core/rally
  (:use #:cl)
  (:export #:make-stop-attempt #:stop-attempt-id #:stop-attempt-hold #:stop-attempt-generation
           #:stop-attempt-age #:stop-attempt-outcome
           #:make-rally-party #:rally-party-launch #:rally-party-name #:rally-party-opener-p
           #:rally-party-label #:rally-party-act-age #:rally-party-turn-age
           #:rally-party-holder-attempt
           #:make-rally-view #:rally-view-id #:rally-view-state #:rally-view-referee
           #:rally-view-reference #:rally-view-round-limit #:rally-view-passes
           #:rally-view-holder #:rally-view-parties #:rally-view-notice #:rally-view-notice-age
           #:rally-view-notice-seen-p #:rally-view-stop-allowed-since-notice-p
           #:rally-view-refusals #:rally-view-nudges #:rally-view-asked #:rally-view-answered
           #:rally-view-answered-age #:rally-view-ask-again-p #:rally-view-faults))

(in-package #:postal-broker/core/rally)

(defstruct (stop-attempt (:predicate nil) (:copier nil))
  "A stop attempt of a rally's holder. HOLD is the rally's passes when it began, GENERATION its
target, AGE the seconds since it began, OUTCOME NIL while it is unresolved."
  (id (error "ID is required.") :type string :read-only t)
  (hold (error "HOLD is required.") :type (integer 0) :read-only t)
  (generation nil :type (or null integer) :read-only t)
  (age (error "AGE is required.") :type real :read-only t)
  (outcome nil :type (member nil :refused :allowed) :read-only t))

(defstruct (rally-party (:predicate nil) (:copier nil))
  "One of a rally's two launches. ACT-AGE is the seconds since its last act, TURN-AGE those since
the launch's last turn start. HOLDER-ATTEMPT is the oldest unresolved stop attempt of the current
hold, else the latest of it, and only for the holder."
  (launch (error "LAUNCH is required.") :type string :read-only t)
  (name (error "NAME is required.") :type string :read-only t)
  (opener-p (error "OPENER-P is required.") :type boolean :read-only t)
  (label nil :type (or null string) :read-only t)
  (act-age nil :type (or null real) :read-only t)
  (turn-age nil :type (or null real) :read-only t)
  (holder-attempt nil :type (or null stop-attempt) :read-only t))

(defstruct (rally-view (:predicate nil) (:copier nil))
  "A rally as the rules read it, in the transaction of the change. NOTICE is the delivery of the
latest turn notice N, NOTICE-AGE its seconds. NOTICE-SEEN-P: its wake was seen, or it was
acknowledged. STOP-ALLOWED-SINCE-NOTICE-P: the holder's stop attempt was allowed after N."
  (id (error "ID is required.") :type string :read-only t)
  (state (error "STATE is required.") :type (member :binding :open :paused :stalled :ended)
                                      :read-only t)
  (referee nil :type (or null string) :read-only t)
  (reference nil :type (or null string) :read-only t)
  (round-limit (error "ROUND-LIMIT is required.") :type (integer 1) :read-only t)
  (passes 0 :type (integer 0) :read-only t)
  (holder nil :type (or null string) :read-only t)
  (parties '() :type list :read-only t)
  (notice nil :type (or null string) :read-only t)
  (notice-age nil :type (or null real) :read-only t)
  (notice-seen-p nil :type boolean :read-only t)
  (stop-allowed-since-notice-p nil :type boolean :read-only t)
  (refusals 0 :type (integer 0) :read-only t)
  (nudges 0 :type (integer 0) :read-only t)
  (asked 0 :type (integer 0) :read-only t)
  (answered 0 :type (integer 0) :read-only t)
  (answered-age nil :type (or null real) :read-only t)
  (ask-again-p nil :type boolean :read-only t)
  (faults 0 :type (integer 0) :read-only t))

;;; check-a-bound-run-journals-the-error-the-recorder-captured.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The journal is the one road of the records of a run, and the
;; flight recorder does not build a second one: when a run is bound
;; around a signal, the recorder writes one `error' event into the
;; journal of that run beside the trace of the spool.  An error of a
;; process sentinel that outlived its turn has no run to name, and
;; the spool is its whole road.

;; Two things are checked here.
;;
;; 1. A synchronous error inside a bound session is journaled as an
;;    `error' event that carries the payload of the signal.
;; 2. The spool holds the same trace: both roads, one truth.

;; Exit codes: 0 -- the bound run journals the error; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-debug)
(require 'yeah-session)
(require 'yeah-todo)

(let ((root (make-temp-file "yeah-debug-journal" t))
      (spool (make-temp-file "yeah-debug-spool" t))
      (failures nil)
      (session nil)
      (records nil))
  (let ((yeah-session--root root)
        (yeah-debug-directory spool))
    (setq session (yeah-session-open "flight-recorder" root))
    (yeah-debug-record-on)
    (yeah-todo-with-session session
      (condition-case nil
          (signal 'error (list "the journaled error"))
        (error nil)))
    (yeah-debug-record-off)
    (setq records (yeah-session-records session)))
  (let ((errors
         (cl-remove-if-not
          (lambda (record)
            (equal "error" (plist-get record :type)))
          records)))
    (unless (= 1 (length errors))
      (push (format "the bound run holds %d error events, not one"
                    (length errors))
            failures))
    (dolist (record errors)
      (unless (string-match-p "the journaled error"
                              (plist-get record :payload))
        (push "the error event carries no payload of the signal"
              failures))))
  (let* ((yeah-debug-directory spool)
         (files (yeah-debug--spool-files)))
    (unless (and files
                 (string-match-p
                  "the journaled error"
                  (apply #'concat (mapcar #'yeah-debug--read-file files))))
      (push "the spool holds no trace of the journaled error"
            failures)))
  (dolist (failure failures)
    (message "flight-recorder-journal: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-bound-run-journals-the-error-the-recorder-captured.el ends here

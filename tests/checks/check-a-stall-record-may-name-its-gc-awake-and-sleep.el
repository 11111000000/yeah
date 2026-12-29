;;; check-a-stall-record-may-name-its-gc-awake-and-sleep.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The mobile fork names a survived stall with a breakdown: the seconds
;; the silence spent in the garbage collector (`:gc_s'), the seconds the
;; system was awake (`:awake_s') and the seconds it slept (`:sleep_s').
;; The session of 2026-12-30 measured the defect: the schema of
;; `main-thread-stall' knew only `:duration_ms', so the fork's richer
;; record was refused, the refresh timer swallowed the error, and the
;; journal stopped updating on its own.  The schema accepts the
;; breakdown as optional fields; the duration stays required.

;; Exit codes: 0 -- the diagnostic record is accepted whole; 1 -- not.

;;; Code:

(require 'cl-lib)
(require 'yeah-events)
(require 'yeah-session)

(let* ((failures nil)
       (root (make-temp-file "yeah-stall-schema-" t))
       (session (yeah-session-open "stall-schema" root)))
  (unwind-protect
      (condition-case err
          (progn
            (yeah-events-write session "main-thread-stall"
                               :duration_ms 3000 :gc_s 1 :awake_s 2 :sleep_s 1)
            (let ((record
                   (car (cl-remove-if-not
                         (lambda (r)
                           (equal "main-thread-stall" (plist-get r :type)))
                         (yeah-session-records session)))))
              (unless record
                (push "the stall record was not written" failures))
              (dolist (field '(:duration_ms :gc_s :awake_s :sleep_s))
                (unless (plist-member record field)
                  (push (format "the stall record lost %s" field)
                        failures)))))
        (error
         (push (format "the stall diagnostic was refused: %s"
                       (error-message-string err))
               failures)))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "stall-schema: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-a-stall-record-may-name-its-gc-awake-and-sleep.el ends here

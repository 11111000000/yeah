;;; check-the-journal-closes-its-live-run-honestly.el --- the close is honest -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The screenshots of 2026-12-13 showed a session updated four days
;; ago that still read "running" in the list of sessions: the journal
;; of the attached placement ended mid-run, because closing the
;; journal told the driver nothing and the driver had no close at
;; all.  This check holds the honest close: closing the journal of a
;; live run cancels the run and names the reason, so the journal ends
;; with a cancel record and the projection reads cancelled -- and a
;; session that still reads running in the list or the sidebar names
;; the question its record cannot answer.
;;
;; The verdict is decided by construction: the control of the claim
;; makes the close cancel nothing, and the check then fails by its
;; own assertion, because the live run outlives its journal in
;; silence.
;;
;; Exit codes: 0 -- the close is honest; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-control)
(require 'yeah-product)
(require 'yeah-session-list)
(require 'yeah-sidebar)
(require 'yeah-ui)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defvar yeah-check--cancels nil
  "The cancel calls the fake control recorded.")

(defun yeah-check--driver ()
  "Return the attached driver over a fake control."
  (yeah-product--driver :fake-control))

(let* ((control (yeah-control--make))
       (cancels nil))
  (cl-letf (((symbol-function 'yeah-control-cancel)
             (lambda (_control reason) (push reason cancels))))
    ;; a live run: the close cancels it and names the reason
    (setf (yeah-control-active-turn control) 'fake-live-turn)
    (let ((journal (yeah-journal-open
                    (yeah-product--driver control)
                    (list :session (list :title "t" :project "")
                          :status (list :state 'running)
                          :blocks nil :pending-approvals nil
                          :pending-inputs nil
                          :usage (list :reported-p nil))
                    "*Yeah honest close*")))
      (yeah-journal-close journal))
    (unless (equal '("the journal closed") cancels)
      (push "the close of a live journal did not cancel the run with its reason"
            yeah-check--failures))
    ;; a journal without a live run cancels nothing
    (setf (yeah-control-active-turn control) nil)
    (let ((journal (yeah-journal-open
                    (yeah-product--driver control)
                    (list :session (list :title "t" :project "")
                          :status (list :state 'completed)
                          :blocks nil :pending-approvals nil
                          :pending-inputs nil
                          :usage (list :reported-p nil))
                    "*Yeah quiet close*")))
      (yeah-journal-close journal))
    (unless (equal '("the journal closed") cancels)
      (push "the close of a quiet journal touched the control"
            yeah-check--failures))))

;; a cancel record projects the state a list can trust
(let* ((view (yeah-ui-view
              (list (list :type "user-message" :id 1 :payload "hello")
                    (list :type "cancel" :id 2 :payload "the journal closed"))))
       (state (plist-get (plist-get view :status) :state)))
  (unless (eq state 'cancelled)
    (push "a journal that ends with a cancel record does not read cancelled"
          yeah-check--failures)))

;; the list and the sidebar name the question a running record cannot answer
(let* ((entry (yeah-session-list--entry
               (list :id "one" :title "t" :status 'running :mtime nil)))
       (status (aref (cadr entry) 2))
       (echo (get-text-property 0 'help-echo status)))
  (unless (and (stringp echo)
               (string-match-p "may be dead" echo))
    (push "a running session in the list does not name its limit"
          yeah-check--failures)))
(let* ((line (yeah-sidebar--line
              (list :id "one" :title "t" :status 'running :mtime nil) nil))
       (found nil))
  (dotimes (i (length line))
    (let ((echo (get-text-property i 'help-echo line)))
      (when (and (stringp echo) (string-match-p "may be dead" echo))
        (setq found t))))
  (unless found
    (push "a running session in the sidebar does not name its limit"
          yeah-check--failures)))

(dolist (failure yeah-check--failures)
  (message "journal-closes-honestly: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0)))

;;; check-the-journal-closes-its-live-run-honestly.el ends here

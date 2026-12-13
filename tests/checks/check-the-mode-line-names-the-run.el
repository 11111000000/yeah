;;; check-the-mode-line-names-the-run.el --- the mode line names the run -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The screenshots of 2026-12-13 showed every Yeah window wearing the
;; default Emacs mode line -- "U:**- *Yeah* Bot..." -- with no state,
;; no model and no usage, while the header line carried everything at
;; once and overflowed.  This check holds the division of the
;; surfaces: the mode line of a journal names the run -- the state,
;; the model and the human token usage, and the live indicator with
;; its elapsed time while the run is alive -- and the compose,
;; approval and session-list windows name themselves too.
;;
;; The verdict is decided by construction: the control of the claim
;; turns the mode line of every journal window into a star, and the
;; check then fails by its own assertion, because no state, model or
;; usage can be read there.
;;
;; Exit codes: 0 -- every Yeah window names its run; 1 -- one does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval-ui)
(require 'yeah-compose)
(require 'yeah-journal)
(require 'yeah-mode-line)
(require 'yeah-session-list)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defvar yeah-check--driver
  (list :ask (lambda (&rest _) t)
        :steer (lambda (&rest _) t)
        :cancel (lambda (&rest _) t)
        :capabilities '(:ask :steer :cancel))
  "The idle driver of the check's journal.")

(defun yeah-check--flat (parts)
  "Return the visible text of a mode-line PARTS list."
  (mapconcat (lambda (part)
               (if (stringp part) (substring-no-properties part) ""))
             parts ""))

(defun yeah-check--journal-mode-line (view)
  "Open a journal for VIEW and return its mode line as text."
  (let ((journal (yeah-journal-open yeah-check--driver view
                                    "*Yeah mode-line check*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (yeah-check--flat (yeah-journal--mode-line)))
      (yeah-journal-close journal))))

(let* ((running (list :session
                      (list :title "t" :project "" :placement "attached"
                            :profile "build" :model "glm-5.3-flash")
                      :status (list :state 'running)
                      :blocks nil :pending-approvals nil :pending-inputs nil
                      :usage (list :input 1719980 :output 527244
                                   :reported-p t)))
       (running-line (yeah-check--journal-mode-line running))
       (done (let ((copy (copy-tree running)))
               (setf (plist-get copy :status)
                     (plist-put (plist-get copy :status) :state 'completed))
               copy))
       (done-line (yeah-check--journal-mode-line done))
       (live-line (yeah-check--flat
                   (yeah-mode-line-journal
                    (list :status (list :state 'running)
                          :session (list :model "glm")
                          :usage (list :reported-p nil))
                    "-" "0:00"))))
  (unless (string-match-p "running" running-line)
    (push "the mode line of a running journal lost the state"
          yeah-check--failures))
  (unless (string-match-p "glm-5.3-flash" running-line)
    (push "the mode line of a journal lost the model" yeah-check--failures))
  (unless (string-match-p "1.7M in / 527K out" running-line)
    (push "the mode line of a journal lost the human usage"
          yeah-check--failures))
  (unless (string-match-p "completed" done-line)
    (push "the mode line of a completed journal lost the state"
          yeah-check--failures))
  (unless (string-match-p "0:00" live-line)
    (push "the live indicator of a run does not carry its elapsed time"
          yeah-check--failures))
  ;; the other Yeah windows name themselves in the mode line
  (with-temp-buffer (yeah-compose-mode)
    (unless (string-match-p "compose" (format "%s" mode-line-format))
      (push "the composer window does not name itself" yeah-check--failures)))
  (with-temp-buffer (yeah-approval-mode)
    (unless (string-match-p "approval" (format "%s" mode-line-format))
      (push "the approval window does not name itself" yeah-check--failures)))
  (with-temp-buffer (yeah-session-list-mode)
    (unless (string-match-p "sessions" (format "%s" mode-line-format))
      (push "the session list window does not name itself"
            yeah-check--failures))))

(dolist (failure yeah-check--failures)
  (message "mode-line-names: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0)))

;;; check-the-mode-line-names-the-run.el ends here

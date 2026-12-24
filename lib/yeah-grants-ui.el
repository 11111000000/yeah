;;; yeah-grants-ui.el --- the ledger of the standing grants -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A grant the person gave is a rule that stands until somebody takes
;; it back.  This module is the ledger of those rules: it names every
;; allow rule that decides now -- the action, the resource, the scope
;; and the carrier that holds it -- and its keys take the rules back.
;; The retract itself is `yeah-perm-rules-retract'; the view only
;; reads the rules and calls it.
;;
;; The revoke is a decision of the person, so it is recorded: the
;; journal of the session the ledger was opened from carries a
;; `permission-revoke' event with the action, the resource and the
;; count of what was taken back.  A ledger opened outside a journal
;; retracts without a record rather than inventing a session for it.
;;
;; The view is a visitor in the shape of the approval question: it
;; opens in a bottom window of its own and the layout the person was
;; reading stays exactly where it was.

;;; Code:

(require 'cl-lib)
(require 'yeah-events)
(require 'yeah-faces)
(require 'yeah-mode-line)
(require 'yeah-perm)

(defgroup yeah-grants-ui nil
  "The ledger of the permission grants of the person."
  :group 'yeah)

(defvar yeah-grants-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map "r" #'yeah-grants-ui-revoke-at-point)
    (define-key map "R" #'yeah-grants-ui-revoke-action-at-point)
    (define-key map "g" #'yeah-grants-ui-refresh)
    map)
  "Keymap for `yeah-grants-mode'.")

(define-derived-mode yeah-grants-mode special-mode "Yeah-Grants"
  "Read and take back the standing grants of Yeah."
  (setq-local mode-line-format (yeah-mode-line-plain "grants"))
  (setq-local buffer-read-only t))

(defvar-local yeah-grants-ui--session nil
  "The session whose journal records the revokes of this ledger, or nil.
The session is captured when the ledger opens: the journal the person
was reading is the journal that carries the record of what the person
did.  A ledger opened outside a journal retracts without a record
rather than inventing a session for it.")

(defun yeah-grants-ui--capture-session ()
  "Return the session of the current Yeah journal, or nil.
The control of the attached placement holds the session, and the
journal buffer of a session carries that control.  The functions are
named by symbol and guarded by `fboundp' and `boundp': this module
holds the ledger, not the placement, and a kernel that runs without
the product layer still opens the ledger."
  (when (derived-mode-p 'yeah-journal-mode)
    (when-let* ((control (and (boundp 'yeah-product--control)
                              yeah-product--control)))
      (when (fboundp 'yeah-control-session)
        (yeah-control-session control)))))

(defun yeah-grants-ui--grant-at-point ()
  "Return the grant at point as a plist, or nil."
  (get-text-property (point) 'yeah-grant))

(defun yeah-grants-ui--grant-line (grant)
  "Return the line that names GRANT."
  (let* ((rule (plist-get grant :rule))
         (scope (or (plist-get rule :scope) 'unscoped)))
    (propertize
     (format "  %s  ·  %s  ·  %s  ·  %s\n"
             (plist-get rule :action)
             (plist-get rule :resource)
             (yeah-perm-scope-name scope)
             (plist-get grant :origin))
     'yeah-grant grant)))

(defun yeah-grants-ui--render ()
  "Render the ledger into the current buffer."
  (let ((inhibit-read-only t))
    (erase-buffer)
    (insert (propertize "Yeah grants" 'face 'mode-line-emphasis)
            "  "
            (propertize "the allow rules that stand now"
                        'face 'yeah-faces-metadata)
            "\n\n")
    (condition-case err
        (let ((grants (yeah-perm-grants)))
          (if (null grants)
              (insert (propertize "No grant stands: every question asks.\n"
                                  'face 'yeah-faces-metadata))
            (dolist (grant grants)
              (insert (yeah-grants-ui--grant-line grant)))))
      (error
       (insert (propertize
                (format "The rules cannot be read: %s\n"
                        (error-message-string err))
                'face 'yeah-faces-error))))
    (insert "\n")
    (insert (propertize
             "r  take back the grant at point   ·   R  take back every grant of its action   ·   g  refresh"
             'face 'help-key-binding))
    (insert "\n")
    (goto-char (point-min))))

(defun yeah-grants-ui--record (action resource count)
  "Record the retract of ACTION and RESOURCE with COUNT rules.
The record goes to the journal of the session the ledger was opened
from, when there is one; a ledger that was opened outside a journal
writes nothing instead of choosing a journal for the person."
  (when yeah-grants-ui--session
    (apply #'yeah-events-write yeah-grants-ui--session
           "permission-revoke"
           :action action
           :count count
           (when resource (list :resource resource)))))

(defun yeah-grants-ui--retract (action &optional resource)
  "Take back the allow rules of ACTION, narrowed by RESOURCE.
The retract runs through `yeah-perm-rules-retract', the record goes to
the journal of the session the ledger was opened from, and the view
reads the rules again."
  (let ((retracted (yeah-perm-rules-retract action resource)))
    (if (null retracted)
        (message "Yeah: no grant of %s stands" action)
      (yeah-grants-ui--record action resource (length retracted))
      (message "Yeah: took back %d grant(s) of %s"
               (length retracted) action)))
  (yeah-grants-ui--render))

(defun yeah-grants-ui-revoke-at-point ()
  "Take back the grant at point."
  (interactive)
  (let ((grant (yeah-grants-ui--grant-at-point)))
    (if (and grant (plist-get grant :rule))
        (let ((rule (plist-get grant :rule)))
          (yeah-grants-ui--retract (plist-get rule :action)
                                   (plist-get rule :resource)))
      (user-error "No grant at point"))))

(defun yeah-grants-ui-revoke-action-at-point ()
  "Take back every grant of the action at point."
  (interactive)
  (let ((grant (yeah-grants-ui--grant-at-point)))
    (if (and grant (plist-get grant :rule))
        (let ((rule (plist-get grant :rule)))
          (yeah-grants-ui--retract (plist-get rule :action)))
      (user-error "No grant at point"))))

(defun yeah-grants-ui-refresh ()
  "Read the rules again and redraw the ledger."
  (interactive)
  (setq yeah-perm--grant-count nil)
  (yeah-grants-ui--render))

;;;###autoload
(defun yeah-grants-ui-open ()
  "Open the ledger of the standing grants.
The ledger names every allow rule that stands -- the action, the
resource, the scope and the carrier that holds it -- and its keys
take the rules back: `r' takes the grant at point, `R' every grant of
its action.  The ledger opens in a bottom window of its own: the
layout the person was reading stays where it was."
  (interactive)
  (let* ((session (yeah-grants-ui--capture-session))
         (buffer (get-buffer-create "*Yeah Grants*")))
    (with-current-buffer buffer
      (unless (derived-mode-p 'yeah-grants-mode)
        (yeah-grants-mode))
      (setq yeah-grants-ui--session session)
      (setq yeah-perm--grant-count nil)
      (yeah-grants-ui--render))
    (select-window
     (display-buffer buffer
                     '(display-buffer-in-side-window
                       (side . bottom)
                       (window-height . fit-window-to-buffer))))
    buffer))

(provide 'yeah-grants-ui)
;;; yeah-grants-ui.el ends here

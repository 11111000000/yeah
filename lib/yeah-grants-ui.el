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
;; allow rule that decides now -- the action, the resource and the
;; carrier that holds it -- and its rows take the rules back.  The
;; retract itself is `yeah-perm-rules-retract'; the view only reads the
;; rules and calls it.
;;
;; A row is one grant in one carrier, and the row takes back that
;; grant and no other: it answers RET, a tap and a stylus press.  The
;; first version drew plain lines for a keyboard alone and took the
;; rules of one (ACTION RESOURCE) out of every carrier at once: on a
;; phone, where no keyboard is, the ledger could not take back a grant
;; at all, and the key that could have took too much.
;;
;; The revoke is a decision of the person, so it is recorded: the
;; journal of the session the ledger was opened from carries a
;; `permission-revoke' event with the action, the resource and the
;; count of what was taken back.  A ledger opened outside a journal
;; retracts without a record rather than inventing a session for it.
;;
;; The view is a visitor in the shape of the approval question
;; (`yeah-layout-show-question'): it takes the window of a question
;; that waits and a bottom window of its own otherwise, and the layout
;; the person was reading stays exactly where it was.  On `q' the
;; window goes back to the question that waits.

;;; Code:

(require 'cl-lib)
(require 'yeah-i18n)
(require 'yeah-events)
(require 'yeah-faces)
(require 'yeah-layout)
(require 'yeah-approval-ui)
(require 'yeah-mode-line)
(require 'yeah-perm)

(defgroup yeah-grants-ui nil
  "The ledger of the permission grants of the person."
  :group 'yeah)

(defconst yeah-grants-ui-buffer "*Yeah Grants*"
  "The buffer of the ledger of the grants.")

(defvar yeah-grants-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map "r" #'yeah-grants-ui-revoke-at-point)
    (define-key map "R" #'yeah-grants-ui-revoke-action-at-point)
    (define-key map "g" #'yeah-grants-ui-refresh)
    (define-key map "q" #'yeah-grants-ui-close)
    map)
  "Keymap for `yeah-grants-mode'.")

(define-derived-mode yeah-grants-mode special-mode "Yeah-Grants"
  "Read and take back the standing grants of Yeah."
  (setq-local mode-line-format (yeah-mode-line-plain (yeah-tr "grants")))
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

(defun yeah-grants-ui--grant-of-press ()
  "Return the grant of the row at point, or of the row of a tap.
A tap names its place by its event: the finger of a phone does not
move point, and a tap past the last word of a row is a tap on the
row (`yeah-faces-row-value')."
  (yeah-faces-row-value
   (if (mouse-event-p last-input-event)
       (posn-point (event-start last-input-event))
     (point))
   'yeah-grant))

(defun yeah-grants-ui--row (grant)
  "Return the row that names GRANT: one grant, as one pressed thing.
The road of the press is `yeah-faces-pressable`; the row carries its
grant as a text property, and the command finds it where the press
landed."
  (let ((rule (plist-get grant :rule)))
    (concat
     (yeah-faces-pressable
      (format "%s  ·  %s  ·  %s"
              (plist-get rule :action)
              (plist-get rule :resource)
              (plist-get grant :origin))
      #'yeah-grants-ui-revoke-at-point
      nil 'yeah-grant grant)
     "\n")))

(defun yeah-grants-ui--render ()
  "Render the ledger into the current buffer."
  (let ((inhibit-read-only t))
    (erase-buffer)
    (insert (propertize (yeah-tr "Yeah grants") 'face 'mode-line-emphasis)
            "  "
            (propertize (yeah-tr "the allow rules that stand now")
                        'face 'yeah-faces-metadata)
            "\n\n")
    (condition-case err
        (let ((grants (yeah-perm-grants)))
          (if (null grants)
              (insert (propertize (yeah-tr "No grant stands: every question asks.\n")
                                  'face 'yeah-faces-metadata))
            (dolist (grant grants)
              (insert (yeah-grants-ui--row grant)))))
      (error
       (insert (propertize
                (yeah-tr "The rules cannot be read: %s\n"
                        (error-message-string err))
                'face 'yeah-faces-error))))
    (insert "\n")
    (insert (propertize
             (yeah-tr "take back: RET or tap on a grant   ·   R  every grant of its action   ·   g  refresh   ·   q  close")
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

(defun yeah-grants-ui--retract (action &optional resource origin)
  "Take back the allow rules of ACTION, narrowed by RESOURCE and ORIGIN.
The retract runs through `yeah-perm-rules-retract', the record goes to
the journal of the session the ledger was opened from, and the view
reads the rules again.  ORIGIN names the one carrier the grant came
from: a row takes back its own grant."
  (let ((retracted (yeah-perm-rules-retract action resource origin)))
    (if (null retracted)
        (message (yeah-tr "Yeah: no such grant stands any more"))
      (yeah-grants-ui--record action resource (length retracted))
      (message (yeah-tr "Yeah: took back %d grant(s) of %s"
                        (length retracted) action))))
  (yeah-grants-ui--render))

(defun yeah-grants-ui-revoke-at-point ()
  "Take back the grant of the row at point, or of the row of a tap.
The row is one grant in one carrier, and that grant is what goes: the
same action in another carrier stands."
  (interactive)
  (let* ((grant (yeah-grants-ui--grant-of-press))
         (rule (and grant (plist-get grant :rule))))
    (unless rule
      (user-error (yeah-tr "No grant here")))
    (yeah-grants-ui--retract (plist-get rule :action)
                             (plist-get rule :resource)
                             (plist-get grant :origin))))

(defun yeah-grants-ui-revoke-action-at-point ()
  "Take back every grant of the action of the row at point.
Every carrier and every resource of the action go together.  The road
of the keyboard alone, and it is not a button: a tap takes back one
grant, never a family."
  (interactive)
  (let* ((grant (yeah-grants-ui--grant-of-press))
         (rule (and grant (plist-get grant :rule))))
    (unless rule
      (user-error (yeah-tr "No grant here")))
    (yeah-grants-ui--retract (plist-get rule :action))))

(defun yeah-grants-ui-refresh ()
  "Read the rules again and redraw the ledger."
  (interactive)
  (yeah-perm-grants-invalidate)
  (yeah-grants-ui--render))

(defun yeah-grants-ui--show (buffer)
  "Show the ledger BUFFER through the road of the visitor.
The window of a question that waits is taken when there is one, and a
bottom window of its own is opened otherwise; the selection moves into
it either way.  Return the window."
  (let ((window (yeah-layout-question-window)))
    (if window
        (progn
          (set-window-buffer window buffer)
          (select-window window)
          window)
      (yeah-layout-show-question buffer t)
      (yeah-layout-question-window))))

(defun yeah-grants-ui-close ()
  "Close the ledger, and give its window back to the question that waits.
The ledger is a visitor that sat in the window of a question
\(`yeah-approval-ui-restore'): when it goes, the question that still
waits is shown again in that window, and no question waiting -- the
window goes away and the layout the person had returns.  A person is
never left with a blinking mode line and no question to answer."
  (interactive)
  (unless (derived-mode-p 'yeah-grants-mode)
    (user-error (yeah-tr "Not in the ledger of the grants")))
  ;; the window of the ledger is named before the buffer goes
  (let ((window (cl-find-if
                 (lambda (candidate)
                   (and (window-live-p candidate)
                        (eq (window-buffer candidate) (current-buffer))))
                 (window-list)))
        (buffer (current-buffer)))
    (when (buffer-live-p buffer)
      (kill-buffer buffer))
    (cond
     ;; the ledger sat in a question window, alone or beside a question
     ((and window (window-parameter window 'yeah-question))
      (yeah-approval-ui-restore window))
     ;; shown in an ordinary window: nothing is restored there
     (window nil)
     (t nil))))

(defun yeah-grants-ui-open ()
  "Open the ledger of the standing grants.
The ledger names every allow rule that stands -- the action, the
resource and the carrier that holds it -- as one button a row: RET, a
tap or a stylus press takes that grant back, and the same grant in
another carrier stands.  `R' takes back every grant of the action of
the row, and `q' closes the ledger.  The ledger is a visitor: it takes
the window of a question that waits and a bottom window of its own
otherwise, and the layout the person was reading stays where it was."
  (interactive)
  (let ((buffer (get-buffer-create yeah-grants-ui-buffer)))
    (with-current-buffer buffer
      (unless (derived-mode-p 'yeah-grants-mode)
        (yeah-grants-mode))
      (setq yeah-grants-ui--session (yeah-grants-ui--capture-session))
      (yeah-perm-grants-invalidate)
      (yeah-grants-ui--render))
    (yeah-grants-ui--show buffer)
    buffer))

(provide 'yeah-grants-ui)
;;; yeah-grants-ui.el ends here

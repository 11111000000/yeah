;;; yeah-mode-line.el --- the pulse of a Yeah session -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The mode line of a Yeah window is the pulse of the run: while the
;; header line carries the identity of the conversation, the mode line
;; carries what is happening -- the live indicator and its elapsed
;; time, the state of the run, the standing grants, the model and the
;; token usage in human units.  With a width, the pulse is composed
;; the way NANO composes a line: the state reads first, in the color
;; of its criticality and strong, and the metrics stand at the right
;; edge.  Every formatter here is a pure function of its arguments:
;; no buffer is read, no state is held, so a check can hold the shape
;; without a window and the mode line of a window stays cheap to
;; redraw.

;;; Code:

(require 'cl-lib)
(require 'yeah-i18n)

(defun yeah-mode-line--format-count (count)
  "Return COUNT as a human token count: 1.2K, 3.4M."
  (cond
   ((not (numberp count)) "?")
   ((>= count 1000000) (format "%.1fM" (/ count 1000000.0)))
   ((>= count 10000) (format "%.0fK" (/ count 1000.0)))
   ((>= count 1000) (format "%.1fK" (/ count 1000.0)))
   (t (format "%d" count))))

(defun yeah-mode-line--usage (usage)
  "Return the USAGE plist as a human one-liner."
  (let ((reported (plist-get usage :reported-p))
        (input (plist-get usage :input))
        (output (plist-get usage :output)))
    (if reported
        (yeah-tr "%s in / %s out"
                (yeah-mode-line--format-count input)
                (yeah-mode-line--format-count output))
      (yeah-tr "usage unknown"))))

(defun yeah-mode-line--state-word (state)
  "Return the display word of STATE in the language of the person.
The states are a closed vocabulary: every word is a literal key of
the catalog, so the audit names them all; a state outside the
vocabulary answers its own name -- the machine vocabulary,
untranslated.  STATE may be a symbol or its name as a string: the
service road spells its states as strings."
  (pcase (if (stringp state) (intern state) state)
    ('idle (yeah-tr "idle"))
    ('deciding (yeah-tr "deciding"))
    ('post-decide (yeah-tr "post-decide"))
    ('awaiting-tool (yeah-tr "awaiting-tool"))
    ('awaiting-user-permission (yeah-tr "awaiting-user-permission"))
    ('awaiting-approval (yeah-tr "awaiting-approval"))
    ('accumulating (yeah-tr "accumulating"))
    ('compacting (yeah-tr "compacting"))
    ('blocked-on-rate (yeah-tr "blocked-on-rate"))
    ('interrupted (yeah-tr "interrupted"))
    ('completed (yeah-tr "completed"))
    ('handed-off (yeah-tr "handed-off"))
    ('failed (yeah-tr "failed"))
    ;; The session-list statuses share the word road: a journal ends
    ;; in one of these, and the person reads the same language there.
    ('error (yeah-tr "error"))
    ('unfinished (yeah-tr "unfinished"))
    ('cancelled (yeah-tr "cancelled"))
    ('unknown (yeah-tr "unknown"))
    ('cancelling (yeah-tr "cancelling"))
    ('running (yeah-tr "running"))
    (_ (format "%s" (or state "idle")))))

(defun yeah-mode-line--state-face (state)
  "Return the semantic face of STATE."
  (cond
   ((memq state '(running awaiting-approval)) 'yeah-faces-running)
   ((eq state 'completed) 'yeah-faces-success)
   ((memq state '(error unfinished cancelled)) 'yeah-faces-warning)
   (t 'yeah-faces-metadata)))

(defconst yeah-mode-line--state-icons
  '((running . running)
    (awaiting-approval . pending)
    (completed . success)
    (error . error)
    (unfinished . warning)
    (cancelled . warning))
  "The decoration kind of every pulse state that carries an icon.
A state that names no kind reads as text alone: the idle and the
unknown stay quiet.")

(defconst yeah-mode-line--approval-map
  (let ((map (make-sparse-keymap)))
    (define-key map [mode-line mouse-1] 'yeah-approval-ui-raise)
    map)
  "Keymap that raises the approval view from the state of the mode line.
The command lives in `yeah-approval-ui' and is named by symbol: this
module holds the shape of the pulse, not the view it raises.")

(defconst yeah-mode-line--grants-map
  (let ((map (make-sparse-keymap)))
    (define-key map [mode-line mouse-1] 'yeah-grants-ui-open)
    map)
  "Keymap that opens the ledger of the grants from the mode line.
The command lives in `yeah-grants-ui' and is named by symbol: this
module holds the shape of the pulse, not the ledger it opens.")

(defun yeah-mode-line--compose (left right width)
  "Return LEFT and RIGHT on one line that fills WIDTH columns.
The filler between them pushes the metrics to the right edge, the way
NANO's modeline composes a line; a WIDTH below the two lengths keeps
one space -- a narrow window reads the pulse first, and the metrics
yield."
  (let ((pad (max 1 (- width (string-width left) (string-width right)))))
    (concat left (make-string pad ?\s) right)))

(defun yeah-mode-line--state (state &optional pending-approvals blink)
  "Return STATE as a propertized word for the mode line.
PENDING-APPROVALS, when STATE is awaiting-approval, names how many
questions wait; the word carries the road that raises the view, so a
person who reads the state can act on it without hunting the buffer
the question lives in.  BLINK, when non-nil in the awaiting state,
names the bright phase of the blink: the word alternates between
bright and quiet while a question waits, and the phase comes from the
argument -- the formatter still reads no buffer and holds no state.
The word reads strong: the semantic face keeps the color, `bold'
keeps the weight, and the two merge in the face list.  The state
carries the decoration icon of its kind (`yeah-mode-line--state-icons')
ahead of the word when the display can be trusted with one."
  (let* ((waiting (and (eq state 'awaiting-approval)
                       (numberp pending-approvals)
                       (> pending-approvals 0)))
         (text (if waiting
                   (format "%s·%d" (yeah-mode-line--state-word state)
                           pending-approvals)
                 (yeah-mode-line--state-word state)))
         (face (cond
                ((and waiting blink) 'yeah-faces-pending)
                (waiting 'yeah-faces-dimmed)
                (t (yeah-mode-line--state-face state))))
         (icon (when-let* ((kind (cdr (assq state
                                           yeah-mode-line--state-icons))))
                 (yeah-faces-icon kind face)))
         (lead (if icon (concat icon " ") ""))
         (body (if (eq state 'awaiting-approval)
                   (propertize text
                               'face (list face 'bold)
                               'keymap yeah-mode-line--approval-map
                               'mouse-face 'highlight
                               'help-echo
                               (yeah-tr "Raise the view of the waiting approval"))
                 (propertize text 'face (list face 'bold)))))
    ;; The icon keeps the face its provider gave it: a blanket
    ;; propertize of the whole line would set the default family on a
    ;; glyph whose font is the decoration's own.
    (concat lead body)))

(defun yeah-mode-line--grants (count)
  "Return COUNT of standing grants as a propertized word, or nil.
The word carries the road that opens the ledger, so a person who
reads the count can act on it without hunting the rules.  A count of
zero or an unknown count names nothing: the mode line stays quiet
when the person gave nothing."
  (when (and (numberp count) (> count 0))
    (let ((icon (yeah-faces-icon 'grants 'yeah-faces-pending))
          (word (propertize (yeah-tr "grant·%d" count)
                            'face 'yeah-faces-pending
                            'keymap yeah-mode-line--grants-map
                            'mouse-face 'highlight
                            'help-echo
                            (yeah-tr "Open the ledger of the standing grants"))))
      (if icon
          (concat icon " " word)
        word))))

(defun yeah-mode-line--below (count)
  "Return COUNT of lines below the reading place as a word, or nil.
A COUNT that is not a positive number names nothing: at the end of
the transcript the journal follows a new output on its own.  The word
opens with an arrow where the display can be trusted to draw one and
reads in words elsewhere; the Android build is never trusted with a
glyph."
  (when (and (numberp count) (> count 0))
    (propertize (if (yeah-faces-glyph "↓")
                  (format "↓ %d" count)
                  (yeah-tr "%d below" count))
                'face 'yeah-faces-metadata
                'help-echo (yeah-tr "Lines of the transcript below the reading place"))))

(defun yeah-mode-line--model (model)
  "Return MODEL as a short mode-line segment."
  (let* ((text (format "%s" (or model "")))
         (short (if (string-match "\\`[^/]+/\\(.+\\)\\'" text)
                    (match-string 1 text)
                  text)))
    (propertize (truncate-string-to-width short 24 nil nil "…")
                'face 'yeah-faces-metadata)))

(defun yeah-mode-line-journal (view &optional glyph elapsed grants blink width below)
  "Return the mode-line format of a journal VIEW.
GLYPH and ELAPSED are the live indicator and the elapsed time of a
live run, or nil when the run is not live.  GRANTS, when a positive
number, names the allow rules that stand now; the word it draws opens
the ledger that takes them back.  BLINK is the phase of the blink of
the waiting word.  WIDTH, when a number, composes the line the way
NANO composes one: the state reads first, the standing grants follow,
and the metrics stand at the right edge of WIDTH columns.  Without
WIDTH the parts follow one another from the left, which is what a
check reads.  BELOW, when a positive number, is the count of lines of
the transcript that stand below the reading place: the line says how
far behind the person reads while the run goes on, and names nothing
at the end of the transcript."
  (let* ((status (or (plist-get view :status) '()))
         (state (plist-get status :state))
         (session (or (plist-get view :session) '()))
         (model (plist-get session :model))
         (usage (yeah-mode-line--usage (plist-get view :usage)))
        (live (and glyph elapsed))
        (grant-word (yeah-mode-line--grants grants))
        (below-word (yeah-mode-line--below below))
        (left
         (append
           (when live
             (list (propertize glyph 'face 'yeah-faces-running)
                   " "
                   (propertize elapsed 'face 'yeah-faces-metadata)
                   "  "))
          (list (yeah-mode-line--state
                 state
                 (plist-get status :pending-approval-count)
                 blink)
                "  ")
          (when grant-word
            (list grant-word "  "))
          (when below-word
            (list below-word "  "))
          (when (not (string-empty-p (format "%s" (or model ""))))
            (list (yeah-mode-line--model model) "  "))))
        (right (propertize usage 'face 'yeah-faces-pending)))
    ;; A WIDTH is the runner's word: the journal hands one only while
    ;; the person keeps the NANO composition on.
    (if (numberp width)
        (list "" (yeah-mode-line--compose (apply #'concat left) right width))
      (append '("") left (list right)))))

(defun yeah-mode-line-plain (label)
  "Return a plain mode-line format naming LABEL."
  (list ""
        (propertize "Yeah" 'face 'mode-line-emphasis)
        "  "
        (propertize label 'face 'yeah-faces-metadata)))

(defun yeah-mode-line-count (label count)
  "Return a mode-line format with LABEL and COUNT."
  (list ""
        (propertize "Yeah" 'face 'mode-line-emphasis)
        "  "
        (propertize label 'face 'yeah-faces-metadata)
        "  "
        (propertize (format "%s" count) 'face 'yeah-faces-pending)))

(provide 'yeah-mode-line)
;;; yeah-mode-line.el ends here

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
;; time, the state of the run, the model and the token usage in human
;; units.  Every formatter here is a pure function of its arguments:
;; no buffer is read, no state is held, so a check can hold the shape
;; without a window and the mode line of a window stays cheap to
;; redraw.

;;; Code:

(require 'cl-lib)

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
        (format "%s in / %s out"
                (yeah-mode-line--format-count input)
                (yeah-mode-line--format-count output))
      "usage unknown")))

(defun yeah-mode-line--state-face (state)
  "Return the semantic face of STATE."
  (cond
   ((memq state '(running awaiting-approval)) 'yeah-faces-running)
   ((eq state 'completed) 'yeah-faces-success)
   ((memq state '(error unfinished cancelled)) 'yeah-faces-warning)
   (t 'yeah-faces-metadata)))

(defconst yeah-mode-line--approval-map
  (let ((map (make-sparse-keymap)))
    (define-key map [mode-line mouse-1] 'yeah-approval-ui-raise)
    map)
  "Keymap that raises the approval view from the state of the mode line.
The command lives in `yeah-approval-ui' and is named by symbol: this
module holds the shape of the pulse, not the view it raises.")

(defun yeah-mode-line--state (state &optional pending-approvals)
  "Return STATE as a propertized word for the mode line.
PENDING-APPROVALS, when STATE is awaiting-approval, names how many
questions wait; the word carries the road that raises the view, so a
person who reads the state can act on it without hunting the buffer
the question lives in.  The map is a constant and the count comes from
the argument: the formatter still reads no buffer and holds no state."
  (let ((text (if (and (eq state 'awaiting-approval)
                       (numberp pending-approvals)
                       (> pending-approvals 0))
                  (format "%s·%d" state pending-approvals)
                (format "%s" (or state "idle"))))
        (face (yeah-mode-line--state-face state)))
    (if (eq state 'awaiting-approval)
        (propertize text
                    'face face
                    'keymap yeah-mode-line--approval-map
                    'mouse-face 'highlight
                    'help-echo "Raise the view of the waiting approval")
      (propertize text 'face face))))

(defun yeah-mode-line--model (model)
  "Return MODEL as a short mode-line segment."
  (let* ((text (format "%s" (or model "")))
         (short (if (string-match "\\`[^/]+/\\(.+\\)\\'" text)
                    (match-string 1 text)
                  text)))
    (propertize (truncate-string-to-width short 24 nil nil "…")
                'face 'yeah-faces-metadata)))

(defun yeah-mode-line-journal (view &optional glyph elapsed)
  "Return the mode-line format of a journal VIEW.
GLYPH and ELAPSED are the live indicator and the elapsed time of a
live run, or nil when the run is not live."
  (let* ((status (or (plist-get view :status) '()))
         (state (plist-get status :state))
         (session (or (plist-get view :session) '()))
         (model (plist-get session :model))
         (usage (yeah-mode-line--usage (plist-get view :usage)))
        (live (and glyph elapsed))
        (parts
         (append
           (when live
             (list (propertize glyph 'face 'yeah-faces-running)
                   " "
                   (propertize elapsed 'face 'yeah-faces-metadata)
                   "  "))
          (list (yeah-mode-line--state
                 state
                 (plist-get status :pending-approval-count))
                "  ")
          (when (not (string-empty-p (format "%s" (or model ""))))
            (list (yeah-mode-line--model model) "  "))
          (list (propertize usage 'face 'yeah-faces-pending)))))
    (append '("") parts)))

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

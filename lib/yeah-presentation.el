;;; yeah-presentation.el --- semantic display markers -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The presentation layer of Yeah interfaces: what a heading looks
;; like on the screen, never what it says.  A marker rides the
;; `display' text property, so the outline stars stay in the buffer,
;; folding and navigation keep working, and a display that cannot be
;; trusted to draw a glyph falls back to the stars themselves.
;;
;; The journal is a conversation with machinery, not an Org document:
;; speakers and machinery are semantic levels, and the markers say
;; which is which.  A nil `yeah-presentation-markers' returns the
;; journal to the literal outline stars, byte for byte.

;;; Code:

(require 'yeah-faces)

(defgroup yeah-presentation nil
  "Display-only presentation of Yeah interfaces."
  :group 'yeah)

(defcustom yeah-presentation-markers t
  "When Yeah replaces outline stars with semantic markers.
The markers are display-only: the stars stay in the buffer text, so
outline navigation and folding keep working, and every fallback is
the star itself.  Set this to nil to keep the literal Org-style
stars -- for example, when a person's own mode already decorates
the journal."
  :type 'boolean
  :group 'yeah-presentation)

(defcustom yeah-presentation-user-marker "»"
  "Marker drawn for the person's messages in place of outline stars.
The marker must be a glyph a display can be trusted to draw; when it
cannot, or the value is empty, the stars stay."
  :type 'string
  :group 'yeah-presentation)

(defcustom yeah-presentation-assistant-marker "●"
  "Marker drawn for Yeah's replies in place of outline stars."
  :type 'string
  :group 'yeah-presentation)

(defcustom yeah-presentation-chips t
  "When status labels of a run draw as chips.
A chip is the semantic face inside the chip box (`yeah-faces-chip'):
the text, the color and the fallback stay exactly what they were, and
a display that cannot draw boxes draws the text alone.  Set this to
nil to keep the bare status labels."
  :type 'boolean
  :group 'yeah-presentation)

(defcustom yeah-presentation-counters t
  "When a tool line counts the lines its result holds.
The counter is the record's own count: the display truncates a long
result, the record keeps it whole, and the folded summary says how
much is behind the fold.  Set this to nil to keep the heading lean."
  :type 'boolean
  :group 'yeah-presentation)

(defcustom yeah-presentation-blocks t
  "When the output of a tool draws as a block.
The block is the background of `yeah-faces-block' behind the whole
body of the result: the words, their faces and their fallbacks stay
exactly what they were.  Set this to nil to keep the bare output."
  :type 'boolean
  :group 'yeah-presentation)

(defcustom yeah-presentation-diffs t
  "When a tool result that is a diff paints its lines.
The diff is recognized by its structure -- a hunk header or a diff
command -- never by a plus or a minus alone, because a log that talks
about additions is not an addition.  Added, removed and hunk lines
take the standard faces of `diff-added', `diff-removed' and
`diff-hunk-header'."
  :type 'boolean
  :group 'yeah-presentation)

(defcustom yeah-presentation-margins t
  "When the transcript centers in its window.
The margins live on the windows that show a journal and only on a
graphic display wide enough to spare the body plus a breathing edge;
the phone and the narrow window read the text edge to edge.  Set this
to nil to keep the transcript full width."
  :type 'boolean
  :group 'yeah-presentation)

(defcustom yeah-presentation-body-width 100
  "Columns of transcript text the reading margins center.
A window keeps its margins only when it can spare this body plus a
breathing edge of four columns on each side."
  :type 'integer
  :group 'yeah-presentation)

(defcustom yeah-presentation-mode-line t
  "When the mode line of a journal is composed like a NANO line.
The state of the run reads first, in the color of its criticality and
strong, the model follows dimmed, and the metrics stand at the right
edge of the window.  Set this to nil to keep the parts following one
another from the left."
  :type 'boolean
  :group 'yeah-presentation)

(defcustom yeah-presentation-below t
  "Say in the mode line of a journal how far below it goes on.
While the reading place is above the end of the transcript, the mode
line carries an arrow and the count of the lines that stand below
it, where the display can be trusted with the arrow, and the count in
words elsewhere; at the end of the transcript it carries nothing.  Set
this to nil and the mode line keeps the pulse of before."
  :type 'boolean
  :group 'yeah-presentation)

(defcustom yeah-presentation-dividers t
  "When Yeah draws thin window dividers on the frames that show a journal.
The dividers are one pixel, right and bottom, in the color of the
person's `window-divider' face.  Set this to nil and Yeah stops
touching the dividers of the frame -- what Yeah drew stays drawn
until the frame is restored."
  :type 'boolean
  :group 'yeah-presentation)

(defcustom yeah-presentation-machine-marker "▸"
  "Marker drawn for the machinery of a run: tools, approvals, events.
Deeper outline levels indent the marker one column per level, so the
depth the stars counted stays readable."
  :type 'string
  :group 'yeah-presentation)

(defun yeah-presentation--speaker-marker (kind)
  "Return the speaker marker of KIND, or nil for machinery."
  (pcase kind
    ('user yeah-presentation-user-marker)
    ('assistant yeah-presentation-assistant-marker)
    (_ nil)))

(defun yeah-presentation-marker (kind level)
  "Return display text for the outline stars of a heading, or nil.
KIND is the semantic kind of the heading (`user', `assistant' or any
machinery kind such as `tool'); LEVEL is the outline level of its
stars.  The answer rides the `display' property on the stars: the
text keeps the stars, so outline navigation, folding and copying
keep working.  A nil answer keeps the stars as they are -- the
feature is off, the marker is empty, or the display cannot be
trusted to draw the glyph (the Android build is never trusted; see
the readiness rule of `yeah-faces-glyph': a phone carrying the bundled
decoration family draws the marker, a fontless build keeps the stars)."
  (when yeah-presentation-markers
    (let* ((speaker (yeah-presentation--speaker-marker kind))
           (glyph (yeah-faces-glyph
                   (or speaker yeah-presentation-machine-marker))))
      (cond
       ((not glyph) nil)
       (speaker glyph)
       ((<= level 1) glyph)
       (t (concat (make-string (1- level) ?\s) glyph))))))

(defcustom yeah-presentation-precision-scroll t
  "When the Yeah UI scrolls by pixels on a graphic display.
Enables the built-in `pixel-scroll-precision-mode' and the touch
precision scroll so the wheel and the finger move the journal smoothly
by pixels instead of whole lines.  The built-in mode is global by
nature; the Yeah UI turns it on when a session opens, as the touch
layer of the phone does.  Set this to nil to keep line scrolling."
  :type 'boolean
  :group 'yeah-presentation)

(defun yeah-presentation-precision-scroll-p ()
  "Return non-nil when the Yeah UI should use precision scrolling now.
The switch is on and the display is graphic: a text terminal keeps
line scrolling whatever the switch says."
  (and yeah-presentation-precision-scroll (display-graphic-p)))

(defun yeah-presentation-setup-scroll ()
  "Turn on pixel-precision scrolling for the Yeah UI when it is wanted.
A no-op on a text terminal or when the switch is off; the built-in mode
is enabled only on a graphic display that carries it."
  (when (yeah-presentation-precision-scroll-p)
    (when (fboundp 'pixel-scroll-precision-mode)
      (pixel-scroll-precision-mode 1))
    (when (boundp 'touch-screen-precision-scroll)
      (setq touch-screen-precision-scroll t))))

(provide 'yeah-presentation)
;;; yeah-presentation.el ends here

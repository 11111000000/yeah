;;; yeah-presentation-typography.el --- the type of the prose of a message -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The prose of a message is neither code nor a log.  On a display
;; that has a second font it reads in `variable-pitch', while code,
;; tables and pasted blocks keep the fixed pitch; a heading of an
;; answer stands taller than its paragraph; a quotation leans; a
;; backticked word shows as code; and the lines of the journal breathe
;; a little.
;;
;; The pass is display-only.  It adds faces to a copy of the text and
;; never changes a character, so the audit view, the copy, the search
;; and the export all read the words as they were recorded.  A nil
;; `yeah-presentation-typography' answers a copy that carries no face
;; the text did not carry.
;;
;; The recognizer is small on purpose -- fences, indented code, table
;; lines, ATX headings, block quotations and inline code, the block
;; anatomy a type needs and no more.  Bold, italics and links stay the
;; job of the optional Markdown adapter (`yeah-markdown').  Where the
;; adapter and this pass both reach a heading, the pass has the last
;; word on the height (`yeah-presentation-typography-settle-region'),
;; because two heights on one line are a flicker, not a style.
;;
;; The adapter needs `markdown-mode'; this pass needs nothing, so the
;; prose reads the same on a station that has the package and on one
;; that does not.

;;; Code:

(require 'subr-x)
(require 'yeah-faces)

(defgroup yeah-presentation-typography nil
  "The type of the prose of a message in the journal."
  :group 'yeah-presentation)

(defcustom yeah-presentation-typography t
  "When Yeah sets the type of the prose of a message.
The type is display-only -- faces ride a copy of the text and no
character changes -- and it takes the chat view alone: the journal
view is the audit of what was recorded and shows the words as they
came.  Set this to nil to keep the plain fixed-pitch text; every
part of the type below yields to it."
  :type 'boolean
  :group 'yeah-presentation-typography)

(defcustom yeah-presentation-prose-pitch t
  "When the prose of a message reads in `variable-pitch'.
Only a display with a second font it can trust applies it
\(`yeah-faces-second-font-p'): code, tables and pasted blocks keep
the fixed pitch on every display.  Set this to nil to keep one font."
  :type 'boolean
  :group 'yeah-presentation-typography)

(defcustom yeah-presentation-headings t
  "When a heading inside a message stands taller than its paragraph.
A line that opens with hashes is a heading: the hashes dim, and the
title takes `yeah-faces-prose-heading-1' for one hash, `-2' for two
and `-3' from three on.  Set this to nil to keep the line as it was
written."
  :type 'boolean
  :group 'yeah-presentation-typography)

(defcustom yeah-presentation-quotes t
  "When a quotation inside a message leans.
A line that opens with `>' is a quotation: the marker dims, and the
words take `yeah-faces-prose-quote'.  Set this to nil to keep the
line as it was written."
  :type 'boolean
  :group 'yeah-presentation-typography)

(defcustom yeah-presentation-code t
  "When the code of a message shows as code.
Inline code -- a span between backtick strings of one length --
takes `yeah-faces-code', and the line of a fence dims.  Code keeps
the fixed pitch with this on or off: the pitch of the prose never
reaches it."
  :type 'boolean
  :group 'yeah-presentation-typography)

(defcustom yeah-presentation-line-spacing 0.1
  "Extra space between the lines of a journal on a graphic display.
An integer counts pixels; a float is a fraction of the default line
height of the frame.  A text terminal has no pixels to spare, and a
nil keeps the spacing of the frame."
  :type '(choice (const :tag "The spacing of the frame" nil)
                 (number :tag "Space between lines"))
  :group 'yeah-presentation-typography)

(defconst yeah-presentation-typography--fence
  "\\`[ \t]\\{0,3\\}\\(```\\|~~~\\)"
  "Regexp of the opening of a line that opens or closes a fence.")

(defconst yeah-presentation-typography--heading
  "\\`[ \t]\\{0,3\\}\\(#+\\)[ \t]\\(.*\\)"
  "Regexp of a heading line: group 1 is its hashes, group 2 its title.")

(defconst yeah-presentation-typography--quote
  "\\`[ \t]*\\(>+[ \t>]*\\)\\(.*\\)"
  "Regexp of a line of a quotation.
Group 1 is its markers and group 2 the words.")

(defconst yeah-presentation-typography--indented
  "\\`\\(?:    \\|\t\\)"
  "Regexp of a line indented as code.")

(defconst yeah-presentation-typography--table
  "\\`[ \t]*|"
  "Regexp of a line of a table: the line opens with a pipe.")

(defconst yeah-presentation-typography--inline-code
  "\\(`+\\)[^`\n]+\\1"
  "Regexp of a span of inline code.
The span is a backtick string, the code, and the same backtick string
again.")

(defun yeah-presentation-typography--add (string from to face)
  "Add FACE to the `face' property of STRING between FROM and TO."
  (add-face-text-property from to face t string))

(defun yeah-presentation-typography--drop-face (from to face &optional object)
  "Remove FACE from the `face' property between FROM and TO.
OBJECT is a string, or nil for the current buffer.  Emacs adds a face
to text (`add-face-text-property') and has no counterpart that takes
one away, so each run of the property is rewritten without FACE; a
property left empty is removed, and every other face of the run stays."
  (let ((pos from))
    (while (< pos to)
      (let* ((next (or (next-single-property-change pos 'face object to)
                       to))
             (value (get-text-property pos 'face object)))
        (cond
         ((eq value face)
          (put-text-property pos next 'face nil object))
         ((and (consp value) (memq face value))
          (let ((kept (delq face (copy-sequence value))))
            (put-text-property pos next 'face (and kept kept) object))))
        (setq pos next)))))

(defun yeah-presentation-typography--heading-face (hashes)
  "Return the face of a heading opened by HASHES, a string of them.
One hash is the first level, two the second, and three or more the
third: an answer rarely goes deeper, and a scale that did would
shout."
  (cond ((<= (length hashes) 1) 'yeah-faces-prose-heading-1)
        ((= (length hashes) 2) 'yeah-faces-prose-heading-2)
        (t 'yeah-faces-prose-heading-3)))

(defun yeah-presentation-typography--inline-code (string from line pitch)
  "Keep the inline code of LINE fixed in STRING, which begins at FROM.
PITCH is non-nil when the line took the face of the prose: each span
of code loses it.  With `yeah-presentation-code' the span takes
`yeah-faces-code' instead."
  (let ((start 0))
    (while (string-match yeah-presentation-typography--inline-code line start)
      (let ((begin (+ from (match-beginning 0)))
            (end (+ from (match-end 0))))
        (when pitch
          (yeah-presentation-typography--drop-face begin end
                                              'yeah-faces-prose string))
        (when yeah-presentation-code
          (yeah-presentation-typography--add string begin end
                                              'yeah-faces-code))
        (setq start (match-end 0))))))

(defun yeah-presentation-typography--line (string from to line pitch)
  "Type LINE, a line of prose, in STRING from FROM to TO.
PITCH is non-nil when the prose reads in the second font."
  (cond
   ((and yeah-presentation-headings
         (string-match yeah-presentation-typography--heading line))
    (let* ((hashes (match-string 1 line))
           (hash-end (+ from (match-end 1)))
           (title-end (+ from (match-end 2))))
      (when pitch
        (yeah-presentation-typography--add string from title-end
                                            'yeah-faces-prose))
      (yeah-presentation-typography--add string from hash-end
                                          'yeah-faces-metadata)
      (yeah-presentation-typography--add
       string hash-end title-end
       (yeah-presentation-typography--heading-face hashes))
      ;; The marker names the line as a heading this pass typed, so
      ;; `yeah-presentation-typography-settle-region' finds it after
      ;; the optional Markdown adapter has painted the same line.
      (put-text-property from title-end
                         'yeah-presentation-typography-heading
                         (min 3 (length hashes)) string)))
   ((and yeah-presentation-quotes
         (string-match yeah-presentation-typography--quote line))
     (let ((mark-end (+ from (match-end 1))))
       (when pitch
         (yeah-presentation-typography--add string from to
                                             'yeah-faces-prose))
       (yeah-presentation-typography--add string from mark-end
                                           'yeah-faces-metadata)
       (yeah-presentation-typography--add string mark-end to
                                           'yeah-faces-prose-quote)))
   ;; A line indented as code or a row of a table has its shape in
   ;; the fixed pitch: the prose never reaches it.
   ((or (string-match-p yeah-presentation-typography--indented line)
        (string-match-p yeah-presentation-typography--table line))
    nil)
   (t
    (when pitch
      (yeah-presentation-typography--add string from to
                                          'yeah-faces-prose))
    (yeah-presentation-typography--inline-code string from line pitch))))

(defun yeah-presentation-typography-body (text)
  "Return a copy of TEXT, the body of a message, typed for reading.
The copy carries the faces of `yeah-presentation-typography' and never
a character TEXT does not have; TEXT itself is left as it was.  With
`yeah-presentation-typography' nil the copy carries no face at all."
  (let ((typed (copy-sequence (or text ""))))
    (when (and yeah-presentation-typography
               (not (string-empty-p typed)))
      (let ((pitch (and yeah-presentation-prose-pitch
                        (yeah-faces-second-font-p)))
            (from 0)
            (fenced nil))
        (while (< from (length typed))
          (let* ((newline (string-search "\n" typed from))
                 (to (or newline (length typed)))
                 (line (substring typed from to)))
            (cond
             ;; A fence opens or closes a block of code: the block
             ;; keeps the fixed pitch, whatever else this pass does.
             ((string-match-p yeah-presentation-typography--fence line)
              (when yeah-presentation-code
                (yeah-presentation-typography--add typed from to
                                                    'yeah-faces-metadata))
              (setq fenced (not fenced)))
             (fenced nil)
             (t (yeah-presentation-typography--line typed from to line
                                                     pitch)))
            (setq from (if newline (1+ to) to))))))
    typed))

(defun yeah-presentation-typography--markdown-heading-face-p (face)
  "Return non-nil when FACE is a face of the Markdown adapter's headings."
  (and (symbolp face)
       (string-prefix-p "markdown-header" (symbol-name face))))

(defun yeah-presentation-typography-settle-region (start end)
  "Give the typed headings between START and END the last word again.
The optional Markdown adapter paints a heading with a face of its own,
and that face would set a second height on a line this pass already
typed.  Where the text carries the heading marker of
`yeah-presentation-typography-body', the faces of the adapter that
name a Markdown heading are removed; the text and every other face
stay."
  (with-silent-modifications
    (let ((from (min start end))
          (limit (max start end)))
      (while (< from limit)
        (let ((to (or (next-single-property-change
                       from 'yeah-presentation-typography-heading nil limit)
                      limit)))
          (when (get-text-property from 'yeah-presentation-typography-heading)
            (dolist (property '(font-lock-face face))
              (let ((value (get-text-property from property)))
                (cond
                 ((yeah-presentation-typography--markdown-heading-face-p value)
                  (put-text-property from to property nil))
                 ((consp value)
                  (dolist (member value)
                    (when (yeah-presentation-typography--markdown-heading-face-p
                           member)
                      (yeah-presentation-typography--drop-face
                       from to member))))))))
          (setq from to))))))

(defun yeah-presentation-typography-line-spacing ()
  "Return the line spacing a journal takes on this display.
The answer is a number on a graphic display while the type is on, and
nil -- the spacing of the frame -- everywhere else: a text terminal
has no pixels to spare."
  (when (and yeah-presentation-typography
             (numberp yeah-presentation-line-spacing)
             (display-graphic-p))
    yeah-presentation-line-spacing))

(provide 'yeah-presentation-typography)
;;; yeah-presentation-typography.el ends here

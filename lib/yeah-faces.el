;;; yeah-faces.el --- semantic presentation primitives -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; Semantic faces and small string formatters shared by Yeah interfaces.
;; Icons are optional decoration: every formatter retains a readable text
;; label when a package, display, font or glyph is unavailable.  This module
;; does not change themes, global face attributes or keybindings.
;;
;; The same rule binds every non-ASCII decoration, not only the icon
;; formatters: a button label, a rule or any other chrome that rides a
;; glyph must keep a text fallback on the Android build.  The port
;; draws a character no shipped font covers as the glyphless box with
;; its hex code -- the close ✕ of the splash drew as «27/15» on the
;; walk of 2026-12-24 -- and `char-displayable-p' of the port cannot
;; be trusted to name what it can draw.  Chrome that wants a symbol
;; asks the build (`yeah-faces--android-build-p') and falls back to
;; text the bundled fonts carry.
;;
;; The decoration of `yeah-icons' `auto' follows the same rule through
;; the readiness of its font rather than through a blanket refusal:
;; on the port the icon rides only when the display carries the
;; bundled decoration family by name (`yeah-faces--icon-font-family'),
;; which the APK ships and the mobile fork registers.  The registry
;; `yeah-faces--kind-specs' is the single place that names the icon of
;; a role or a run state; a consumer that wants decoration asks it,
;; and the readable text stands whatever the font, the package or the
;; display cannot deliver.
;;
;; The type of a surface is a remapping local to the buffer
;; (`yeah-faces-adopt'): a family rides into the Yeah buffers, the font
;; of the frame is never touched, and a family the display does not
;; carry is not remapped at all.

;;; Code:

(require 'button)
(require 'diff-mode)
(require 'subr-x)

(declare-function nerd-icons-codicon "nerd-icons" (icon-name &rest args))

(defgroup yeah-faces nil
  "Semantic faces and formatting for Yeah."
  :group 'yeah)

(defcustom yeah-icons 'auto
  "When Yeah may decorate text labels with icons.
With `auto', use `nerd-icons' only when it is available and the
current display can show the resulting glyph.  On the Android build
`auto' additionally asks for the decoration font by name: the family
`yeah-faces--icon-font-family' must be among the fonts the display
carries, because the port's font fallback answers
`char-displayable-p' for private-use glyphs it draws as empty boxes
(the phone walk of 2026-12-23 saw unreadable marks beside every touch
button).  With `always', use `nerd-icons' whenever the package is
present -- the explicit opt-in of a person who verified the font by
hand.  With `never', use text alone."
  :type '(choice (const :tag "Use displayable icons when available" auto)
                 (const :tag "Always use nerd-icons when present" always)
                 (const :tag "Never use icons" never))
  :group 'yeah-faces)

(defcustom yeah-faces-mono-family "Fira Code"
  "Family of the fixed-pitch type of every Yeah surface.
A journal, a composer, a sidebar, an approval or a doctor view reads
in this family when the display carries it.  The kernel never
changes the font of the frame: the family rides a remapping that is
local to the buffer, a display without the family keeps the frame's
own type, and nil keeps it everywhere."
  :type '(choice (const :tag "The font of the frame" nil) string)
  :group 'yeah-faces)

(defcustom yeah-faces-prose-family "Fira Sans"
  "Family of the proportional type of every Yeah surface.
It answers `variable-pitch' inside a Yeah buffer -- the face the
prose of an answer takes -- under the same rule as
`yeah-faces-mono-family': local to the buffer, and only where the
display carries the family."
  :type '(choice (const :tag "The font of the frame" nil) string)
  :group 'yeah-faces)

(defcustom yeah-faces-icon-font "SymbolsNerdFontMono-Regular.ttf"
  "File name of the decoration font `yeah-faces-install-icons' puts in place."
  :type 'string
  :group 'yeah-faces)

(defcustom yeah-faces-icon-font-dir "~/.local/share/fonts/yeah"
  "Directory `yeah-faces-install-icons' puts the decoration font into.
The XDG user fonts directory of the station picks it up without root
and without touching the system configuration."
  :type 'directory
  :group 'yeah-faces)

(defconst yeah-faces--icon-font-family "Symbols Nerd Font Mono"
  "The family of the decoration font, named as the display lists it.
The APK of the port carries this font among its assets and
`yeah-look--register-font' of the yeah-mobile fork puts it in place,
so a build can be asked whether the family is really there; the
`auto' policy of `yeah-icons' asks exactly that on Android before it
decorates a phone.  It is the same name as `nerd-icons-font-family'
of the optional package; the constant lives here so the kernel can
name the family without loading that package.")


(defface yeah-faces-user-heading
  '((t :inherit font-lock-keyword-face :weight bold))
  "Face for the heading of a person's message."
  :group 'yeah-faces)

(defface yeah-faces-assistant-heading
  '((t :inherit font-lock-function-name-face :weight bold))
  "Face for the heading of an assistant message."
  :group 'yeah-faces)

(defface yeah-faces-metadata
  '((t :inherit shadow))
  "Face for secondary session and event metadata."
  :group 'yeah-faces)

(defface yeah-faces-dimmed
  '((t :inherit shadow))
  "Face for deliberately de-emphasized text."
  :group 'yeah-faces)

(defface yeah-faces-tool-name
  '((t :inherit font-lock-function-name-face))
  "Face for tool names."
  :group 'yeah-faces)

(defface yeah-faces-pending
  '((t :inherit font-lock-type-face))
  "Face for work or input waiting for an answer."
  :group 'yeah-faces)

(defface yeah-faces-running
  '((t :inherit font-lock-keyword-face))
  "Face for active work."
  :group 'yeah-faces)

(defface yeah-faces-success
  '((t :inherit success))
  "Face for successful completion."
  :group 'yeah-faces)

(defface yeah-faces-frame
  '((t :box (:line-width 1 :style flat-button)))
  "Face of the display-only frame around an input area.
The box rides on the face's own foreground: a theme that changes the
foreground changes the frame with it, and no color is hard-coded."
  :group 'yeah-faces)

(defface yeah-faces-warning
  '((t :inherit warning))
  "Face for warnings, refusals and interruptions."
  :group 'yeah-faces)

(defface yeah-faces-error
  '((t :inherit error))
  "Face for errors and failed work."
  :group 'yeah-faces)

(defface yeah-faces-code
  '((t :inherit (fixed-pitch font-lock-string-face)))
  "Face for inline code and code blocks."
  :group 'yeah-faces)

(defface yeah-faces-output
  '((t :inherit fixed-pitch))
  "Face for tool and process output."
  :group 'yeah-faces)

(defface yeah-faces-key-hint
  '((t :inherit help-key-binding))
  "Face for keyboard hints."
  :group 'yeah-faces)

(defface yeah-faces-button
  '((t :inherit button))
  "Face for local text buttons."
  :group 'yeah-faces)

(defface yeah-faces-prose
  '((t :inherit variable-pitch))
  "Face of the prose of a message.
The prose is neither code nor a log: where the display has a second
font it can trust (`yeah-faces-second-font-p'), the words read in
`variable-pitch' while code, tables and pasted blocks keep the fixed
pitch.  The face carries the family alone -- the size, the weight and
the color stay the person's."
  :group 'yeah-faces)

(defface yeah-faces-prose-heading-1
  '((t :inherit bold :height 1.3))
  "Face of the title of a first-level heading inside a message.
The scale is the one NANO Emacs gives its writer -- 1.3, 1.15, 1.05 --
the step of a document read on a screen and not the shout of a title
page.  The face carries no family: the heading follows the prose where
there is a second font and the default type where there is not."
  :group 'yeah-faces)

(defface yeah-faces-prose-heading-2
  '((t :inherit bold :height 1.15))
  "Face of the title of a second-level heading inside a message."
  :group 'yeah-faces)

(defface yeah-faces-prose-heading-3
  '((t :inherit bold :height 1.05))
  "Face of the title of a heading of the third level and deeper."
  :group 'yeah-faces)

(defface yeah-faces-prose-quote
  '((t :inherit italic))
  "Face of the words of a quotation inside a message."
  :group 'yeah-faces)
(defface yeah-faces-press
  '((t :inverse-video t))
  "Face of a thing a person presses: a stage, not a link.
An inverted stage reads as a thing a person presses, on a screen and
on a phone alike; an underlined word reads as a link, and the phone
walk of 2026-12-24 expected buttons and met links.  The answer buttons
of the approval view and the rows of the ledger of the grants wear it,
so one thing that is pressed looks like one thing.  The touch layer of
a phone may repaint the stage with its own colours: the shape belongs
to the kernel, the paint to the surface."
  :group 'yeah-faces)

(defun yeah-faces--posn-point-here (posn)
  "Return POSN's point when it names a place in the buffer being read.
The port hands the release of a drag as a position taken when the
press happened, and the journal of the phone is a living buffer:
rows are inserted and removed between press and release, and a
narrowing may come and go with them (the phone log of 2026-12-28:
the same `Args out of range' nine times, one argument each, the
shape of the error `get-char-property' signals for a point beyond
the visible range of the buffer, as textprop.c does).  A stale
position is not a place to read a property from -- it is the drag
walking away from the stage -- and it must read as gone, never as
a signal from inside the command that guards the press."
  (let ((point (and (consp posn) (posn-point posn))))
    (and (integerp point)
         (>= point (point-min))
         (<= point (point-max))
         point)))

(defun yeah-faces--drag-stayed (event map)
  "Return non-nil when the drag EVENT ended still on MAP's stage.
A stylus tap slides between press and release, and the port
delivers the slide as a drag; a scroll that only began on the
button leaves the stage.  The release names which one it was: the
release position still carries the stage's keymap, or it carries
nothing (the walk of 2026-12-26 found Send and Close dead to the
pen, because a slide past the click fuzz never arrives as a clean
click).  A release whose position the journal has left behind reads
as gone, not as a signal (the phone log of 2026-12-28)."
  (let ((point (yeah-faces--posn-point-here (event-end event))))
    (and point
         (eq (get-char-property point 'keymap) map))))

(defun yeah-faces-press-keymap (command)
  "Return the keymap of a thing a person presses to run COMMAND.
The thing answers RET, `mouse-1' and `mouse-3': the finger of a phone
arrives as `mouse-1' and the stylus as `mouse-3' (the walk of
2026-12-24), and the keyboard keeps its road.  The drag answers too,
guarded: a stylus tap slides between press and release, and the port
delivers the slide as a drag the clean bindings never saw (the walk
of 2026-12-26) -- a drag fires only when its release stayed on the
thing, so a swipe that began on it and left it runs nothing.  The
press answers with a no-op, never with the action: the touch road of
the phone reads the press at the touch begin to choose the road of
the tap, and a press that answers nothing makes the road read the tap
as plain text -- the slide of a tap then becomes a scroll and no
click is born at all (the walk of 2026-12-27: the pen tapped Send
three times, and only the tap that landed still answered).  A press
that runs nothing keeps the walk of 2026-12-23 whole -- a swipe that
begins on the button fires no action on the way down -- and the
guarded release answers only when it stayed.  The double stays
unbound: a second tap must not answer the next question of the queue
by accident.

This is the one road of a pressed thing in a buffer: a word that is
made pressable takes this keymap -- `yeah-faces-pressable' pads a
label into a stage with it, and the journal puts it on an address of
the conversation -- and the keymap is what the guarded drag reads
back on the release.  A second keymap of the same events would be a
second behaviour of the same press."
  (let* ((map (make-sparse-keymap))
         (drag (lambda (event)
                 (interactive "e")
                 (when (yeah-faces--drag-stayed event map)
                   (funcall command)))))
    (define-key map "\r" command)
    (define-key map [down-mouse-1] #'ignore)
    (define-key map [down-mouse-3] #'ignore)
    (define-key map [mouse-1] command)
    (define-key map [mouse-3] command)
    (define-key map [drag-mouse-1] drag)
    (define-key map [drag-mouse-3] drag)
    map))

(defun yeah-faces-pressable (label command &optional face &rest properties)
  "Return LABEL as one thing a person presses, running COMMAND.
The thing answers RET, `mouse-1' and `mouse-3': the finger of a phone
arrives as `mouse-1' and the stylus as `mouse-3' (the walk of 2026-12-24),
and the keyboard keeps its road.  The drag answers too, guarded: a
stylus tap slides between press and release, and the port delivers
the slide as a drag the clean bindings never saw (the walk of
2026-12-26) -- a drag fires only when its release stayed on the
stage, so a swipe that began on the button and left it runs
nothing.  The press answers with a no-op, never with the action: the
touch road of the phone reads the press to choose the road of a tap,
and an unbound press makes every tap that slides become a scroll
with no click at all (the walk of 2026-12-27: Send answered the pen
only when a tap landed still).  A press that runs nothing keeps the
walk of 2026-12-23 whole -- a swipe must not grant what the person
only meant to scroll past -- and a second tap must not answer the
next question of the queue by accident.  The stage keeps a column of
air on each side of the word: a button whose tap target is the whole
stage is a button the finger cannot miss.

FACE is the stage, and the default is the stage of every pressed
thing (`yeah-faces-press'): a view may ask for its own -- the answers
of the approval view are a little larger than the rows of a list.
PROPERTIES are more text properties of the thing, and they are placed
on the whole row, so a command may find its own subject where the
press landed.

This is one face of the one road of a pressed thing in a buffer --
`yeah-faces-press-keymap', which an address of a conversation wears
too: the answers of a question, the rows of the ledger of the grants,
the rows of the queue of the questions and the links of the words all
go through it.  A second keymap of the same events would be a second
behaviour of the same press."
  (let* ((map (yeah-faces-press-keymap command)))
    (apply #'propertize
           (concat "    " label "    ")
           'face (or face 'yeah-faces-press)
           'mouse-face 'highlight
           'help-echo (format "%s -- click, tap or RET" label)
           'keymap map
           properties)))

(defun yeah-faces-row-value (position property)
  "Return the value of PROPERTY of the pressed row at POSITION, or nil.
A tap may land past the last word of a row, on the air of its stage or
beyond the end of its line: the row is the line, and the line names
its subject from its first character to its end.  POSITION outside
the buffer names no row."
  (when (and (integerp position)
             (<= (point-min) position)
             (<= position (point-max)))
    (or (get-text-property position property)
        (save-excursion
          (goto-char position)
          (or (get-text-property (line-end-position) property)
              (get-text-property (line-beginning-position) property))))))

(defconst yeah-faces--kind-specs
  '((user :face yeah-faces-user-heading :label "User" :icon "nf-cod-account")
    (assistant :face yeah-faces-assistant-heading :label "Assistant" :icon "nf-cod-hubot")
    (reasoning :face yeah-faces-dimmed :label "Reasoning" :icon "nf-cod-thinking")
    (metadata :face yeah-faces-metadata :label "Details" :icon "nf-cod-info")
    (dimmed :face yeah-faces-dimmed :label "Details")
    (file :face yeah-faces-metadata :label "File" :icon "nf-cod-file")
    (buffer :face yeah-faces-metadata :label "Buffer" :icon "nf-cod-window")
    (tool :face yeah-faces-tool-name :label "Tool" :icon "nf-cod-tools")
    (pending :face yeah-faces-pending :label "Pending" :icon "nf-cod-watch")
    (running :face yeah-faces-running :label "Running" :icon "nf-cod-sync")
    (success :face yeah-faces-success :label "Success" :icon "nf-cod-check")
    (warning :face yeah-faces-warning :label "Warning" :icon "nf-cod-warning")
    (error :face yeah-faces-error :label "Error" :icon "nf-cod-error")
    (awaiting-approval :face yeah-faces-pending :label "Awaiting Approval" :icon "nf-cod-watch")
    (deferred :face yeah-faces-pending :label "Deferred" :icon "nf-cod-watch")
    (blocked :face yeah-faces-error :label "Blocked" :icon "nf-cod-error")
    (done :face yeah-faces-success :label "Done" :icon "nf-cod-pass")
    (cancelled :face yeah-faces-warning :label "Cancelled" :icon "nf-cod-stop_circle")
    (abandoned :face yeah-faces-warning :label "Abandoned" :icon "nf-cod-stop_circle")
    (idle :face yeah-faces-metadata :label "Idle" :icon "nf-cod-history")
    (history :face yeah-faces-metadata :label "History" :icon "nf-cod-history")
    (unknown :face yeah-faces-metadata :label "Unknown" :icon "nf-cod-question")
    (grants :face yeah-faces-pending :label "Grants" :icon "nf-cod-shield")
    (code :face yeah-faces-code :label "Code" :icon "nf-cod-code")
    (output :face yeah-faces-output :label "Output" :icon "nf-cod-output")
    (key-hint :face yeah-faces-key-hint :label "Key" :icon "nf-cod-record_keys")
    (button :face yeah-faces-button :label "Action")
    ;; The header verbs of a screen.  A header button is a thing a
    ;; person presses -- the stage the approval answers and the grant
    ;; rows already wear (`yeah-faces-press'), the shape of a press
    ;; the kernel owns and a surface may repaint -- so the two verb
    ;; kinds carry it as their decoration face for the icon.  The
    ;; glyphs are the codicon standards for these very actions, both
    ;; audited present in the table the APK ships (wave i274), and
    ;; the readable label of `yeah-faces-label' stands beside them.
    (close :face yeah-faces-press :label "Close" :icon "nf-cod-close")
    (refresh :face yeah-faces-press :label "Refresh" :icon "nf-cod-refresh")
    ;; The machinery of a run as the journal draws it.  An approval is
    ;; a permission question, so it wears the shield the grants ledger
    ;; wears; an activity is the pulse of the run; a quiet event and a
    ;; bookkeeping note are the run talking to itself, and a todo is a
    ;; checklist.  Each keeps the dimmed metadata face of the quiet
    ;; line and a readable label, because the icon is decoration and
    ;; the words stand whatever the font (wave i277).
    (approval :face yeah-faces-pending :label "Approval" :icon "nf-cod-shield")
    (activity :face yeah-faces-metadata :label "Activity" :icon "nf-cod-pulse")
    (event :face yeah-faces-metadata :label "Event" :icon "nf-cod-broadcast")
    (bookkeeping :face yeah-faces-metadata :label "Note" :icon "nf-cod-note")
    (todo :face yeah-faces-metadata :label "Todo" :icon "nf-cod-checklist"))
  "Presentation defaults indexed by normalized semantic kind.
This is the central registry of the decoration of Yeah: the role kinds
of the transcript ride beside the run and session states the kernel
names itself -- `awaiting-approval' and `deferred' of the approval
road, `done' of the journal and the todo, `cancelled' and `abandoned'
of the stopped run, `blocked' of the rate and the refused wait, `idle'
and `history' of the quiet session, `unknown' of the state nobody
read.  A surface asks a state by its own word and gets one icon for
it; every entry keeps its text label, because the icon is decoration
and the readable fallback of `yeah-faces-label' and
`yeah-faces-status' stands whatever the font, the package or the
display cannot deliver.")

(defconst yeah-faces--status-kinds
  '((idle . metadata)
    (pending . pending)
    (queued . pending)
    (waiting . pending)
    (awaiting-user-permission . pending)
    (blocked-on-rate . pending)
    (deferred . pending)
    (running . running)
    (deciding . running)
    (post-decide . running)
    (awaiting-tool . running)
    (accumulating . running)
    (compacting . running)
    (success . success)
    (done . success)
    (completed . success)
    (finished . success)
    (warning . warning)
    (cancelled . warning)
    (canceled . warning)
    (refused . warning)
    (denied . warning)
    (withdrawn . warning)
    (interrupted . warning)
    (abandoned . warning)
    (unfinished . warning)
    (error . error)
    (failed . error)
    (failure . error))
  "Map run and tool states to their semantic presentation kind.")

(defun yeah-faces--normalize-kind (kind)
  "Return KIND as a symbol, accepting keywords and strings."
  (let ((name (cond ((null kind) "unknown")
                    ((symbolp kind) (symbol-name kind))
                    ((stringp kind) kind)
                    (t (format "%s" kind)))))
    (intern (replace-regexp-in-string "\\`:" "" name))))

(defun yeah-faces--humanize (value &optional fallback)
  "Return VALUE as a readable label, or FALLBACK when VALUE is empty."
  (let ((name (string-trim
               (replace-regexp-in-string
                "[-_]+" " "
                (string-remove-prefix ":" (format "%s" (or value "")))))))
    (if (string-empty-p name)
        (or fallback "Item")
      (capitalize name))))

(defun yeah-faces--label-text (label fallback)
  "Return LABEL as text, using FALLBACK when LABEL is nil or blank."
  (let ((text (cond ((stringp label) label)
                    ((null label) "")
                    (t (format "%s" label)))))
    (if (string-match-p "\\`[[:space:]]*\\'" text)
        fallback
      text)))

(defun yeah-faces--kind-spec (kind)
  "Return the presentation plist for KIND."
  (let* ((normalized (yeah-faces--normalize-kind kind))
         (known (assq normalized yeah-faces--kind-specs)))
    (or (cdr known)
        (list :face 'default
              :label (yeah-faces--humanize normalized "Item")))))

(defun yeah-faces--icon-provider ()
  "Return the optional Nerd Icons provider when it is loadable."
  (and (or (featurep 'nerd-icons)
           (require 'nerd-icons nil t))
       (fboundp 'nerd-icons-codicon)
       #'nerd-icons-codicon))

(defun yeah-faces--android-build-p ()
  "Return non-nil when this Emacs is the Android build.
The port's font fallback answers `char-displayable-p' for private-use
glyphs it draws as empty boxes, so `auto' does not trust its answer.
The predicate is a function -- not an inline call -- so a check can
stub the build the way it stubs the visibility of a frame."
  (featurep 'android))

(defun yeah-faces--available-p (family)
  "Return non-nil when the display carries the font FAMILY.
An absent family is not a neutral remapping: the display would draw
the buffer in whatever font it substitutes for a name it does not
know -- a proportional face in a monospace buffer, measured on a
real frame of Emacs 30.2 -- so the family is asked for by name."
  (and (stringp family)
       (not (string-empty-p family))
       (member family (font-family-list))
       t))

(defun yeah-faces--android-font-ready-p ()
  "Return non-nil when the display may be trusted with a glyph.
Off the Android build the display's own font handling and
`char-displayable-p' are trusted.  On the port the font fallback
answers `char-displayable-p' for private-use glyphs it draws as empty
boxes (the walks of 2026-12-23 and 2026-12-24), so trust is asked of
the bundled decoration family by name instead: the APK ships Symbols
Nerd Font Mono and `yeah-look--register-font' of the yeah-mobile fork
puts it in place (wave i274).  A phone that really carries the family
is ready; a build without it -- a batch, or a fontless asset tree --
is not.  One predicate serves the `auto' icon policy and the chrome
glyphs alike, so a surface cannot trust a glyph the policy refuses."
  (or (not (yeah-faces--android-build-p))
      (yeah-faces--available-p yeah-faces--icon-font-family)))

(defun yeah-faces-adopt ()
  "Make the current buffer read in the type of Yeah.
Every surface of Yeah calls this when its mode starts: the default
and the fixed-pitch faces take `yeah-faces-mono-family', and the
variable-pitch face takes `yeah-faces-prose-family'.  The
remappings are local to the buffer and ride on top of the type of
the frame -- the height, the weight and the colors stay the
frame's, so a scale that steps the frame down still steps the
surface down.  A family the display does not carry is not
remapped, and a nil family leaves its face alone.  Return the
remapping table of the buffer."
  (dolist (entry (list (cons 'default yeah-faces-mono-family)
                       (cons 'fixed-pitch yeah-faces-mono-family)
                       (cons 'variable-pitch yeah-faces-prose-family)))
    (when (yeah-faces--available-p (cdr entry))
      (let ((remap (list (car entry) :family (cdr entry))))
        (setq-local face-remapping-alist
              (cons remap (delete remap face-remapping-alist))))))
  face-remapping-alist)

(defun yeah-faces-glyph (glyph &optional fallback)
  "Return GLYPH when the display can be trusted to draw it.
Otherwise return FALLBACK, or nil when FALLBACK is absent.  Trust is
the readiness of the display (`yeah-faces--android-font-ready-p'): off
the Android build the display is believed; on the port the bundled
decoration family must be present by name, because the font fallback
answers `char-displayable-p' for glyphs it draws as empty boxes (the
walks of 2026-12-23 and 2026-12-24).  A ready phone draws the marker;
a fontless build keeps the text it was given.  A nil or empty GLYPH
answers FALLBACK: decoration is an addition, never a replacement of
the text."
  (if (and (stringp glyph)
           (not (string-empty-p glyph))
           (yeah-faces--android-font-ready-p)
           (fboundp 'char-displayable-p)
           (char-displayable-p (string-to-char glyph)))
      glyph
    fallback))

(defun yeah-faces-icon (kind face)
  "Return the default decoration icon of KIND in FACE, or nil.
KIND names a semantic kind (`running', `success', `grants' and their
neighbors); the icon is the one `yeah-faces--kind-specs' names for it,
rendered through the Nerd Icons provider.  The same policy as every
decoration applies: `yeah-icons', the display, the fonts and the
Android build all have to agree before a glyph rides the text; nil
means the text alone."
  (yeah-faces--icon kind nil face))

(defun yeah-faces-install-icons ()
  "Install the decoration font of Yeah into the person's fonts.
Copies the bundled Symbols Nerd Font Mono into
`yeah-faces-icon-font-dir' and refreshes the font cache of that
directory, so the private-use glyphs of the mode line and the journal
render on this station.  No root and no system configuration: the
font lives in the person's own fonts directory, and a second call
just refreshes the copy.  On a station without fontconfig the file is
still copied -- a display that cannot use it never draws the glyphs
anyway.  Interactively this is the road to the icons of the mode line
and the journal; the policy of `yeah-icons' stays what it was."
  (interactive)
  (let* ((lib (file-name-directory
               (or (locate-library "yeah-faces") "")))
         (root (expand-file-name ".." lib))
         (source (expand-file-name
                  yeah-faces-icon-font
                  (expand-file-name "fonts" root)))
         (dir (expand-file-name yeah-faces-icon-font-dir))
         (target (expand-file-name yeah-faces-icon-font dir)))
    (unless (and (file-exists-p source) (file-regular-p source))
      (user-error "The decoration font is missing: %s" source))
    (make-directory dir 'parents)
    (copy-file source target 'ok-if-exists)
    (when (executable-find "fc-cache")
      (call-process "fc-cache" nil nil nil "-f" dir))
    (message "Yeah: the decoration font is in %s; a new frame draws the icons"
             dir)))

(defun yeah-faces-second-font-p ()
  "Return non-nil when the display has a second font the prose can trust.
A graphic display with more than one font has one, and Emacs falls back
to another font for a character the chosen font lacks.  The Android
build promises neither: its fallback draws a missing letter as the
glyphless box (the walks of 2026-12-23 and 2026-12-24), and a
proportional font without the letters of the person's language would
box the whole message -- so the prose keeps the default type there.
A text terminal has one font set and no families to choose.  The
predicate is a function -- not an inline call -- so a check can stub
the display the way it stubs the build."
  (and (display-graphic-p)
       (display-multi-font-p)
       (not (yeah-faces--android-build-p))))

(defun yeah-faces--icon (kind override face)
  "Return an icon for KIND with FACE, or nil when it is unavailable.
OVERRIDE is a literal icon string, `never', or nil for the default icon."
  (unless (or (eq yeah-icons 'never)
              (eq override 'never)
              ;; The Android build cannot be trusted to say whether a
              ;; private-use glyph renders -- its font fallback answers
              ;; `char-displayable-p' for glyphs it draws as empty
              ;; boxes.  The blanket refusal of `auto' here predates
              ;; the APK bundling Symbols Nerd Font Mono (the port
              ;; ships the font and `yeah-look--register-font' of the
              ;; yeah-mobile fork puts it in place), so `auto' now asks
              ;; the build for the family by name instead of refusing
              ;; outright: a phone that really carries the font draws
              ;; the icon, and a build without it -- a batch, or a
              ;; fontless asset tree -- keeps the text.  `always'
              ;; stays the person's verified opt-in and is asked
              ;; nothing.
              (and (eq yeah-icons 'auto)
                   (not (yeah-faces--android-font-ready-p)))
              (not (display-multi-font-p))
              (not (fboundp 'char-displayable-p)))
    (let ((glyph
           (cond
            ((stringp override) override)
            (override nil)
            (t
             (when-let* ((name (plist-get (yeah-faces--kind-spec kind) :icon)))
               (when-let* ((provider (yeah-faces--icon-provider)))
                 (condition-case nil
                     (funcall provider name :face face :height 1.0 :v-adjust 0.0)
                   (error nil))))))))
      (when (and (stringp glyph)
                 (not (string-empty-p glyph))
                 (condition-case nil
                     ;; `char-displayable-p' takes a CHARACTER: given the
                     ;; glyph string it signals wrong-type-argument, and
                     ;; swallowing that error answered nil for every icon
                     ;; on every display (the phone walk of 2026-12-29).
                     ;; Ask it about the first character of the glyph.
                     (char-displayable-p (string-to-char glyph))
                   (error nil)))
        (if (stringp override)
            (propertize glyph 'face face)
          glyph)))))

(defun yeah-faces-label (kind label &optional icon)
  "Return LABEL with the semantic face and optional icon for KIND.
KIND names a role or presentation state, such as `user', `assistant',
`tool', `metadata', `code', `output', `pending', `running', `success',
`warning' or `error'.  A nil or blank LABEL becomes a nonempty readable
default.  ICON is a literal icon string, `never' to suppress an icon for
this call, or nil to use KIND's optional Nerd Icon.  Text remains when the
icon package, display or glyph is unavailable."
  (let* ((spec (yeah-faces--kind-spec kind))
         (face (plist-get spec :face))
         (text (yeah-faces--label-text label (plist-get spec :label)))
         (plain (substring-no-properties text))
         (rendered (propertize text 'face face))
         (glyph (yeah-faces--icon kind icon face)))
    (propertize (if glyph
                    (concat glyph " " rendered)
                  rendered)
                'help-echo plain)))

(defface yeah-faces-chip
  '((t :box (:line-width 1 :style flat-button)))
  "Face of a status chip.
The box rides on the face's own foreground: the semantic face merged
under it colors the label, and a theme that changes the foreground
changes the chip with it.  A display that cannot draw boxes draws the
text alone."
  :group 'yeah-faces)

(defface yeah-faces-block
  '((((class color) (background light))
     :extend t :background "grey95")
    (((class color) (background dark))
     :extend t :background "grey20"))
  "Face of an output block: the whole body of a tool result.
The background follows the frame's light or dark side and extends to
the edge of the window, the way a source block of Org does; the words
inside keep the faces they were given."
  :group 'yeah-faces)

(defface yeah-faces-diff-added
  '((t :inherit diff-added))
  "Face of an added line in the output of a tool.
A result that carries a hunk header is a diff, and an added line
says so with the standard face of additions."
  :group 'yeah-faces)

(defface yeah-faces-diff-removed
  '((t :inherit diff-removed))
  "Face of a removed line in the output of a tool."
  :group 'yeah-faces)

(defface yeah-faces-diff-hunk
  '((t :inherit diff-hunk-header))
  "Face of a hunk header in the output of a tool."
  :group 'yeah-faces)

(defun yeah-faces-status (state &optional label chip)
  "Return a readable status label for STATE.
STATE may be a run state or a tool outcome.  LABEL overrides the default
human-readable state name; a nil or blank LABEL still produces text.  CHIP
non-nil draws the label as a chip: the semantic face stays the color, and
the chip box rides on it -- the text is the same either way.  The semantic
face, the optional icon and the chip are additions, never the only
indication of state."
  (let* ((normalized (yeah-faces--normalize-kind state))
         (kind (or (cdr (assq normalized yeah-faces--status-kinds)) 'metadata))
         (text (yeah-faces--label-text
                label (yeah-faces--humanize normalized "Unknown")))
         (rendered (yeah-faces-label kind text)))
    (when chip
      (add-face-text-property
       0 (length rendered) 'yeah-faces-chip 'append rendered))
    (propertize rendered
                'help-echo (format "State: %s" (substring-no-properties text)))))

(defun yeah-faces-metadata (label &optional width)
  "Return single-line metadata LABEL with a dimmed face.
When WIDTH is a positive integer, limit the result to that many display
columns with an ellipsis.  The untruncated, unpropertized text is retained
in `help-echo'.  A nil or blank LABEL becomes \"Details\"."
  (when (and width (not (and (integerp width) (> width 0))))
    (user-error "Yeah-faces: metadata width must be a positive integer"))
  (let* ((text (string-trim
                (replace-regexp-in-string
                 "[[:space:]]+" " "
                 (yeah-faces--label-text label "Details"))))
         (text (yeah-faces--label-text text "Details"))
         (plain (substring-no-properties text))
         (shown (if width
                    (truncate-string-to-width text width nil nil "…")
                  text)))
    (propertize shown 'face 'yeah-faces-metadata 'help-echo plain)))

(defun yeah-faces-button (label action &optional help-echo)
  "Return a local text button labelled LABEL bound to ACTION.
ACTION receives no arguments.  HELP-ECHO defaults to an activation hint.
A nil or blank LABEL becomes \"Action\".  The returned string carries its
own button keymap; no global keybinding or buffer is created or changed."
  (unless (functionp action)
    (user-error "Yeah-faces: button action must be a function"))
  (let* ((text (yeah-faces--label-text label "Action"))
         (plain (substring-no-properties text))
         (hint (yeah-faces--label-text
                help-echo (format "Activate %s (RET or mouse-1)" plain)))
         (rendered (propertize text 'face 'yeah-faces-button)))
    (propertize
     (buttonize rendered (lambda (_button) (funcall action)) nil hint)
     'face 'yeah-faces-button)))

(provide 'yeah-faces)
;;; yeah-faces.el ends here

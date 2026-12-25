;;; yeah-type-scale.el --- the type of a phone frame follows its window -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A phone window is not one size: a split screen halves it, the
;; keyboard eats its height, a rotation swaps its sides.  The type
;; that filled the whole screen overflows a small one, so the default
;; face of the frame steps down -- one step while the frame is merely
;; small, the floor while it is tiny -- and climbs back when the
;; window grows again.
;;
;; The scale is the phone's own: it is on by default, and only the
;; Android build on a graphic display ever applies it.  A desktop
;; window that shrinks keeps the person's type -- the desktop has its
;; own answer in `text-scale-adjust', and a silent change of a global
;; font there would be a surprise, not a courtesy.
;;
;; The measure is the frame's pixel grid read at the base type, so
;; the scale cannot move its own answer: a step of the font changes
;; neither the frame's pixels nor the base metrics the answer is
;; computed from, and a second application of the same frame answers
;; the same height.  The floor is bounded in both worlds -- the scale
;; never falls below `yeah-type-scale-floor' and the height never
;; falls below `yeah-type-scale-minimum-height' -- so a small window
;; reads smaller, never microscopic.

;;; Code:

(require 'yeah-faces)

(defgroup yeah-type-scale nil
  "The type of a phone frame follows the size of its window."
  :group 'yeah)

(defcustom yeah-type-scale t
  "When the phone steps the default type down in a small frame.
The scale is on by default and only the phone applies it: a
desktop or batch frame never changes the person's type on its
own.  Set this to nil to keep the base type in every frame; the
frames that were stepped down climb back."
  :type 'boolean
  :group 'yeah-type-scale)

(defcustom yeah-type-scale-short-lines 24
  "Lines below which a phone frame counts as short.
The lines are the frame's pixel height read at the base type, so
the count does not move when the type itself steps down."
  :type 'integer
  :group 'yeah-type-scale)

(defcustom yeah-type-scale-narrow-columns 28
  "Columns below which a phone frame counts as narrow.
The columns are the frame's pixel width read at the base type.
A split screen reads narrow; a full portrait screen does not."
  :type 'integer
  :group 'yeah-type-scale)

(defcustom yeah-type-scale-step 0.9
  "Scale of one step down in a small frame.
A float between 0 and 1: 0.9 steps a 14pt base down to 12.6pt."
  :type 'float
  :group 'yeah-type-scale)

(defcustom yeah-type-scale-floor 0.8
  "Scale the type never falls below.
A float between 0 and 1, not above `yeah-type-scale-step': the
floor answers a tiny frame, and with the absolute floor of
`yeah-type-scale-minimum-height' it keeps the type readable
instead of microscopic."
  :type 'float
  :group 'yeah-type-scale)

(defcustom yeah-type-scale-minimum-height 100
  "Default face height, in tenths of a point, the type never falls below.
100 is 10pt.  A base already below the floor is small enough and
is never raised."
  :type 'integer
  :group 'yeah-type-scale)

(defun yeah-type-scale--phone-p ()
  "Return non-nil when this Emacs draws its frames on the phone.
The Android build on a graphic display is the phone.  Neither the
desktop nor the batch run of a check moves the type of the person."
  (and (display-graphic-p)
       (yeah-faces--android-build-p)))

(defun yeah-type-scale--height (base lines columns)
  "Return the default height BASE takes in a grid of LINES by COLUMNS.
BASE is the unscaled height in tenths of a point; LINES and
COLUMNS count the text grid the frame shows at the base size, not
at the stepped size.  A frame short on lines or narrow on columns
steps down by `yeah-type-scale-step'; a frame below half of
either bound takes `yeah-type-scale-floor'.  The answer stays at
BASE when the grid is roomy, never rises above BASE, and never
falls below `yeah-type-scale-minimum-height'."
  (let* ((short-p (< lines yeah-type-scale-short-lines))
         (narrow-p (< columns yeah-type-scale-narrow-columns))
         (tiny-p (or (< lines (max 1 (/ yeah-type-scale-short-lines 2)))
                     (< columns (max 1 (/ yeah-type-scale-narrow-columns 2)))))
         (scale (cond
                 (tiny-p yeah-type-scale-floor)
                 ((or short-p narrow-p) yeah-type-scale-step)
                 (t 1.0)))
         (height (round (* base scale))))
    (min base (max yeah-type-scale-minimum-height height))))

(defun yeah-type-scale--capture (frame)
  "Return the base type of FRAME as (RESTORE . HEIGHT), or nil.
RESTORE is the value `set-face-attribute' takes to put the frame
back: the height the default face carries now, which is
`unspecified' when the frame's font owns the size.  HEIGHT is the
unscaled size in tenths of a point -- RESTORE itself when it is a
number of at least one point, or ten times the point size of the
frame's font when the font owns it.  Nil answers a frame whose
base cannot be named: a type scale without a base is a guess, and
a guess is refused."
  (let* ((restore (face-attribute 'default :height frame))
         (height (and (numberp restore) (>= restore 10) restore)))
    (unless height
      (let ((font (frame-parameter frame 'font))
            (size nil))
        (when (fontp font)
          (setq size (ignore-errors (font-get font :size))))
        (when (and (numberp size) (> size 0))
          (setq height (round (* 10 size))))))
    (and height (cons restore height))))

(defun yeah-type-scale--grid (frame base)
  "Return the text grid FRAME carries at BASE, as (LINES . COLUMNS).
The pixels of the frame are read against the base metrics: when
the current type is already stepped down, the measured metrics
are scaled back by BASE over the current height, so a step the
scale itself took cannot move the grid the answer reads.  The
scaling runs on exact integer ratios: a metric that divides
evenly divides evenly, and no float of the way rounds a column
away."
  (let* ((current (face-attribute 'default :height frame))
         (stepped (and (numberp current) (>= current 10)))
         (height (max 1 (frame-char-height frame)))
         (width (max 1 (frame-char-width frame))))
    (cons
     (if stepped
         (floor (/ (* (frame-pixel-height frame) current)
                   (* height base)))
       (/ (frame-pixel-height frame) height))
     (if stepped
         (floor (/ (* (frame-pixel-width frame) current)
                   (* width base)))
       (/ (frame-pixel-width frame) width)))))

(defun yeah-type-scale--restore (frame)
  "Return the default face of FRAME to the base the scale captured.
Answer t when a captured base was restored, nil when the frame
carried none."
  (let ((base (frame-parameter frame 'yeah-type-scale-base)))
    (if (not base)
        nil
      (set-face-attribute 'default frame :height (car base))
      (set-frame-parameter frame 'yeah-type-scale-base nil)
      t)))

(defun yeah-type-scale-update-frame (frame)
  "Bring the default type of FRAME to the size its window deserves.
The gate is the phone itself: only the Android build on a graphic
display moves the type, and `yeah-type-scale' nil keeps every
frame at its base.  The base is captured once, before the first
step down, and the update is idempotent: a frame whose grid did
not change is not touched.  Return the height that was set, t
when a captured base was restored, nil when the frame was left
alone."
  (when (frame-live-p frame)
    (if (not (and yeah-type-scale (yeah-type-scale--phone-p)))
        (yeah-type-scale--restore frame)
      (let ((base (frame-parameter frame 'yeah-type-scale-base)))
        (unless base
          (setq base (yeah-type-scale--capture frame))
          (when base
            (set-frame-parameter frame 'yeah-type-scale-base base)))
        (when base
          (let* ((height (cdr base))
                 (grid (yeah-type-scale--grid frame height))
                 (wanted (yeah-type-scale--height
                          height (car grid) (cdr grid)))
                 (current (face-attribute 'default :height frame)))
            (cond
             ((and (>= wanted height) (not (equal current (car base))))
              (set-face-attribute 'default frame :height (car base))
              t)
             ((and (< wanted height) (not (equal wanted current)))
              (set-face-attribute 'default frame :height wanted)
              wanted)
             (t nil))))))))

(defun yeah-type-scale--on-size-change (frame)
  "Answer the size change of FRAME with the type it deserves."
  (yeah-type-scale-update-frame frame))

(defun yeah-type-scale--on-new-frame (frame)
  "Answer a FRAME that was just made with the type it deserves."
  (yeah-type-scale-update-frame frame))

(defun yeah-type-scale--on-font-change ()
  "Drop the captured bases: a font the person chose moved them.
`set-frame-font' says nothing about the frame it touched, so every
base is forgotten and every live frame is measured again."
  (dolist (frame (frame-list))
    (set-frame-parameter frame 'yeah-type-scale-base nil))
  (yeah-type-scale-update))

(defun yeah-type-scale--install ()
  "Watch the frames of the phone for the size of their windows.
Idempotent: a second call adds no second watcher."
  (add-hook 'window-size-change-functions #'yeah-type-scale--on-size-change)
  (add-hook 'after-make-frame-functions #'yeah-type-scale--on-new-frame)
  (when (boundp 'after-setting-font-hook)
    (add-hook 'after-setting-font-hook #'yeah-type-scale--on-font-change)))

(defun yeah-type-scale--uninstall ()
  "Stop watching the frames of the phone."
  (remove-hook 'window-size-change-functions #'yeah-type-scale--on-size-change)
  (remove-hook 'after-make-frame-functions #'yeah-type-scale--on-new-frame)
  (when (boundp 'after-setting-font-hook)
    (remove-hook 'after-setting-font-hook #'yeah-type-scale--on-font-change)))

;;;###autoload
(defun yeah-type-scale-update (&optional frame)
  "Bring the type of FRAME, or of every live frame, to its window's size.
The person calls this after changing the base by hand, and the
module itself calls it when a frame is made or resized.  On the
desktop it answers nil and touches nothing: the type of the
desktop is the person's, not the module's."
  (interactive)
  (if frame
      (yeah-type-scale-update-frame frame)
    (let (touched)
      (dolist (live (frame-list))
        (setq touched (or (yeah-type-scale-update-frame live) touched)))
      touched)))

(when (and yeah-type-scale (yeah-type-scale--phone-p))
  (yeah-type-scale--install)
  (yeah-type-scale-update))

(provide 'yeah-type-scale)
;;; yeah-type-scale.el ends here

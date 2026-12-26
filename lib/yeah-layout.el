;;; yeah-layout.el --- the one owner of Yeah's window geometry -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; One module owns where Yeah's surfaces appear.  The journal shows
;; in the main window; the composer (and the sidebar, which owns its
;; own side window) live at the frame's edges, where Emacs itself
;; protects them from the `pop-to-buffer' of unrelated buffers.  Every
;; Yeah surface that used to pop over the person's work goes through
;; here instead: six call sites opened windows on top of each other,
;; and the phone showed the pile (2026-12-20).
;;
;; This module decides geometry only.  What a composer sends, what a
;; journal renders and what the sidebar lists belong to their own
;; modules; the layout never reads a journal and never keeps state of
;; its own -- the window configuration of the frame is the state.

;;; Code:

(require 'cl-lib)
(require 'subr-x)

(defgroup yeah-layout nil
  "The window geometry of Yeah's surfaces."
  :group 'yeah)

(defcustom yeah-layout-composer-height 5
  "Lines of the composer's bottom window.
A prompt is a paragraph, not a screen: the window is narrow by
design, and the frame it draws tells the rest of its shape."
  :type 'integer
  :group 'yeah-layout)

(defun yeah-layout--side-p (window)
  "Return non-nil when WINDOW is a side window of any side."
  (and (window-live-p window)
       (window-parameter window 'window-side)))

(defun yeah-layout--main-window (&optional frame)
  "Return the plain window of FRAME that is not a side window.
The selected window wins when it is plain, so commands act where
the person looks; otherwise the first plain window of the frame.
A frame of side windows alone has no home for a journal, and that
is an error instead of a guess."
  (let ((frame (or frame (selected-frame))))
    (or (and (not (yeah-layout--side-p (selected-window)))
             (selected-window))
        (cl-find-if (lambda (window)
                      (not (yeah-layout--side-p window)))
                    (window-list frame))
        (signal 'user-error
                (list "yeah-layout: the frame has no main window")))))

(defun yeah-layout-composer-window ()
  "Return the live bottom window with a composer in it, or nil."
  (cl-find-if
   (lambda (window)
     (and (eq (window-parameter window 'window-side) 'bottom)
          (buffer-live-p (window-buffer window))
          (with-current-buffer (window-buffer window)
            (derived-mode-p 'yeah-compose-mode))))
   (window-list)))

(defun yeah-layout-hide-composer ()
  "Delete the live bottom composer window.
Return non-nil when a window was deleted, nil when no composer
window was live: the caller that wants a composer then opens the
composer of the session it is looking at."
  (when-let* ((window (yeah-layout-composer-window)))
    (delete-window window)
    t))

;;;###autoload
(defun yeah-layout-show (buffer &optional select)
  "Show BUFFER in the main window of the frame.
SELECT also moves the selection there.  This is the one road for a
Yeah surface that used to call `pop-to-buffer': the main window is
the home of the current session, and a Yeah window never opens on
top of another one."
  (unless (buffer-live-p buffer)
    (signal 'user-error (list "yeah-layout-show: BUFFER is not live")))
  (let ((window (yeah-layout--main-window)))
    (set-window-buffer window buffer)
    (when select (select-window window))
    buffer))

;;;###autoload
(defun yeah-layout-show-composer (buffer &optional select)
  "Show the composer BUFFER in the bottom window of the frame.
A live composer window is retargeted to BUFFER -- switching the
current session switches the composer with it -- and no second
bottom window is ever created.  SELECT moves the selection into
the composer, where its mode raises the system keyboard."
  (unless (buffer-live-p buffer)
    (signal 'user-error (list "yeah-layout-show-composer: BUFFER is not live")))
  (with-current-buffer buffer
    (unless (derived-mode-p 'yeah-compose-mode)
      (signal 'user-error
              (list "yeah-layout-show-composer: BUFFER is not a composer"))))
  (let ((window (yeah-layout-composer-window)))
    (if (window-live-p window)
        (set-window-buffer window buffer)
      (setq window
            (display-buffer
             buffer
             `(display-buffer-in-side-window
               (side . bottom) (slot . 0)
               (window-height . ,yeah-layout-composer-height)))))
    (when select (select-window window))
    buffer))

(defun yeah-layout--margins (total body)
  "Return (LEFT . RIGHT) columns that center BODY in TOTAL, or nil.
Nil when the window cannot spare the body plus a breathing edge of
four columns on each side: a window narrower than its body fills
itself edge to edge.  TOTAL is the window's whole column span with
its margins included, so a change of the margins never changes the
answer."
  (when (and (integerp total) (> total 0)
             (integerp body) (> body 0) (< body total))
    (let ((margin (/ (- total body) 2)))
      (when (>= margin 4)
        (cons margin margin)))))

(defun yeah-layout-center (window body)
  "Center BODY columns of text in WINDOW, or clear its margins.
Return the margins when they were set, nil when the window cannot
spare the body and the margins were cleared instead."
  (if-let* ((margins (yeah-layout--margins (window-total-width window) body)))
      (progn
        (set-window-margins window (car margins) (cdr margins))
        margins)
    (set-window-margins window 0 0)
    nil))

(defun yeah-layout-question-window ()
  "Return the live window with an approval question in it, or nil.
The window carries the `yeah-question' parameter the show road set,
so this module names no buffer of another module: the parameter is
the whole contract between the layout and the view."
  (cl-find-if
   (lambda (window)
     (and (window-live-p window)
          (window-parameter window 'yeah-question)))
   (window-list)))

(defun yeah-layout--question-height (window)
  "Return the height of the question window WINDOW.
The question carries its own text and its own answers: the window
gets the room the buffer needs, capped at three fifths of the frame
-- a question that outgrows the cap scrolls inside its window while
the layout under it stays the person's."
  (let ((needed
         (with-current-buffer (window-buffer window)
           (+ 2 (count-lines (point-min) (point-max)))))
        (cap (max 10 (floor (* 0.6 (frame-height
                                    (window-frame window)))))))
    (min needed cap)))

(defun yeah-layout-show-question (buffer &optional select)
  "Show BUFFER -- an approval question -- in a temporary window.
The question is a visitor, not a resident: it appears the way a
scratch window appears, in a bottom window of its own that carries
the `yeah-question' parameter, and the layout under it -- the
journal, the composer -- stays exactly where the person left it.
The window goes away when the question is answered; the road back
is `yeah-layout-hide-question'.  SELECT moves the selection into
the question."
  (unless (buffer-live-p buffer)
    (signal 'user-error
            (list "yeah-layout-show-question: BUFFER is not live")))
  (let ((window (display-buffer
                 buffer
                 `(display-buffer-in-side-window
                   (side . bottom) (slot . -1)
                   (window-height .
                    yeah-layout--question-height)))))
    (set-window-parameter window 'yeah-question t)
    (when select (select-window window))
    buffer))

(defun yeah-layout-hide-question ()
  "Delete the window with the approval question in it.
Return non-nil when a window was deleted, nil when no question
window was live.  The space returns to the layout the person had --
the question never replaced it, so there is nothing to restore."
  (when-let* ((window (yeah-layout-question-window)))
    (condition-case nil
        (progn (delete-window window) t)
      (error nil))))

(provide 'yeah-layout)
;;; yeah-layout.el ends here

(defun yeah-layout-thin-dividers (frame)
  "Draw one-pixel window dividers on FRAME and remember what carried.
Yeah sets the right and the bottom divider of the frame to one pixel
and turns `window-divider-mode' on for the lines to draw -- thin
lines between the windows, not a wallpaper.  What the frame carried
before is kept in the frame parameter `yeah-layout--thin' and put
back by `yeah-layout-thin-dividers-reset'.  A text terminal has no
pixels to divide and is left alone."
  (when (and (display-graphic-p) (frame-live-p frame)
             (not (frame-parameter frame 'yeah-layout--thin)))
    (set-frame-parameter
     frame 'yeah-layout--thin
     (list (frame-parameter frame 'right-divider-width)
           (frame-parameter frame 'bottom-divider-width)
           window-divider-mode))
    (set-frame-parameter frame 'right-divider-width 1)
    (set-frame-parameter frame 'bottom-divider-width 1)
    (unless window-divider-mode (window-divider-mode 1))))

(defun yeah-layout-thin-dividers-reset (frame)
  "Return FRAME's dividers to what they carried before the thin lines
of `yeah-layout-thin-dividers'.  Without the marker of that function
the frame is not ours to restore, and nothing happens."
  (when (frame-parameter frame 'yeah-layout--thin)
    (let ((prev (frame-parameter frame 'yeah-layout--thin)))
      (set-frame-parameter frame 'right-divider-width (nth 0 prev))
      (set-frame-parameter frame 'bottom-divider-width (nth 1 prev))
      (when (nth 2 prev)
        (unless window-divider-mode (window-divider-mode 1)))
      (when (and (not (nth 2 prev)) window-divider-mode)
        (window-divider-mode -1))
      (set-frame-parameter frame 'yeah-layout--thin nil))))

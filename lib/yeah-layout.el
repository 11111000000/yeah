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
  "Return the live bottom window that shows a composer, or nil."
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

(provide 'yeah-layout)
;;; yeah-layout.el ends here

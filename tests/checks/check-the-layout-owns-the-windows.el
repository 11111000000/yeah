;;; check-the-layout-owns-the-windows.el --- the geometry -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it under the terms of
;; the Apache License, Version 2.0.

;;; Commentary:
;;
;; Six call sites of `pop-to-buffer' opened Yeah surfaces on top of
;; each other, and the phone showed the pile: the journal, the
;; composer, the session list, the approval, the diff and the doctor
;; all decided their own geometry.  This check holds the one owner:
;; a surface shows in the main window and never adds a window, the
;; composer lives in the one bottom side window and retargets to the
;; composer of the current session instead of stacking, and hiding
;; deletes that window once.
;;
;; The verdict is decided by construction: the control of the claim
;; turns `yeah-layout-show' back into `pop-to-buffer', and the check
;; then fails by its own assertion, because the windows stack again.
;;
;; Exit codes: 0 -- the layout owns the windows; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-compose)
(require 'yeah-layout)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--reset-frame ()
  "Delete every side window and leave one plain window."
  (dolist (window (window-list))
    (when (window-parameter window 'window-side)
      (ignore-errors (delete-window window))))
  (ignore-errors (delete-other-windows)))

(defun yeah-check--nonnil (value)
  "Record a failure when VALUE is nil."
  (unless value
    (push "a layout command answered nil" yeah-check--failures)))

(defun yeah-check--composer (name)
  "Open the composer of session NAME and return its buffer."
  (yeah-compose-open (lambda (&rest _) nil) :ask nil name))

(unwind-protect
    (progn
      (yeah-check--reset-frame)
      ;; a surface shows in the main window, and no window opens on top
      (let ((a (generate-new-buffer "*layout check a*"))
            (b (generate-new-buffer "*layout check b*")))
        (let ((windows-before (length (window-list))))
          (yeah-layout-show a)
          (unless (eq (window-buffer (yeah-layout--main-window)) a)
            (push "a surface did not show in the main window"
                  yeah-check--failures))
          (yeah-layout-show b)
          (unless (eq (window-buffer (yeah-layout--main-window)) b)
            (push "the second surface did not replace the first in place"
                  yeah-check--failures))
          (unless (= (length (window-list)) windows-before)
            (push "showing a surface added a window"
                  yeah-check--failures)))
        (kill-buffer a)
        (kill-buffer b))
      ;; a surface never takes a side window: with the composer
      ;; selected, the surface still shows in the main window
      (let* ((composer (yeah-check--composer "layout-check-side"))
             (side (yeah-layout-composer-window))
             (main (cl-find-if (lambda (window)
                                 (not (window-parameter window
                                                        'window-side)))
                               (window-list)))
             (surface (generate-new-buffer "*layout check surface*")))
        (unless (and (window-live-p side) (window-live-p main)
                     (not (eq side main)))
          (push "the frame did not hold a side window and a main window"
                yeah-check--failures))
        (select-window side)
        (yeah-layout-show surface)
        (unless (eq (window-buffer main) surface)
          (push "a surface showed in a side window instead of the main one"
                yeah-check--failures))
        (unless (and (window-live-p side)
                     (eq (window-buffer side) composer))
          (push "showing a surface displaced the composer"
                yeah-check--failures))
        (kill-buffer surface)
        (kill-buffer composer))
      ;; the composer: one bottom window, retargeted, never stacked
      (let ((composer-a (yeah-check--composer "layout-check-a"))
            (composer-b (yeah-check--composer "layout-check-b")))
        (let ((window (yeah-layout-composer-window)))
          (unless (and (window-live-p window)
                       (eq (window-parameter window 'window-side) 'bottom))
            (push "the composer did not open in the bottom side window"
                  yeah-check--failures))
          (unless (and (window-live-p window)
                       (eq (window-buffer window) composer-b))
            (push "the composer of the current session did not take the window"
                  yeah-check--failures))
          (let ((windows-with-composer (length (window-list))))
            (yeah-check--nonnil (yeah-layout-show-composer composer-a))
            (unless (and (window-live-p window)
                         (eq (window-buffer window) composer-a))
              (push "retargeting the composer did not keep one window"
                    yeah-check--failures))
            (unless (= (length (window-list)) windows-with-composer)
              (push "retargeting the composer stacked a second window"
                    yeah-check--failures))))
        (kill-buffer composer-a)
        (kill-buffer composer-b))
      ;; hiding deletes the bottom window once
      (let ((composer (yeah-check--composer "layout-check-hide")))
        (unless (yeah-layout-hide-composer)
          (push "hiding did not delete the live composer window"
                yeah-check--failures))
        (when (yeah-layout-composer-window)
          (push "the composer window survived its own hiding"
                yeah-check--failures))
        (when (yeah-layout-hide-composer)
          (push "hiding without a live composer pretended to delete one"
                yeah-check--failures))
        (kill-buffer composer)))
  (yeah-check--reset-frame))

(defun should-nonnil (value)
  "Signal a failure when VALUE is nil."
  (unless value
    (push "a layout command answered nil" yeah-check--failures)))

(dolist (failure yeah-check--failures)
  (message "layout-windows: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0))

;;; check-the-layout-owns-the-windows.el ends here

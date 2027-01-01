;;; check-the-sidebar-is-a-page-on-a-narrow-frame.el --- the narrow frame -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The verifier of the claim `the-sidebar-is-a-page-on-a-narrow-frame':
;; on the compact layout a frame that cannot spare the page's minimum
;; beside a 34-column sidebar shows the list as the page -- as wide as
;; the frame -- and the close brings the journal back; a frame that
;; can spare the columns keeps the side window of today; without the
;; compact mode every frame keeps the roads it always had.
;;
;; Honest limit: a batch frame proves the window algebra, not the
;; finger on glass; the device smoke proves the tap.
;;
;; Exit codes: 0 -- every invariant holds; 1 -- something does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-sidebar)
(require 'yeah-layout)

(defvar check-sb--failures nil
  "The failures this check found.")

(defun check-sb--note (ok what)
  "Record WHAT unless OK holds."
  (unless ok
    (push what check-sb--failures)))

(defun check-sb--reset (columns lines)
  "Leave one plain window on a frame of COLUMNS by LINES."
  (dolist (window (window-list))
    (when (window-parameter window 'window-side)
      (ignore-errors (delete-window window))))
  (ignore-errors (delete-other-windows))
  (set-frame-size (selected-frame) columns lines t)
  (dolist (window (window-list))
    (set-window-parameter window 'yeah-sidebar-return nil))
  (set-window-buffer (selected-window)
                     (get-buffer-create "*check-sb journal*"))
  (select-window (selected-window)))

(defun check-sb--wide-holds ()
  "Non-nil when every live window is as wide as the frame's root."
  (let ((width (window-total-width (frame-root-window))))
    (cl-every (lambda (window)
                (= (window-total-width window) width))
              (window-list))))

(defun check-sb--run-narrow (columns lines expect-side)
  "On a frame of COLUMNS by LINES open the sidebar and note what the
EXPECT-SIDE case requires.  Return the journal window."
  (check-sb--reset columns lines)
  (let ((journal (window-buffer (selected-window)))
        (journal-window (selected-window)))
    (yeah-sidebar-show "/tmp")
    (let ((window (get-buffer-window "*Yeah Sidebar*")))
      (check-sb--note
       (window-live-p window)
       "the sidebar has no window")
      (when (window-live-p window)
        (if expect-side
            (progn
              (check-sb--note
               (eq (window-parameter window 'window-side) 'left)
               "the sidebar is not a left side window")
              (check-sb--note
               (eq (window-buffer (selected-window)) journal)
               "the side window displaced the journal"))
          (check-sb--note
           (= (window-total-width window)
              (window-total-width (frame-root-window)))
           "the sidebar is a column on a narrow frame")
          (check-sb--note
           (eq (window-buffer window) (get-buffer "*Yeah Sidebar*"))
           "the sidebar buffer is not shown")
          (check-sb--note
           (window-parameter window 'yeah-sidebar-return)
           "the page forgot the journal it replaced")
          (dolist (w (window-list))
            (check-sb--note
             (= (window-total-width w)
                (window-total-width (frame-root-window)))
             "a column stands on the frame")))))
    journal-window))

(condition-case err
    (progn
      ;; 1. compact off: the side window of today on a narrow frame
      (yeah-layout-compact-mode -1)
      (check-sb--reset 56 40)
      (let ((journal (window-buffer (selected-window))))
        (yeah-sidebar-show "/tmp")
        (let ((window (get-buffer-window "*Yeah Sidebar*")))
          (check-sb--note
           (and (window-live-p window)
                (eq (window-parameter window 'window-side) 'left))
           "without the compact mode the sidebar is not a side window")
          (check-sb--note
           (eq (window-buffer (selected-window)) journal)
           "the side window displaced the journal"))
        (yeah-sidebar-toggle "/tmp")
        (check-sb--note
         (null (get-buffer-window "*Yeah Sidebar*"))
         "the toggle did not close the side window"))

      ;; 2. compact on, narrow frame: the list is the page
      (yeah-layout-compact-mode 1)
      (check-sb--reset 56 40)
      (let* ((journal (window-buffer (selected-window)))
             (journal-window (selected-window)))
        (yeah-sidebar-show "/tmp")
        (let ((window (get-buffer-window "*Yeah Sidebar*")))
          (check-sb--note
           (window-live-p window)
           "the sidebar has no window")
          (check-sb--note
           (= (window-total-width window)
              (window-total-width (frame-root-window)))
           "the sidebar is a column on a narrow frame")
          (check-sb--note
           (eq (window-buffer window) (get-buffer "*Yeah Sidebar*"))
           "the sidebar buffer is not shown")
          (check-sb--note
           (window-parameter window 'yeah-sidebar-return)
           "the page forgot the journal it replaced")
          (dolist (w (window-list))
            (check-sb--note
             (= (window-total-width w)
                (window-total-width (frame-root-window)))
             "a column stands on the frame")))
        ;; the close brings the journal back
        (yeah-sidebar-toggle "/tmp")
        (check-sb--note
         (eq (window-buffer journal-window) journal)
         "the close did not bring the journal back")
        (check-sb--note
         (null (get-buffer-window "*Yeah Sidebar*"))
         "the sidebar survived its close"))

      ;; 3. compact on, wide frame: the side window of today
      (check-sb--reset 120 40)
      (let ((journal (window-buffer (selected-window))))
        (yeah-sidebar-show "/tmp")
        (let ((window (get-buffer-window "*Yeah Sidebar*")))
          (check-sb--note
           (and (window-live-p window)
                (eq (window-parameter window 'window-side) 'left))
           "on a wide frame the sidebar is not a side window")
          (check-sb--note
           (eq (window-buffer (selected-window)) journal)
           "the side window displaced the journal"))
        (yeah-sidebar-toggle "/tmp")
        (check-sb--note
         (null (get-buffer-window "*Yeah Sidebar*"))
         "the toggle did not close the side window")))
    (error
     (push (format "the check died: %S" err) check-sb--failures)))
  (yeah-layout-compact-mode -1)
  (dolist (failure (nreverse check-sb--failures))
    (message "sidebar-narrow FAIL: %s" failure))
  (if check-sb--failures
      (kill-emacs 1)
    (message "sidebar-narrow: the page on a narrow frame, the side window on a wide one")
    (kill-emacs 0)))

;;; check-the-sidebar-is-a-page-on-a-narrow-frame.el ends here

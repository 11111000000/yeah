;;; check-the-compact-layout-keeps-one-sheet.el --- the narrow frame -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The verifier of the claim `the-compact-layout-keeps-one-sheet': with
;; `yeah-layout-compact-mode' on, a frame of the phone's order holds a
;; page, the dock of the composer and at most one sheet, and every
;; window is as wide as the frame -- there is no column.  The sheet is
;; one band between the page and the dock while the page keeps its
;; minimum; a page that cannot keep its minimum loses its place and
;; takes it back on the close; the question rides the sheet with the
;; same `yeah-question' parameter; without the mode every road keeps
;; the shape it always had, and the mode off closes a live sheet.
;;
;; Honest limit: a batch frame proves the window algebra, not the
;; finger on glass; the device smoke proves the tap.
;;
;; Exit codes: 0 -- every invariant holds; 1 -- something does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-compose)
(require 'yeah-layout)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--note (ok what)
  "Record WHAT unless OK holds."
  (unless ok
    (push what yeah-check--failures)))

(defun yeah-check--reset-frame (columns lines)
  "Leave one plain window on a frame of COLUMNS by LINES."
  (dolist (window (window-list))
    (when (window-parameter window 'window-side)
      (ignore-errors (delete-window window))))
  (ignore-errors (delete-other-windows))
  (set-frame-size (selected-frame) columns lines t)
  (dolist (window (window-list))
    (set-window-parameter window 'yeah-layout-sheet nil)
    (set-window-parameter window 'yeah-layout-sheet-origin nil)
    (set-window-parameter window 'yeah-question nil)
    (set-window-dedicated-p window nil))
  (set-window-buffer (selected-window)
                     (get-buffer-create "*check-compact page*"))
  (select-window (selected-window)))

(defun yeah-check--width-holds ()
  "Non-nil when every live window is as wide as the frame's root."
  (let ((width (window-total-width (frame-root-window))))
    (cl-every (lambda (window)
                (= (window-total-width window) width))
              (window-list))))

(defun yeah-check--menu ()
  "A fresh menu buffer of six rows."
  (let ((buffer (get-buffer-create "*check-compact menu*")))
    (with-current-buffer buffer
      (erase-buffer)
      (insert (mapconcat #'identity
                         (make-list 6 (make-string 20 ?m))
                         "\n")))
    buffer))

(defun yeah-check--composer ()
  "Open the composer of the check and return its buffer."
  (yeah-compose-open (lambda (&rest _) nil) :ask nil "compact-layout"))

(unwind-protect
    (progn
      ;; 1. the sheet is one band as wide as the frame, above the dock
      (yeah-check--reset-frame 56 40)
      (yeah-layout-compact-mode 1)
      (let* ((composer (yeah-check--composer))
             (composer-window (yeah-layout-composer-window))
             (page (cl-find-if (lambda (window)
                                 (not (window-parameter window
                                                        'window-side)))
                               (window-list)))
             (page-lines (window-total-height page))
             (windows-before (length (window-list)))
             (window (yeah-layout-show-sheet (yeah-check--menu))))
        (yeah-check--note (window-live-p window) "the sheet has no window")
        (yeah-check--note (yeah-layout-sheet-p window)
                          "the sheet window lost its parameter")
        (yeah-check--note (= (length (window-list)) (1+ windows-before))
                          "the sheet added more than one window")
        (yeah-check--note (yeah-check--width-holds)
                          "a column stands on the frame")
        (yeah-check--note (eq (window-buffer composer-window) composer)
                          "the dock lost the composer")
        (yeah-check--note (= (window-total-height composer-window)
                             yeah-layout-composer-height)
                          "the dock lost its lines")
        (yeah-check--note (>= (window-total-height page)
                              yeah-layout-page-min-height)
                          "the page fell under its minimum")
        (yeah-check--note (not (eq (yeah-layout--main-window) window))
                          "the sheet answered as the main window")
        ;; 2. a second visitor retargets the one sheet
        (let* ((windows-with-sheet (length (window-list)))
               (second (yeah-layout-show-sheet
                        (get-buffer-create "*check-compact question*"))))
          (yeah-check--note (eq second window)
                            "the second visitor opened a second sheet")
          (yeah-check--note (= (length (window-list)) windows-with-sheet)
                            "the second visitor added a window")
          (yeah-check--note (yeah-check--width-holds)
                            "the second visitor made a column"))
        ;; 3. the close gives the page its lines back
        (yeah-check--note (yeah-layout-hide-sheet) "the sheet did not close")
        (yeah-check--note (not (yeah-layout-sheet-window))
                          "the sheet survived its close")
        (yeah-check--note (= (window-total-height page) page-lines)
                          "the page did not take its lines back")
        (kill-buffer composer))

      ;; 4. a page that cannot keep its minimum loses its place
      (yeah-check--reset-frame 56 18)
      (let* ((composer (yeah-check--composer))
             (page (cl-find-if
                    (lambda (window)
                      (not (window-parameter window 'window-side)))
                    (window-list)))
             (page-buffer (window-buffer page)))
        (yeah-check--note (yeah-layout-show-sheet (yeah-check--menu))
                          "the sheet did not open on a short frame")
        (yeah-check--note (eq (window-buffer page)
                              (get-buffer "*check-compact menu*"))
                          "the sheet did not take the page's place")
        (yeah-check--note (eq (window-parameter page
                                                  'yeah-layout-sheet-origin)
                              page-buffer)
                          "the sheet did not remember the page")
        (yeah-check--note (yeah-layout-hide-sheet) "the sheet did not close")
        (yeah-check--note (eq (window-buffer page) page-buffer)
                          "the page did not come back")
        (kill-buffer composer))

      ;; 5. the question rides the sheet under the mode
      (yeah-check--reset-frame 56 40)
      (let ((question (get-buffer-create "*check-compact approval*")))
        (yeah-layout-show-question question)
        (let ((window (yeah-layout-question-window)))
          (yeah-check--note (and (window-live-p window)
                                 (yeah-layout-sheet-p window)
                                 (eq (window-buffer window) question))
                            "the question did not ride the sheet")
          (yeah-check--note (eq (window-parameter window 'yeah-question) t)
                            "the question lost its parameter"))
        (yeah-check--note (yeah-layout-hide-question)
                          "the question did not close")
        (yeah-check--note (not (yeah-layout-question-window))
                          "the question window survived")
        (yeah-check--note (not (yeah-layout-sheet-window))
                          "the sheet survived the question's close"))

      ;; 6. without the mode every road keeps the shape it always had
      (yeah-layout-compact-mode -1)
      (yeah-check--reset-frame 80 25)
      (let ((question (get-buffer-create "*check-compact side*")))
        (yeah-check--note (null yeah-layout-compact-mode)
                          "the compact mode started on")
        (yeah-layout-show-question question)
        (let ((window (yeah-layout-question-window)))
          (yeah-check--note (eq (window-parameter window 'window-side)
                                'bottom)
                            "the question left its side window")
          (yeah-check--note (not (yeah-layout-sheet-p window))
                            "the question took a sheet without the mode"))
        (yeah-check--note (yeah-layout-hide-question)
                          "the question did not close"))

      ;; 7. the mode off closes the live sheet it found
      (yeah-check--reset-frame 56 40)
      (yeah-layout-compact-mode 1)
      (yeah-layout-show-sheet (yeah-check--menu))
      (yeah-layout-compact-mode -1)
      (yeah-check--note (not (yeah-layout-sheet-window))
                        "the mode off left a sheet behind"))
  (yeah-layout-compact-mode -1)
  (dolist (failure yeah-check--failures)
    (message "compact-sheet: %s" failure))
  (if yeah-check--failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-compact-layout-keeps-one-sheet.el ends here

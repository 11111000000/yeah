;;; test-yeah-layout.el --- ERT tests for yeah-layout -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Code:

(require 'ert)
(require 'yeah-compose)
(require 'yeah-layout)

(defun yeah-layout-test--reset-frame ()
  "Delete every side window and leave one plain window."
  (dolist (window (window-list))
    (when (window-parameter window 'window-side)
      (ignore-errors (delete-window window))))
  (ignore-errors (delete-other-windows)))

(defmacro yeah-layout-test--with-clean-frame (&rest body)
  "Run BODY with one plain window, and leave the frame that way."
  (declare (indent 1))
  `(unwind-protect
       (progn
         (yeah-layout-test--reset-frame)
         ,@body)
     (yeah-layout-test--reset-frame)))

(ert-deftest yeah-layout-show-swaps-the-main-window-without-adding-one ()
  "A surface shows in the main window; no window opens on top of another."
  (let ((a (generate-new-buffer "*layout test a*"))
        (b (generate-new-buffer "*layout test b*")))
    (yeah-layout-test--with-clean-frame
      (let ((windows-before (length (window-list))))
        (yeah-layout-show a)
        (should (eq (window-buffer (selected-window)) a))
        (yeah-layout-show b)
        (should (eq (window-buffer (selected-window)) b))
        (should (= (length (window-list)) windows-before)))
      (kill-buffer a)
      (kill-buffer b))))

(ert-deftest yeah-layout-show-never-uses-a-side-window ()
  "With a side window selected, the surface still shows in the main one."
  (let ((plain (generate-new-buffer "*layout test plain*")))
    (yeah-layout-test--with-clean-frame
      (let* ((main (selected-window))
             (composer (yeah-compose-open (lambda (&rest _) nil) :ask nil
                                           "layout-side"))
             (composer-window (yeah-layout-composer-window)))
        (should (window-live-p composer-window))
        (should-not (eq composer-window main))
        (select-window composer-window)
        (let ((target (yeah-layout-show plain)))
          (should (eq (window-buffer main) plain))
          (should (eq target plain)))
        (kill-buffer composer))
      (kill-buffer plain))))

(ert-deftest yeah-layout-composer-window-retargets-instead-of-stacking ()
  "One bottom composer window serves the current session's composer."
  (yeah-layout-test--with-clean-frame
    (let* ((a (yeah-compose-open (lambda (&rest _) nil) :ask "draft a"
                                 "layout-retarget-a"))
           (b (yeah-compose-open (lambda (&rest _) nil) :ask "draft b"
                                 "layout-retarget-b"))
           (window (yeah-layout-composer-window)))
      (should (window-live-p window))
      (should (eq (window-parameter window 'window-side) 'bottom))
      (should (eq (window-buffer window) b))
      (let ((windows-after-a (length (window-list))))
        (should (= windows-after-a 2))
        (yeah-layout-show-composer a)
        (should (eq (window-buffer window) a))
        (should (= (length (window-list)) windows-after-a)))
      (kill-buffer a)
      (kill-buffer b))))

(ert-deftest yeah-layout-hide-composer-toggles-the-bottom-window ()
  "Hiding deletes the live composer window once and answers nil after."
  (yeah-layout-test--with-clean-frame
    (let ((composer (yeah-compose-open (lambda (&rest _) nil) :ask nil
                                        "layout-hide")))
      (should (yeah-layout-composer-window))
      (should (yeah-layout-hide-composer))
      (should-not (yeah-layout-composer-window))
      (should-not (yeah-layout-hide-composer))
      (kill-buffer composer))))

(provide 'test-yeah-layout)
;;; test-yeah-layout.el ends here

(ert-deftest yeah-layout-margins-center-a-wide-window ()
  "A wide window gets equal margins that spare the body."
  (should (equal '(50 . 50) (yeah-layout--margins 200 100)))
  (should (equal '(4 . 4) (yeah-layout--margins 108 100))))

(ert-deftest yeah-layout-margins-nil-when-the-window-fills-itself ()
  "A window that cannot spare the body plus a breathing edge fills
itself edge to edge."
  (should-not (yeah-layout--margins 106 100))
  (should-not (yeah-layout--margins 100 100))
  (should-not (yeah-layout--margins 90 100))
  (should-not (yeah-layout--margins 200 0))
  (should-not (yeah-layout--margins nil 100)))

(ert-deftest yeah-layout-center-sets-and-clears-the-margins-of-a-window ()
  "Center sets equal margins on a real window and clears them when the
body cannot fit; the total span the margins are computed from never
changes, so the centering cannot oscillate."
  (yeah-layout-test--with-clean-frame
    (let ((width (frame-width)))
      (unwind-protect
          (progn
            (set-frame-width (selected-frame) 220)
            (should (equal '(60 . 60)
                           (yeah-layout-center (selected-window) 100)))
            (should (= 100 (window-body-width (selected-window))))
            (should (equal '(60 . 60)
                           (yeah-layout-center (selected-window) 100)))
            (should-not (yeah-layout-center (selected-window) 1000))
            (should (= (window-total-width (selected-window))
                       (window-body-width (selected-window)))))
        (set-frame-width (selected-frame) width)))))

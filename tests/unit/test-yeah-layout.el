;;; test-yeah-layout.el --- ERT tests for yeah-layout -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-compose)
(require 'yeah-journal)
(require 'yeah-layout)
(require 'yeah-presentation)
(require 'yeah-ui)

(defun yeah-layout-test--driver ()
  "Return a journal DRIVER answering nothing."
  (list :ask (lambda (&rest _) t)
        :steer (lambda (&rest _) t)
        :cancel (lambda (&rest _) t)
        :capabilities '(:ask :steer :cancel)))

(defun yeah-layout-test--view ()
  "Return a small journal VIEW with one exchange."
  (yeah-ui-view
   (list (list :type "user-message" :id 1 :payload "hi")
         (list :type "assistant-message" :id 2 :payload "done"))))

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


(defmacro yeah-layout-test--on-graphic (&rest body)
  "Run BODY on a graphic display with a live fake frame."
  (declare (indent 0))
  `(let ((yeah-layout-test--params nil)
         (yeah-layout-test--mode-calls nil)
         (window-divider-mode nil))
     (cl-letf (((symbol-function 'display-graphic-p)
                (lambda (&optional _frame) t))
               ((symbol-function 'frame-live-p)
                (lambda (_frame) t))
               ((symbol-function 'frame-parameter)
                (lambda (_frame prop &optional _default)
                  (cdr (assq prop yeah-layout-test--params))))
               ((symbol-function 'set-frame-parameter)
                (lambda (_frame prop value)
                  (setq yeah-layout-test--params
                        (cons (cons prop value)
                              (assq-delete-all prop
                                               yeah-layout-test--params)))))
               ((symbol-function 'window-divider-mode)
                (lambda (&optional arg)
                  (push 'mode-called yeah-layout-test--mode-calls)
                  (setq window-divider-mode (not (eq arg -1))))))
       ,@body)))

(ert-deftest yeah-layout-thin-dividers-set-one-pixel-and-remember ()
  "The switch on draws one-pixel dividers, turns the mode on for the
lines to draw, and remembers what the frame carried before the lines."
  (yeah-layout-test--on-graphic
    (yeah-layout-thin-dividers (selected-frame))
    (should (equal (frame-parameter (selected-frame) 'right-divider-width) 1))
    (should (equal (frame-parameter (selected-frame) 'bottom-divider-width) 1))
    (should window-divider-mode)
    (should (equal (frame-parameter (selected-frame) 'yeah-layout--thin)
                   '(nil nil nil)))))

(ert-deftest yeah-layout-thin-dividers-restore-what-carried ()
  "The switch off puts the dividers of the frame back to what they
carried before the lines, and the mode with them."
  (yeah-layout-test--on-graphic
    (set-frame-parameter (selected-frame) 'right-divider-width 3)
    (set-frame-parameter (selected-frame) 'bottom-divider-width 5)
    (setq window-divider-mode t)
    (yeah-layout-thin-dividers (selected-frame))
    (should (equal (frame-parameter (selected-frame) 'right-divider-width) 1))
    (yeah-layout-thin-dividers-reset (selected-frame))
    (should (equal (frame-parameter (selected-frame) 'right-divider-width) 3))
    (should (equal (frame-parameter (selected-frame) 'bottom-divider-width) 5))
    (should window-divider-mode)
    (should-not (frame-parameter (selected-frame) 'yeah-layout--thin))))

(ert-deftest yeah-layout-journal-with-the-switch-off-types-nothing ()
  "With the switch off the journal asks for the restore, not for the
lines: the frame gets back what it carried, and a frame Yeah never
drew on is left alone."
  (let ((yeah-presentation-dividers nil))
    (yeah-layout-test--on-graphic
      (let ((journal (yeah-journal-open
                      (yeah-layout-test--driver)
                      (yeah-layout-test--view)
                      "*Yeah dividers off*")))
        (unwind-protect
            (with-current-buffer (yeah-journal-buffer journal)
              (yeah-journal-refresh)
              (should-not (frame-parameter (selected-frame)
                                           'yeah-layout--thin))
              (should-not (frame-parameter (selected-frame)
                                           'right-divider-width)))
          (yeah-journal-close journal))))))

(ert-deftest yeah-layout-thin-dividers-skip-a-text-terminal ()
  "A text terminal has no pixels to divide: nothing is set."
  (let ((yeah-presentation-dividers t))
    (cl-letf (((symbol-function 'display-graphic-p)
               (lambda (&optional _frame) nil))
              ((symbol-function 'frame-live-p)
               (lambda (_frame) t)))
      (yeah-layout-thin-dividers (selected-frame))
      ;; the marker of the pass is the signal: the widths of the frame
      ;; belong to the person and are never read as a verdict
      (should-not (frame-parameter (selected-frame) 'yeah-layout--thin)))))

(ert-deftest yeah-layout-journal-applies-dividers-while-the-switch-is-on ()
  "The journal asks the layout for thin dividers on its frame while the
switch is on, and asks for the restore while it is off."
  (let* ((dividers nil)
         (centers nil)
         (journal (yeah-journal-open
                   (yeah-layout-test--driver)
                   (yeah-layout-test--view)
                   "*Yeah dividers*")))
    (unwind-protect
        (with-current-buffer (yeah-journal-buffer journal)
          (cl-letf (((symbol-function 'window-live-p)
                     (lambda (_window) t))
                    ((symbol-function 'yeah-layout-thin-dividers)
                     (lambda (frame) (push frame dividers)))
                    ((symbol-function 'yeah-layout-center)
                     (lambda (_window _body) (push 'center centers)))
                    ((symbol-function 'display-graphic-p)
                     (lambda (&optional _frame) t)))
            ;; a refresh runs the whole chrome of the journal
            (yeah-journal-refresh)
            (should dividers)
            (let ((yeah-presentation-dividers nil))
              (setq dividers nil)
              (yeah-journal-refresh)
              (should-not dividers)
              (setq yeah-presentation-dividers t)
              (yeah-journal-refresh)
              (should dividers))))
      (yeah-journal-close journal))))

(defmacro yeah-layout-test--with-compact-frame (columns lines &rest body)
  "Run BODY on a frame of COLUMNS by LINES with the compact mode on,
and leave the frame and the mode as they were."
  (declare (indent 2))
  (let ((width (make-symbol "width"))
        (height (make-symbol "height")))
    `(let ((,width (frame-width))
           (,height (frame-height)))
       (unwind-protect
           (progn
             (yeah-layout-test--reset-frame)
             (set-frame-size (selected-frame) ,columns ,lines t)
             (yeah-layout-compact-mode 1)
             ,@body)
         (yeah-layout-compact-mode -1)
         (yeah-layout-test--reset-frame)
         (set-frame-size (selected-frame) ,width ,height t)))))

(ert-deftest yeah-layout-sheet-is-a-band-above-the-dock-and-hides-once ()
  "Under the compact mode the sheet is one band as wide as the frame;
the dock keeps the composer, and the close gives the page its lines
back."
  (let ((menu (generate-new-buffer "*layout test sheet*")))
    (with-current-buffer menu
      (insert (mapconcat #'identity (make-list 6 (make-string 20 ?m)) "\n")))
    (yeah-layout-test--with-compact-frame 56 40
      (let* ((composer (yeah-compose-open (lambda (&rest _) nil) :ask nil
                                           "layout-sheet"))
             (composer-window (yeah-layout-composer-window))
             (page (cl-find-if
                    (lambda (window)
                      (not (window-parameter window 'window-side)))
                    (window-list)))
             (page-lines (window-total-height page))
             (windows-before (length (window-list)))
             (window (yeah-layout-show-sheet menu)))
        (should (window-live-p window))
        (should (yeah-layout-sheet-p window))
        (should (eq (window-buffer window) menu))
        (should (= (length (window-list)) (1+ windows-before)))
        ;; no column: every live window is as wide as the frame
        (dolist (w (window-list))
          (should (= (window-total-width w)
                     (window-total-width (frame-root-window)))))
        ;; the dock keeps the composer, and the page keeps its minimum
        (should (eq (window-buffer composer-window) composer))
        (should (= (window-total-height composer-window)
                   yeah-layout-composer-height))
        (should (>= (window-total-height page) yeah-layout-page-min-height))
        ;; the sheet never answers as the main window
        (should-not (eq (yeah-layout--main-window) window))
        ;; the close gives the page its lines back
        (should (yeah-layout-hide-sheet))
        (should-not (yeah-layout-sheet-window))
        (should (= (length (window-list)) windows-before))
        (should (= (window-total-height page) page-lines))
        (kill-buffer composer)))
    (kill-buffer menu)))

(ert-deftest yeah-layout-sheet-retargets-one-slot-for-every-visitor ()
  "A second visitor takes the live sheet's window, never a second band."
  (let ((menu (generate-new-buffer "*layout test sheet menu*"))
        (question (generate-new-buffer "*layout test sheet question*")))
    (with-current-buffer menu
      (insert (mapconcat #'identity (make-list 6 (make-string 20 ?m)) "\n")))
    (yeah-layout-test--with-compact-frame 56 40
      (let ((composer (yeah-compose-open (lambda (&rest _) nil) :ask nil
                                          "layout-sheet-retarget")))
        (let* ((first (yeah-layout-show-sheet menu))
               (windows-with-sheet (length (window-list))))
          (should (eq first (yeah-layout-sheet-window)))
          (let ((second (yeah-layout-show-sheet question)))
            (should (eq second first))
            (should (eq (window-buffer first) question))
            (should (= (length (window-list)) windows-with-sheet)))
          (should (yeah-layout-hide-sheet))
          (should-not (yeah-layout-sheet-window))
          (kill-buffer composer))))
    (kill-buffer menu)
    (kill-buffer question)))

(ert-deftest yeah-layout-sheet-takes-the-page-when-it-cannot-spare-it ()
  "A page that cannot keep its minimum loses its place to the sheet,
and the close brings it back."
  (let ((menu (generate-new-buffer "*layout test sheet page*")))
    (with-current-buffer menu
      (insert (mapconcat #'identity (make-list 8 (make-string 20 ?m)) "\n")))
    (yeah-layout-test--with-compact-frame 56 18
      (let* ((composer (yeah-compose-open (lambda (&rest _) nil) :ask nil
                                           "layout-sheet-page"))
             (page (cl-find-if
                    (lambda (window)
                      (not (window-parameter window 'window-side)))
                    (window-list)))
             (page-buffer (window-buffer page)))
        (should (yeah-layout-show-sheet menu))
        ;; the sheet took the page's own window, and remembers the page
        (should (eq (window-buffer page) menu))
        (should (eq (window-parameter page 'yeah-layout-sheet-origin)
                    page-buffer))
        (should (yeah-layout-hide-sheet))
        (should (eq (window-buffer page) page-buffer))
        (should-not (yeah-layout-sheet-p page))
        (kill-buffer composer)))
    (kill-buffer menu)))

(ert-deftest yeah-layout-question-rides-the-sheet-under-the-compact-mode ()
  "Under the compact mode the question is the sheet, with the same
parameter; the close takes the whole visitor away."
  (let ((question (generate-new-buffer "*layout test question*")))
    (yeah-layout-test--with-compact-frame 56 40
      (yeah-layout-show-question question)
      (let ((window (yeah-layout-question-window)))
        (should (window-live-p window))
        (should (yeah-layout-sheet-p window))
        (should (eq (window-buffer window) question))
        (should (eq (window-parameter window 'yeah-question) t))
        (should (yeah-layout-hide-question))
        (should-not (yeah-layout-question-window))
        (should-not (yeah-layout-sheet-window)))
      (kill-buffer question))))

(ert-deftest yeah-layout-show-dismisses-a-page-taking-sheet ()
  "A page road wins over a sheet that took the page's place: the
visitor goes, and the page's window shows the new surface."
  (let ((menu (generate-new-buffer "*layout test sheet dismiss*"))
        (surface (generate-new-buffer "*layout test surface*")))
    (with-current-buffer menu
      (insert (mapconcat #'identity (make-list 8 (make-string 20 ?m)) "\n")))
    (yeah-layout-test--with-compact-frame 56 18
      (let* ((composer (yeah-compose-open (lambda (&rest _) nil) :ask nil
                                           "layout-sheet-dismiss"))
             (page (cl-find-if
                    (lambda (window)
                      (not (window-parameter window 'window-side)))
                    (window-list))))
        (should (yeah-layout-show-sheet menu))
        (should (eq (window-buffer page) menu))
        (should (yeah-layout-show surface))
        (should-not (yeah-layout-sheet-window))
        (should (eq (window-buffer page) surface))
        (kill-buffer composer)))
    (kill-buffer menu)
    (kill-buffer surface)))

(ert-deftest yeah-layout-question-keeps-its-side-window-without-the-compact-mode ()
  "Without the compact mode the question keeps the road it always had:
a bottom side window of its own, and a plain delete on the close."
  (let ((question (generate-new-buffer "*layout test question side*")))
    (yeah-layout-test--with-clean-frame
      (should-not yeah-layout-compact-mode)
      (yeah-layout-show-question question)
      (let ((window (yeah-layout-question-window)))
        (should (eq (window-parameter window 'window-side) 'bottom))
        (should-not (yeah-layout-sheet-p window))
        (should (yeah-layout-hide-question))
        (should-not (yeah-layout-question-window))))
    (kill-buffer question)))

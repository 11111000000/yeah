;;; test-yeah-type-scale.el --- ERT tests for yeah-type-scale -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-type-scale)

(defmacro yeah-type-scale-test--with-phone-frame (width height &rest body)
  "Run BODY as a phone frame of WIDTH x HEIGHT pixels sees it.
The stubs answer the Android build, a graphic display, a base of
14pt and the character metrics of that base; the frame of the
batch run is only the carrier.  The default face and the frame
parameter return to the state they had before the test."
  (declare (indent 2))
  `(let ((frame (selected-frame))
         (initial (face-attribute 'default :height (selected-frame))))
     (unwind-protect
         (cl-letf (((symbol-function 'yeah-faces--android-build-p)
                    (lambda () t))
                   ((symbol-function 'display-graphic-p) (lambda () t))
                   ((symbol-function 'yeah-type-scale--capture)
                    (lambda (_) (cons 'unspecified 140)))
                   ((symbol-function 'frame-char-height)
                    (lambda (&optional _) 100))
                   ((symbol-function 'frame-char-width)
                    (lambda (&optional _) 45))
                   ((symbol-function 'frame-pixel-height)
                    (lambda (&optional _) ,height))
                   ((symbol-function 'frame-pixel-width)
                    (lambda (&optional _) ,width)))
           (set-frame-parameter frame 'yeah-type-scale-base nil)
           ,@body)
       (set-frame-parameter frame 'yeah-type-scale-base nil)
       (set-face-attribute 'default frame :height initial))))

(ert-deftest yeah-type-scale-height-keeps-the-base-in-a-roomy-grid ()
  "A frame that shows the whole grid keeps the type it had."
  (let ((yeah-type-scale-short-lines 24)
        (yeah-type-scale-narrow-columns 28))
    (should (= 140 (yeah-type-scale--height 140 29 32)))))

(ert-deftest yeah-type-scale-height-steps-down-when-the-frame-is-short ()
  "A frame short on lines steps down by the configured step."
  (let ((yeah-type-scale-short-lines 24)
        (yeah-type-scale-narrow-columns 28)
        (yeah-type-scale-step 0.9))
    (should (= 126 (yeah-type-scale--height 140 23 32)))))

(ert-deftest yeah-type-scale-height-steps-down-when-the-frame-is-narrow ()
  "A frame narrow on columns steps down by the configured step."
  (let ((yeah-type-scale-short-lines 24)
        (yeah-type-scale-narrow-columns 28)
        (yeah-type-scale-step 0.9))
    (should (= 126 (yeah-type-scale--height 140 29 27)))))

(ert-deftest yeah-type-scale-height-takes-the-floor-when-the-frame-is-tiny ()
  "Below half of either bound the type takes the floor, not the step."
  (let ((yeah-type-scale-short-lines 24)
        (yeah-type-scale-narrow-columns 28)
        (yeah-type-scale-step 0.9)
        (yeah-type-scale-floor 0.8))
    (should (= 112 (yeah-type-scale--height 140 11 32)))
    (should (= 112 (yeah-type-scale--height 140 29 13)))))

(ert-deftest yeah-type-scale-height-never-crosses-the-absolute-floor ()
  "The height never falls below the absolute floor, and a base
below the floor is never raised to reach it."
  (let ((yeah-type-scale-short-lines 24)
        (yeah-type-scale-narrow-columns 28)
        (yeah-type-scale-floor 0.8)
        (yeah-type-scale-minimum-height 100))
    (should (= 100 (yeah-type-scale--height 110 11 32)))
    (should (= 95 (yeah-type-scale--height 95 11 32)))))

(ert-deftest yeah-type-scale-grid-reads-the-base-not-the-step ()
  "A stepped-down face does not shrink the grid the answer reads:
the metrics are scaled back to the base on exact integer ratios."
  (cl-letf (((symbol-function 'face-attribute)
             (lambda (_face attr &optional _frame _inherit)
               (when (eq attr :height) 126)))
            ((symbol-function 'frame-char-height)
             (lambda (&optional _) 90))
            ((symbol-function 'frame-char-width)
             (lambda (&optional _) 36))
            ((symbol-function 'frame-pixel-height)
             (lambda (&optional _) 1473))
            ((symbol-function 'frame-pixel-width)
             (lambda (&optional _) 1440)))
    (should (equal '(14 . 36)
                   (yeah-type-scale--grid (selected-frame) 140)))))

(ert-deftest yeah-type-scale-capture-reads-the-font-when-the-face-owns-no-height ()
  "A default face that leaves the size to the frame's font gives
the base as ten points of that font, and the font back as the
value that restores."
  (cl-letf (((symbol-function 'face-attribute)
             (lambda (_face attr &optional _frame _inherit)
               (when (eq attr :height) 'unspecified)))
            ((symbol-function 'frame-parameter)
             (lambda (_frame param)
               (when (eq param 'font) (font-spec :size 14)))))
    (should (equal '(unspecified . 140)
                   (yeah-type-scale--capture (selected-frame))))))

(ert-deftest yeah-type-scale-capture-refuses-a-frame-without-a-base ()
  "The batch frame's tty face names no base; the capture refuses
instead of guessing one."
  (should-not (yeah-type-scale--capture (selected-frame))))

(ert-deftest yeah-type-scale-update-frame-steps-a-small-phone-frame-down ()
  "A phone frame short on lines steps its default type down."
  (yeah-type-scale-test--with-phone-frame 1440 1473
    (let ((frame (selected-frame)))
      (should (eq 126 (yeah-type-scale-update-frame frame)))
      (should (= 126 (face-attribute 'default :height frame))))))

(ert-deftest yeah-type-scale-update-frame-climbs-back-when-the-window-grows ()
  "A frame that grows back to the roomy grid returns to the value
the scale captured, `unspecified' included."
  (yeah-type-scale-test--with-phone-frame 1440 1473
    (let ((frame (selected-frame)))
      (yeah-type-scale-update-frame frame)
      (cl-letf (((symbol-function 'frame-pixel-height)
                 (lambda (&optional _) 2900)))
        (should (eq t (yeah-type-scale-update-frame frame)))
        (should (eq 'unspecified
                    (face-attribute 'default :height frame)))))))

(ert-deftest yeah-type-scale-update-frame-leaves-a-desktop-frame-alone ()
  "A desktop frame is not the phone's: the gate refuses before the
base is even captured, and the face keeps the height it had.  The
capture is stubbed, so a gate that let the desktop through would
have a base to apply and nowhere to hide."
  (let ((frame (selected-frame))
        (initial (face-attribute 'default :height (selected-frame))))
    (unwind-protect
        (cl-letf (((symbol-function 'display-graphic-p) (lambda () t))
                  ((symbol-function 'yeah-type-scale--capture)
                   (lambda (_) (cons 'unspecified 140)))
                  ((symbol-function 'frame-char-height)
                   (lambda (&optional _) 100))
                  ((symbol-function 'frame-char-width)
                   (lambda (&optional _) 45))
                  ((symbol-function 'frame-pixel-height)
                   (lambda (&optional _) 1473))
                  ((symbol-function 'frame-pixel-width)
                   (lambda (&optional _) 1440)))
          (set-frame-parameter frame 'yeah-type-scale-base nil)
          (should-not (yeah-type-scale-update-frame frame))
          (should (equal initial (face-attribute 'default :height frame)))
          (should-not (frame-parameter frame 'yeah-type-scale-base)))
      (set-frame-parameter frame 'yeah-type-scale-base nil)
      (set-face-attribute 'default frame :height initial))))

(ert-deftest yeah-type-scale-update-frame-is-idempotent ()
  "A second application of the same frame neither steps again nor
restores: the grid the answer reads does not move with the font."
  (yeah-type-scale-test--with-phone-frame 1440 1473
    (let ((frame (selected-frame)))
      (yeah-type-scale-update-frame frame)
      (should (= 126 (face-attribute 'default :height frame)))
      (should-not (yeah-type-scale-update-frame frame))
      (should-not (yeah-type-scale--on-size-change frame))
      (should-not (yeah-type-scale--on-new-frame frame))
      (should (= 126 (face-attribute 'default :height frame))))))

(ert-deftest yeah-type-scale-update-frame-restores-when-the-scale-is-off ()
  "`yeah-type-scale' nil climbs every frame back to its base."
  (yeah-type-scale-test--with-phone-frame 1440 1473
    (let ((frame (selected-frame)))
      (yeah-type-scale-update-frame frame)
      (should (= 126 (face-attribute 'default :height frame)))
      (let (yeah-type-scale)
        (should (eq t (yeah-type-scale-update-frame frame)))
        (should (eq 'unspecified
                    (face-attribute 'default :height frame)))))))

(ert-deftest yeah-type-scale-phone-p-requires-the-build-and-the-display ()
  "The phone is the Android build on a graphic display; either
missing keeps the type of the person where it was."
  (cl-letf (((symbol-function 'yeah-faces--android-build-p) (lambda () t))
            ((symbol-function 'display-graphic-p) (lambda () nil)))
    (should-not (yeah-type-scale--phone-p)))
  (cl-letf (((symbol-function 'yeah-faces--android-build-p) (lambda () nil))
            ((symbol-function 'display-graphic-p) (lambda () t)))
    (should-not (yeah-type-scale--phone-p)))
  (cl-letf (((symbol-function 'yeah-faces--android-build-p) (lambda () t))
            ((symbol-function 'display-graphic-p) (lambda () t)))
    (should (yeah-type-scale--phone-p))))

(ert-deftest yeah-type-scale-install-watches-the-phone-and-uninstall-stops ()
  "The watcher is one function on each hook, twice installed is
once installed, and it leaves when it is asked to."
  (unwind-protect
      (progn
        (yeah-type-scale--install)
        (yeah-type-scale--install)
        (should (= 1 (cl-count #'yeah-type-scale--on-size-change
                                window-size-change-functions)))
        (should (= 1 (cl-count #'yeah-type-scale--on-new-frame
                                after-make-frame-functions)))
        (should (= 1 (cl-count #'yeah-type-scale--on-font-change
                                after-setting-font-hook))))
    (yeah-type-scale--uninstall)
    (should-not (memq #'yeah-type-scale--on-size-change
                      window-size-change-functions))
    (should-not (memq #'yeah-type-scale--on-new-frame
                      after-make-frame-functions))
    (should-not (memq #'yeah-type-scale--on-font-change
                      after-setting-font-hook))))

;;; test-yeah-type-scale.el ends here

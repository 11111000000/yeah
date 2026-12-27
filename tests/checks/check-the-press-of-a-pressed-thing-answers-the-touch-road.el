;;; check-the-press-of-a-pressed-thing-answers-the-touch-road.el --- the press feeds the touch road -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The walk of 2026-12-27 (Galaxy S pen, Yeah Mobile v0.64-v0.67): a
;; plain stylus tap arrives through the touch road, and the road reads
;; the press at the touch begin to choose the road of the tap.  With
;; the press unbound the road read every tap as plain text, the slide
;; of a tap reclassified as a scroll, and no click was born at all --
;; the person tapped Send three times, and only the tap that landed
;; still answered.  This check holds the road of the pressed thing:
;; the press is bound to a command the touch road counts (one without
;; the `ignored-mouse-command' property -- exactly the predicate
;; touch-screen.el applies), the press itself runs nothing so a swipe
;; that begins on the button fires no action (the walk of 2026-12-23),
;; the guarded drag still bites -- a slide that stayed runs the
;; button, a swipe that left it runs nothing (the walk of 2026-12-26)
;; -- and the clean clicks and RET keep their road.
;;
;; Exit codes: 0 -- the road holds; 1 -- it broke.

;;; Code:

(require 'cl-lib)
(require 'yeah-faces)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--road-counts (map key)
  "Return non-nil when the touch road counts KEY of MAP bound.
The road applies exactly this predicate at the touch begin: a
binding counts when it is a command that does not carry the
`ignored-mouse-command' property (touch-screen.el)."
  (let ((binding (lookup-key map key)))
    (and binding (not (eq binding 'undefined))
         (commandp binding)
         (not (and (symbolp binding)
                   (get binding 'ignored-mouse-command))))))

(let* ((ran nil)
       (stage (yeah-faces-pressable
               "Проба" (lambda () (interactive) (setq ran t))))
       (map (get-text-property 0 'keymap stage)))
  (condition-case err
      (progn
       ;; 1. the press is bound, and the touch road counts it
       (dolist (key '([down-mouse-1] [down-mouse-3]))
         (unless (yeah-check--road-counts map key)
           (push (format "the touch road does not count the press %S: %S"
                         key (lookup-key map key))
                 yeah-check--failures)))
       ;; 2. the press runs nothing
       (setq ran nil)
       (funcall (lookup-key map [down-mouse-1]))
       (when ran
         (push "the press ran the action" yeah-check--failures))
       ;; 3. the guarded drag still bites: a slide that stayed runs, a
       ;;    swipe that left the stage runs nothing
       (with-temp-buffer
         (insert "ab")
         (let ((stay (point)))
           (insert stage)
           (insert "xy")
           (let* ((left (+ (point) -1))
                  (drag (lookup-key map [drag-mouse-1]))
                  (here (list (selected-window) stay '(1 . 1)
                              nil nil nil nil nil nil nil nil))
                  (there (list (selected-window) left '(1 . 1)
                               nil nil nil nil nil nil nil nil)))
             (unless (and (commandp drag)
                          (eq (get-char-property stay 'keymap) map))
               (push (format "the stage or the drag lost their road: %S"
                             (get-char-property stay 'keymap))
                     yeah-check--failures))
             (setq ran nil)
             (funcall drag (list 'drag-mouse-1 here here))
             (unless ran
               (push "a slide that stayed did not run the button"
                     yeah-check--failures))
             (setq ran nil)
             (funcall drag (list 'drag-mouse-1 here there))
             (when ran
               (push "a swipe that left the stage ran the button"
                     yeah-check--failures)))))
       ;; 4. the clean clicks and RET keep their road
       (dolist (key '([mouse-1] [mouse-3] "\r"))
         (let ((binding (lookup-key map key)))
           (unless (and binding (not (eq binding 'undefined))
                        (commandp binding))
             (push (format "the clean road lost %S: %S" key binding)
                   yeah-check--failures)))))
    (error
     (push (format "the road raised instead of answering: %S" err)
           yeah-check--failures))))

(dolist (failure yeah-check--failures)
  (message "press-road: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0))

;;; check-the-press-of-a-pressed-thing-answers-the-touch-road.el ends here

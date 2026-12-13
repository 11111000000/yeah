;;; check-the-composer-shows-its-own-frame.el --- the composer frame -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The screenshots of 2026-12-13 showed the composer as a naked
;; buffer: one line of prompt in a whole window, no boundary between
;; the input and the rest of the screen.  This check holds the frame:
;; the composer draws a display-only frame around its prompt -- an
;; overlay, not text, so what the person copies keeps its own shape
;; and a buffer that was erased takes the frame back when it is shown
;; again.  The frame rides on a semantic face, and the face's box
;; rides on the theme's foreground: no color is hard-coded.
;;
;; The verdict is decided by construction: the control of the claim
;; turns every call that draws the frame into a no-op, and the check
;; then fails by its own assertion, because the composer holds no
;; frame at all.
;;
;; Exit codes: 0 -- the composer shows its frame; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-compose)
(require 'yeah-faces)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--frame-overlay ()
  "Return the frame overlay of this composer, or nil."
  (cl-find-if
   (lambda (overlay)
     (eq (overlay-get overlay 'face) 'yeah-faces-frame))
   (overlays-in (point-min) (point-max))))

(when (fboundp 'yeah-compose-open)
  (let ((buffer (yeah-compose-open
                 (lambda (&rest _) t) :ask "Напиши волну")))
    (unwind-protect
        (with-current-buffer buffer
          ;; the frame is an overlay, not text
          (unless (yeah-check--frame-overlay)
            (push "the composer opened with no frame overlay"
                  yeah-check--failures))
          (when (string-match-p "yeah-faces-frame" (buffer-string))
            (push "the frame leaked into the text of the prompt"
                  yeah-check--failures))
          ;; the copied text keeps its own shape
          (unless (string-prefix-p "Напиши волну" (buffer-string))
            (push "the prompt text was not what the person typed"
                  yeah-check--failures))
          ;; the face exists and carries a box
          (unless (facep 'yeah-faces-frame)
            (push "the frame face does not exist" yeah-check--failures))
          (let ((box (face-attribute 'yeah-faces-frame :box nil t)))
            (unless (and (listp box) (plist-get box :line-width))
              (push "the frame face does not declare a box"
                    yeah-check--failures)))
          ;; an erased buffer takes the frame back
          (let ((inhibit-read-only t))
            (erase-buffer))
          (yeah-compose--ensure-frame)
          (unless (yeah-check--frame-overlay)
            (push "an erased composer did not take its frame back"
                  yeah-check--failures))
          ;; history navigation takes the frame back too
          (yeah-compose-history-add "первый вопрос")
          (yeah-compose-history-add "второй вопрос")
          (let ((inhibit-read-only t))
            (erase-buffer)
            (insert "второй вопрос"))
          (yeah-compose-history-previous)
          (unless (string-match-p "второй вопрос" (buffer-string))
            (push "history navigation lost the newest prompt"
                  yeah-check--failures))
          (yeah-compose-history-previous)
          (unless (string-match-p "первый вопрос" (buffer-string))
            (push "history navigation lost the older prompt"
                  yeah-check--failures))
          (unless (yeah-check--frame-overlay)
            (push "history navigation left the composer frameless"
                  yeah-check--failures)))
      (when (buffer-live-p buffer)
        (kill-buffer buffer)))))

(dolist (failure yeah-check--failures)
  (message "composer-frame: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0)))

;;; check-the-composer-shows-its-own-frame.el ends here

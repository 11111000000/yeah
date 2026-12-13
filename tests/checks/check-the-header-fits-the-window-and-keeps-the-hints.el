;;; check-the-header-fits-the-window-and-keeps-the-hints.el --- the header fits -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live reading of 2026-12-13 measured the header of a journal at
;; 126 columns on a real session and at 202 columns in the worst
;; case, while the windows people read are 80 to 120 columns wide:
;; the key hints fell off the right edge first, then the state.  This
;; check holds the contract the wave fixes: the header is built for
;; the width it is asked to fit, the identity of the session and the
;; menu hint survive the narrowest usable window, and the metadata
;; the old header printed as columns rides in the tooltip of the
;; title while the pulse rides in the mode line.
;;
;; The verdict is decided by construction: the control of the claim
;; makes the header ignore the width it was given, and the check then
;; fails by its own assertion, because the header no longer fits.
;;
;; Exit codes: 0 -- the header fits and keeps its hints; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-journal)
(require 'yeah-mode-line)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--header-text (header)
  "Return the visible text of HEADER."
  (mapconcat (lambda (part)
               (if (stringp part) (substring-no-properties part) ""))
             header ""))

(defun yeah-check--flat-text (parts)
  "Return the visible text of a mode-line PARTS list."
  (mapconcat (lambda (part)
               (if (stringp part) (substring-no-properties part) ""))
             parts ""))

(let* ((view (list :session
                   (list :title (make-string 300 ?x)
                         :project (make-string 200 ?p)
                         :placement "attached"
                         :profile "build-and-verify"
                         :model "provider/model-with-a-very-long-name")
                   :status (list :state 'running)
                   :usage (list :input 1719980 :output 527244
                                :reported-p t)))
       (header-80 (yeah-journal--header view 80))
       (text-80 (yeah-check--header-text header-80))
       (header-40 (yeah-journal--header view 40))
       (text-40 (yeah-check--header-text header-40))
       (header-120 (yeah-journal--header view 120))
       (text-120 (yeah-check--header-text header-120))
       (title-part (nth 2 header-80))
       (mode-line (yeah-mode-line-journal view)))
  (unless (<= (string-width text-80) 80)
    (push "the header of a worst-case session is wider than 80 columns"
          yeah-check--failures))
  (unless (<= (string-width text-40) 40)
    (push "the header of a worst-case session is wider than 40 columns"
          yeah-check--failures))
  (unless (string-match-p "Yeah" text-80)
    (push "the header lost the brand of the session" yeah-check--failures))
  (unless (string-match-p "chat" text-80)
    (push "the header lost the name of the current view" yeah-check--failures))
  (unless (string-match-p "? menu" text-80)
    (push "the header lost the menu hint at 80 columns" yeah-check--failures))
  (unless (string-match-p "? menu" text-40)
    (push "the header lost the menu hint at 40 columns" yeah-check--failures))
  (unless (string-match-p "a ask" text-120)
    (push "the full key hints do not ride when the window is wide"
          yeah-check--failures))
  (unless (string-match-p "…" text-80)
    (push "a 300-column title was not cut to the window" yeah-check--failures))
  (unless (and (stringp title-part)
               (string-match-p "project:"
                               (or (get-text-property 0 'help-echo title-part)
                                   "")))
    (push "the metadata of the session is not in the tooltip of the title"
          yeah-check--failures))
  (unless (string-match-p "1.7M in / 527K out" (yeah-check--flat-text mode-line))
    (push "the token usage does not read in human units"
          yeah-check--failures)))

(dolist (failure yeah-check--failures)
  (message "header-fits: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0)))

;;; check-the-header-fits-the-window-and-keeps-the-hints.el ends here

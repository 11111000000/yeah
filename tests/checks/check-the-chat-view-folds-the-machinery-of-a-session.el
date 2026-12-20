;;; check-the-chat-view-folds-the-machinery-of-a-session.el --- folded machinery -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it under the terms of
;; the Apache License, Version 2.0.

;;; Commentary:
;;
;; The chat view showed the whole road of a run: the reasoning and the
;; completion nudges printed their full bodies beside the answer, and
;; the person read the machinery as if it were the conversation.  This
;; check holds the fold: in the chat view the reasoning, the nudges
;; and the bookkeeping events of a run render as one `**' line --
;; icon, label, clock and a short preview -- with the body behind the
;; fold, while the words of the person and the words of the model stay
;; open.  TAB still shows a folded body, and the journal view keeps
;; every word visible.
;;
;; The verdict is decided by construction: the control of the claim
;; removes the folded kinds from the fold set, and the check then
;; fails by its own assertion, because the bodies are open again.
;;
;; Exit codes: 0 -- the chat view folds the machinery; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-journal)
(require 'yeah-ui)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--driver ()
  "Return a journal driver that answers nothing."
  (list :submit (lambda (&rest _) nil)
        :steer (lambda (&rest _) nil)
        :cancel (lambda (&rest _) nil)
        :close (lambda (&rest _) nil)))

(defun yeah-check--body-point (text)
  "Return the start of the first match of TEXT in the journal."
  (save-excursion
    (goto-char (point-min))
    (and (search-forward text)
         (match-beginning 0))))

(unwind-protect
    (let* ((reasoning-tail "CHECK-REASONING-TAIL")
           (nudge-tail "CHECK-NUDGE-TAIL")
           (view
            (yeah-ui-view
             (list (list :type "reasoning" :id 1
                         :payload (concat (make-string 80 ?r)
                                          " " reasoning-tail))
                   (list :type "assistant-message" :id 2
                         :payload "Ответ модели.")
                   (list :type "nudge" :id 3
                         :payload (concat (make-string 80 ?n)
                                          " " nudge-tail)))))
           (journal (yeah-journal-open (yeah-check--driver) view
                                       "*Yeah check fold*")))
      (with-current-buffer (yeah-journal-buffer journal)
        (unless (string-match-p "\\*\\* Reasoning" (buffer-string))
          (push "the reasoning did not render as machinery line"
                yeah-check--failures))
        (unless (string-match-p "\\*\\* Completion nudge" (buffer-string))
          (push "the nudge did not render as machinery line"
                yeah-check--failures))
        (let ((body (yeah-check--body-point reasoning-tail)))
          (unless (and body (get-char-property body 'invisible))
            (push "the body of the reasoning was not folded"
                  yeah-check--failures)))
        (let ((body (yeah-check--body-point nudge-tail)))
          (unless (and body (get-char-property body 'invisible))
            (push "the body of the nudge was not folded"
                  yeah-check--failures)))
        (let ((body (yeah-check--body-point "Ответ модели.")))
          (when (and body (get-char-property body 'invisible))
            (push "the words of the model were folded"
                  yeah-check--failures)))
        ;; TAB shows the folded body again
        (goto-char (point-min))
        (search-forward "** Completion nudge")
        (beginning-of-line)
        (yeah-journal-toggle-fold)
        (let ((body (yeah-check--body-point nudge-tail)))
          (when (and body (get-char-property body 'invisible))
            (push "TAB did not show the folded nudge"
                  yeah-check--failures)))
        ;; the journal view keeps every word visible
        (yeah-journal-toggle-view)
        (let ((body (yeah-check--body-point reasoning-tail)))
          (when (and body (get-char-property body 'invisible))
            (push "the journal view folded the reasoning"
                  yeah-check--failures))))
      (yeah-journal-close journal))
  (ignore-errors (kill-buffer "*Yeah check fold*")))

(dolist (failure yeah-check--failures)
  (message "chat-fold: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0))

;;; check-the-chat-view-folds-the-machinery-of-a-session.el ends here

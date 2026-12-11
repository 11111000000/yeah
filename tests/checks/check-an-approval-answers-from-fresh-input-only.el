;;; check-an-approval-answers-from-fresh-input-only.el --- no key of the past answers a question -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The report of 2026-12-11 (Igor Bykov): the machine of an interactive
;; session froze while an approval was pending; the person pressed `s'
;; blind -- the key of a session-wide grant -- and could not tell
;; afterwards whether the press landed.  The approval view opens on
;; whatever input state the machine happens to carry, so a keystroke
;; struck before the question existed, or during a freeze the person
;; could not see through, may answer the question that opens next.
;;
;; Since this wave `yeah-approval-open' discards the input that
;; predates it: `unread-command-events' is cleared and whatever the
;; keyboard already holds is dropped before the view exists.  A
;; question is answered only by a key the person struck after the
;; question was on the screen.
;;
;; Two things are checked here.
;;
;; 1. Events that sit in `unread-command-events' when the approval
;;    opens are gone afterwards, and they answered nothing.
;; 2. The callback of the approval did not fire from them.
;;
;; Exit codes: 0 -- the question waits for fresh input; 1 -- a key of
;; the past reached the answer.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval-ui)

(let ((failures nil)
      (answered nil)
      (fired nil))
  (setq unread-command-events (list ?s))
  (condition-case err
      (yeah-approval-open
       (list :action "bash" :resource "systemctl restart yggdrasil"
             :arguments '(:command "systemctl restart yggdrasil"))
       (lambda (decision)
         (setq fired t
               answered decision)))
    (error
     (push (format "the approval open crashed: %S" (cdr err))
           failures)))
  ;; The keys of the past are gone.
  (when unread-command-events
    (push "the input that predates the question survived the open"
          failures))
  ;; They answered nothing: the question is still open.
  (when fired
    (push "the approval answered itself from the input of the past"
          failures))
  (when answered
    (push "a decision reached the callback without fresh input"
          failures))
  (setq unread-command-events nil)
  (dolist (failure failures)
    (message "approval-fresh-input: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-an-approval-answers-from-fresh-input-only.el ends here

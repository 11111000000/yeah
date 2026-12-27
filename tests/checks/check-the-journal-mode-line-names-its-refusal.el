;;; check-the-journal-mode-line-names-its-refusal.el --- the pulse cannot stand silent -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The report of 2026-12-27: the mode line of the journal on the phone
;; stood empty -- an error inside the pulse silenced the whole line,
;; and a person read the silence as a broken app.  This check drives
;; the journal wrapper with a pulse that refuses (the compose is
;; stubbed to signal) and proves the refusal is NAMED: the wrapper
;; returns a format that carries the reason, and the error rides to
;; *Messages*.  A wrapper that propagates or stands empty fails here.
;;
;; Exit codes: 0 -- the refusal is named; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-journal)

(defvar yeah-check--failures nil
  "The failures this check found.")

(let* ((log nil)
       (lines 0))
  (cl-letf (((symbol-function 'yeah-journal-view)
             (lambda (journal) journal))
            ((symbol-function 'yeah-perm-grants-count) (lambda () 0))
            ((symbol-function 'yeah-mode-line-journal)
             (lambda (&rest _) (error "the pulse exploded on purpose")))
            (yeah-journal--spinner-timer nil)
            (yeah-journal--spinner-start nil)
            (yeah-approval-ui--blink nil)
            (yeah-presentation-mode-line nil)
            (yeah-presentation-below nil)
            (yeah-journal--current (yeah-journal--make))
            ((symbol-function 'message)
             (lambda (format-string &rest args)
               (setq log (apply #'format format-string args))
               lines)))
    ;; 1. the wrapper names the refusal instead of propagating
    (let ((result (condition-case err
                      (yeah-journal--mode-line)
                    (error (push (format "the wrapper raised instead of naming: %S"
                                         err)
                                 yeah-check--failures)
                           nil))))
      (when (stringp result)
        (unless (string-match-p "the pulse exploded on purpose" result)
          (push (format "the refusal does not name the reason: %S" result)
                yeah-check--failures))
        (unless (string-match-p "journal" result)
          (push (format "the refusal forgets the buffer it serves: %S" result)
                yeah-check--failures))))
    ;; 2. the refusal rides to the messages
    (unless (and (stringp log)
                 (string-match-p "mode line refused" log)
                 (string-match-p "the pulse exploded on purpose" log))
      (push (format "the refusal does not reach the messages: %S" log)
            yeah-check--failures))
    ;; 3. a healthy journal still answers the plain pulse
    (cl-letf (((symbol-function 'yeah-mode-line-journal)
               (lambda (&rest _) (list "" "pulse")))
              (yeah-journal--current nil))
      (let ((result (yeah-journal--mode-line)))
        (unless (and (listp result) (member "journal" (mapcar
                                                       (lambda (p)
                                                         (if (stringp p)
                                                             (substring-no-properties p)
                                                           p))
                                                       result)))
          (push (format "the plain branch lost the journal word: %S" result)
                yeah-check--failures)))))
  (dolist (failure yeah-check--failures)
    (message "mode-line-refusal: %s" failure))
  (if yeah-check--failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-journal-mode-line-names-its-refusal.el ends here

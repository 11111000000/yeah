;;; check-the-handoff-carries-no-paths-to-nothing.el --- the paths are real -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free for use under the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live run of 2026-12-18 (session-6-b1f9fa) planned a plan file,
;; ended before writing it, and the handoff would have carried the path
;; to nothing -- the next micro-run would have read a lie.  This check
;; holds the validation: a handoff whose next step or state names a
;; scratch file that does not exist is refused with the path named; a
;; handoff whose file exists settles.
;;
;; Exit codes: 0 -- the validation holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-builtins)

(condition-case nil
    (let* ((missing (make-temp-name "/tmp/yeah-handoff-check-"))
           (written (make-temp-file "yeah-handoff-check-"))
           (failures nil))
      ;; The missing path is refused with the path named.
      (condition-case err
          (yeah-handoff-tool "did things"
                             (format "continue at %s" missing)
                             "state without paths"
                             "risk")
        (user-error
         (let ((text (format "%s" (cdr err))))
           (unless (and (string-match-p "does not exist" text)
                        (string-match-p (regexp-quote missing) text))
             (push "the refusal does not name the missing path" failures)))))
      ;; A refusal that never came is the lie the finding described.
      (condition-case nil
          (progn
            (yeah-handoff-tool "did things"
                               (format "continue at %s" missing)
                               "state"
                               "risk")
            (push "the handoff settled with a path to nothing" failures))
        (user-error nil))
      ;; The written path settles.
      (condition-case err
          (yeah-handoff-tool "did things"
                             (format "continue at %s" written)
                             "state"
                             "risk")
        (user-error
         (push (format "the handoff refused a written path: %s"
                       (cdr err))
               failures)))
      (ignore-errors (delete-file missing))
      (ignore-errors (delete-file written))
      (if failures
          (progn
            (dolist (failure failures)
              (message "handoff-paths: %s" failure))
            (kill-emacs 1))
        (message "handoff-paths: the handoff carries no paths to nothing")
        (kill-emacs 0)))
  (error
   (message "handoff-paths: the scenario itself failed")
   (kill-emacs 1)))

;;; check-the-handoff-carries-no-paths-to-nothing.el ends here

;;; check-the-dispatch-uses-coerced-args.el --- dispatch converts -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-10 lost 60 of 80 tool calls to
;; journal-query because yeah-tools-dispatch called check-args but
;; passed the ORIGINAL string arguments to the handler: the model
;; sent skip as "72" and the handler received the string.  The
;; dispatch now uses the coerced arguments.

;;; Code:

(require 'yeah-tools)
(require 'yeah-journal-query)

(let ((failures nil))
  (condition-case err
      (progn
        (yeah-tools-dispatch "journal-query" (list "" "" "count" "5" nil nil))
        (push "the dispatch did not signal the expected no-path error" failures))
    (user-error
     (unless (string-match-p "no path" (format "%S" (cdr err)))
       (push (format "the dispatch signalled an unexpected error: %S" (cdr err))
             failures)))
    (error
     (push (format "the dispatch crashed: %S" (cdr err)) failures)))
  (dolist (failure failures)
    (message "dispatch-coerce: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-dispatch-uses-coerced-args.el ends here

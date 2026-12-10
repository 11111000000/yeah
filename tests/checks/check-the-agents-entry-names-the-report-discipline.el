;;; check-the-agents-entry-names-the-report-discipline.el --- the rule is on the record -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The self-report of the live session of 2026-12-09 drifted: the
;; reasoning count was 13,123 where the journal held 15,512, and the
;; pair "9,605 of 9,396" was nonsense.  The entry point of the
;; repository now names the discipline: the numbers of a report come
;; from the fields of journal-query, each with the command and the
;; date.  This check pins the rule to the record.
;;
;; Exit codes: 0 -- the rule is on the record; 1 -- it is not.

;;; Code:

(require 'yeah-session)

(let ((text (with-temp-buffer
              (insert-file-contents "AGENTS.md")
              (buffer-string)))
      (failures nil))
  (unless (string-match-p "Numbers in a report of a run come from the fields of `journal-query`"
                          text)
    (push "the entry point does not name the discipline of the report numbers"
          failures))
  (dolist (failure failures)
    (message "report-discipline: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-agents-entry-names-the-report-discipline.el ends here

;;; check-the-readings-of-the-past-are-marked-as-past.el --- historical readings say they are historical -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; A session review, an incident report, a gap analysis and a quality
;; plan are readings of the tree of their date.  The live session of
;; 2026-12-10 (session-2-4ac805) found four defects; the waves i65-i68
;; of the same evening repaired all four, and a new agent that reads
;; the review without its date could plan work that no longer exists --
;; or trust a number the current tree no longer reproduces.
;;
;; Since wave i71 every document of this family carries the banner of
;; the past tree: «Чтение прошлого дерева» (or «A reading of a past
;; tree»), naming `docs/PLAN.md` §17.1 and the map of the current tree
;; as the place where openness is decided.
;;
;; Exit codes: 0 -- every reading is marked; 1 -- one of them is not.

;;; Code:

(require 'cl-lib)

(defvar yeah-check--russian-readings
  '("docs/REVIEW-2026-11-15.md"
    "docs/SESSION-REVIEW-2026-12-03.md"
    "docs/SESSION-REVIEW-2026-12-07.md"
    "docs/SESSION-REVIEW-2026-12-08.md"
    "docs/SESSION-REVIEW-2026-12-10.md"
    "docs/SESSION-REVIEW-2026-12-11.md"
    "docs/GAPS-2026-11.md"
    "docs/IMPROVEMENTS-2026-12-03.md"
    "docs/AGENT-QUALITY-PLAN.md"
    "docs/TRENDS-2026-11.md"
    "docs/CONTEXT-WINDOW-REPORT.ru.md")
  "The Russian documents that read a past tree.")

(defvar yeah-check--english-readings
  '("docs/HARNESS-QUALITY-PLAN-2026-12-08.md"
    "docs/TRANSPORT-INCIDENT-2026-12-08.md")
  "The English documents that read a past tree.")

(defun yeah-check--text (path)
  "Return the text of PATH, or nil when it cannot be read."
  (when (file-readable-p path)
    (with-temp-buffer
      (insert-file-contents path)
      (buffer-string))))

(let ((failures nil))
  (dolist (pair `((,yeah-check--russian-readings . "Чтение прошлого дерева")
                  (,yeah-check--english-readings . "A reading of a past tree")))
    (dolist (path (car pair))
      (let ((marker (cdr pair))
            (text (yeah-check--text path)))
        (cond
         ((null text)
          (push (format "the reading cannot be read: %s" path) failures))
         ((not (string-match-p marker text))
          (push (format "the reading is not marked as a reading of a past tree: %s"
                        path)
                failures))
         ((not (and (string-match-p "PLAN.md" text)
                    (string-match-p "17\\.1" text)
                    (string-match-p "map" text)))
          (push (format "the mark of the past tree names no plan of open work and no map: %s"
                        path)
                failures))))))
  (dolist (failure failures)
    (message "past-readings: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-readings-of-the-past-are-marked-as-past.el ends here.

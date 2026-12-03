;;; check-the-live-plan-is-readable-in-one-read.el --- the plan fits one read -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The live plan is the file an agent reads whole.  The defect this
;; check hunts: docs/PLAN.md grew to 1,071,782 bytes, and a read of it
;; came back truncated -- the session review counted 31 truncation
;; markers in one session, and the analysis task of 2026-11-30 died of
;; the context it cost.
;;
;; The wave of 2026-12-03 splits the file: docs/PLAN.md keeps only what
;; is live -- the baseline, the stage map, the release gates, the owner
;; decisions, the open work and the plan of the open waves -- and the
;; closed text moves to docs/archive/plan-history.md, cut and not
;; rewritten.
;;
;; The check proves four things: the live plan fits under 50,000 bytes;
;; it carries the live sections; it names where the closed text went;
;; and the archive exists and holds the closed sections.  A plan that
;; loses its open work is not smaller, it is broken, so the presence of
;; the live sections is part of the claim.
;;
;; Exit codes: 0 -- the live plan fits one read; 1 -- it does not.

;;; Code:

(require 'cl-lib)

(defconst yeah-check--plan-max-bytes 50000
  "The bound of the live plan: one read without truncation.")

(defconst yeah-check--plan-live-sections
  '("## 1. Current baseline"
    "## 11. Continuous quality and 1.0 release gates"
    "## 13. Decisions still requiring product ownership"
    "## 17. What is left, and who decides it"
    "## 18. The plan of the open waves")
  "The headings the live plan must carry.
A plan that lost its open work is not smaller, it is broken.")

(defconst yeah-check--archive-sections
  '("## 3. Stage 0"
    "## 16. The work after v0.3.0"
    "## 19.")
  "The headings the archive must carry.")

(defun yeah-check--file-bytes (path)
  "Return the size of PATH in bytes, or nil when it is missing."
  (let ((attrs (file-attributes path)))
    (when attrs
      (file-attribute-size attrs))))

(defun yeah-check--file-contains (path needle)
  "Return non-nil when the text of PATH contains NEEDLE."
  (with-temp-buffer
    (insert-file-contents path)
    (goto-char (point-min))
    (search-forward needle nil t)))

(let* ((plan (expand-file-name "docs/PLAN.md" default-directory))
       (archive (expand-file-name "docs/archive/plan-history.md"
                                  default-directory))
       (failures nil))
  (let ((size (yeah-check--file-bytes plan)))
    (unless size
      (push (format "the live plan is missing: %s" plan) failures))
    (when (and size (> size yeah-check--plan-max-bytes))
      (push (format "the live plan holds %s bytes, the bound is %d"
                    size yeah-check--plan-max-bytes)
            failures)))
  (unless (yeah-check--file-contains plan "docs/archive/plan-history.md")
    (push "the live plan does not name the archive" failures))
  (dolist (heading yeah-check--plan-live-sections)
    (unless (and (file-exists-p plan)
                 (yeah-check--file-contains plan heading))
      (push (format "the live plan lost the section %S" heading)
            failures)))
  (let ((size (yeah-check--file-bytes archive)))
    (unless size
      (push (format "the archive is missing: %s" archive) failures))
    (when (and size (< size 1000))
      (push (format "the archive holds %s bytes, the closed text is gone" size)
            failures)))
  (dolist (heading yeah-check--archive-sections)
    (unless (and (file-exists-p archive)
                 (yeah-check--file-contains archive heading))
      (push (format "the archive lost the section %S" heading)
            failures)))
  (if failures
      (progn
        (dolist (f failures)
          (princ (format "the live plan does not fit one read: %s\n" f)))
        (kill-emacs 1))
    (princ "the live plan fits one read\n")
    (kill-emacs 0)))

;;; check-the-live-plan-is-readable-in-one-read.el ends here

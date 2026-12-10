;;; check-the-digest-names-resolvable-paths.el --- every named path exists -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The digest of the live session of 2026-12-09 named
;; AGENT-QUALITY-PLAN.md, and the model read
;; PROJECT/AGENT-QUALITY-PLAN.md -- the file lives in docs/, and the
;; read was refused.  The tool's own description promises the reads
;; that follow are reads of the files the digest names; that promise
;; holds only if every name is a path from the project root.
;;
;; Checked here, on a project with a root document and a docs
;; document: every label the digest renders resolves to a file below
;; the project root.
;;
;; Exit codes: 0 -- every named path resolves; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-digest)

(let* ((root (make-temp-file "yeah-digest-paths-" t))
       (digest (progn
                 (with-temp-file (expand-file-name "README.md" root)
                   (insert "The project is Yeah."))
                 (make-directory (expand-file-name "docs" root) t)
                 (with-temp-file (expand-file-name "docs/PLAN.md" root)
                   (insert "The plan of the project."))
                 (yeah-digest--documents root)))
       (labels nil)
       (failures nil))
  ;; Collect the labels of the document heads.
  (dolist (line (split-string digest "\n" t))
    (when (string-match "^  \\([^:\n]+\\):$" line)
      (push (match-string 1 line) labels)))
  (unless (member "README.md" labels)
    (push "the digest does not name the root document" failures))
  (unless (member "docs/PLAN.md" labels)
    (push "the digest names the docs document without its docs/ prefix"
          failures))
  ;; Every label resolves to a file below the project root.
  (dolist (label labels)
    (unless (file-exists-p (expand-file-name label root))
      (push (format "the digest names %s, and no such file exists below the root"
                    label)
            failures)))
  (delete-directory root t)
  (dolist (failure failures)
    (message "digest-paths: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-digest-names-resolvable-paths.el ends here

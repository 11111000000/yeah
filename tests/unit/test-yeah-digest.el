;;; test-yeah-digest.el --- the digest names paths that resolve -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The digest of the live session of 2026-12-09 named
;; AGENT-QUALITY-PLAN.md, and the model read
;; PROJECT/AGENT-QUALITY-PLAN.md -- the file lives in docs/.  The
;; digest names paths relative to the project root, and every path it
;; names resolves to a file that exists.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-digest)

(ert-deftest yeah-digest-names-paths-that-resolve ()
  "Every document label the digest renders is a path from the root."
  (let* ((root (make-temp-file "yeah-digest-" t))
         (readme (expand-file-name "README.md" root))
         (plan (expand-file-name "docs/PLAN.md" root)))
    (unwind-protect
        (progn
          (make-directory (file-name-directory plan) t)
          (with-temp-file readme (insert "The project."))
          (with-temp-file plan (insert "The plan."))
          (let ((digest (yeah-digest--documents root))
                (labels nil))
            (dolist (line (split-string digest "\n" t))
              (when (string-match "^  \\([^:\n]+\\):$" line)
                (push (match-string 1 line) labels)))
            (should (member "README.md" labels))
            (should (member "docs/PLAN.md" labels))
            (dolist (label labels)
              (should (file-exists-p (expand-file-name label root))))))
      (delete-directory root t))))

(provide 'test-yeah-digest)
;;; test-yeah-digest.el ends here

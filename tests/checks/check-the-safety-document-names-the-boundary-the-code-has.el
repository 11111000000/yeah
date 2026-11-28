;;; check-the-safety-document-names-the-boundary-the-code-has.el --- the safety document agrees with the code -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The safety document of the project was written on 2026-11-19 and said that
;; no file of lib/ holds `file-in-directory-p', so that the boundary of the
;; working directory does not exist.  Since the 26th of November the boundary
;; exists: lib/yeah-acp.el holds the check that tells whether a path is below
;; the root of the session, and the check of the workspace asks the person
;; about the work outside.
;;
;; A document that is wrong in the direction of the absence sends the next
;; reader to build what is already built -- and it hides the part that is
;; really missing: the boundary is in the layer of the protocol and not in
;; the kernel of the tools, so three of the four ways into the agent go
;; around it.
;;
;; Three things are checked here.
;;
;; 1. The document does not claim that the boundary of the working directory
;;    does not exist.
;; 2. The document names the boundary that the code has.
;; 3. The document names the truth that is left: the boundary is not in the
;;    kernel of the tools.
;;
;; The claim is about the agreement between a document and the code, and it
;; is falsifiable in the way that matters: a reader who trusts the document
;; must not be sent to build what exists.  The check does not judge the truth
;; of the document about the future; it judges that the document does not
;; claim an absence that the code does not have.  It also reads the code: if
;; the boundary were not there, the document would be right and the check
;; would be wrong.
;;
;; The control of the claim is the old sentence: when it is put back, the
;; check must fail.
;;
;; No network is touched.
;;
;; Exit codes: 0 -- the document names the boundary the code has; 1 -- it does not.

;;; Code:

(require 'cl-lib)

(defun yeah-check--root ()
  "Return the root of the project."
  (expand-file-name default-directory))

(defun yeah-check--safety-text ()
  "Return the text of the safety document of the project."
  (with-temp-buffer
    (insert-file-contents (expand-file-name "docs/AGENT-SAFETY.md"
                                            (yeah-check--root)))
    (buffer-string)))

(defun yeah-check--file-holds (file needle)
  "Return non-nil when FILE holds NEEDLE."
  (with-temp-buffer
    (insert-file-contents file)
    (goto-char (point-min))
    (and (re-search-forward (regexp-quote needle) nil t) t)))

(let ((failures nil)
      (text (yeah-check--safety-text))
      (acp (expand-file-name "lib/yeah-acp.el" (yeah-check--root))))

  ;; 1. the document must not claim an absence the code does not have.
  (when (string-match-p "нет[^\n]*file-in-directory-p" text)
    (push "the document says that no file of lib/ holds file-in-directory-p"
          failures))

  ;; the code must really hold it, else the document is right and the check
  ;; is wrong.
  (when (file-readable-p acp)
    (unless (yeah-check--file-holds acp "file-in-directory-p")
      (push "lib/yeah-acp.el does not hold file-in-directory-p, and the document was right to say so"
            failures)))

  ;; 2. the document must name the boundary that the code has.
  (unless (string-match-p "yeah-acp--workspace-inside-p" text)
    (push "the document does not name the boundary of the workspace that the code has"
          failures))

  ;; 3. the document must name the truth that is left.
  (unless (string-match-p "в ядре[^\n]*инструмент" text)
    (push "the document does not say that the boundary is not in the kernel of the tools"
          failures))

  (dolist (failure failures)
    (message "safety: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-safety-document-names-the-boundary-the-code-has.el ends here

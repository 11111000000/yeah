;;; check-the-digest-never-reads-a-file-whole.el --- the digest reads heads, not files -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The digest of a project ran on every session open, and it read the
;; files it named: the size of every root file came from inserting the
;; file into a buffer, and the head of a document came from inserting
;; the whole file to count its lines.  A project with a big root file
;; froze the interface at the moment it opened.
;;
;; Since wave i63 the size of a root file comes from its attributes
;; and the head of a document is a window of its first bytes that says
;; at least how many lines the file holds.
;;
;; Three things are checked here.
;;
;; 1. The size of a root file in the tree is the real size of the file.
;; 2. The head of a document past the window says "at least" about the
;;    lines it did not count.
;; 3. The head of a small document says exactly, as it always did.
;;
;; Exit codes: 0 -- the digest reads no file whole; 1 -- it does.

;;; Code:

(require 'cl-lib)
(require 'yeah-digest)

(defun yeah-check--write-file (path text)
  "Write TEXT to PATH."
  (with-temp-buffer
    (insert text)
    (write-region (point-min) (point-max) path nil 'silent))
  path)

(let ((failures nil))
  ;; The size in the tree is the real size.
  (let* ((root (make-temp-file "yeah-digest-tree" t))
         (text (concat (make-string 2000 ?a) "\n"))
         (tree nil))
    (yeah-check--write-file (expand-file-name "root.log" root) text)
    (setq tree (yeah-digest-tree-text root))
    (unless (and (stringp tree)
                 (string-match-p "root.log" tree)
                 (string-match-p "2001 bytes" tree))
      (push "the tree does not name the root file with its real size" failures))
    (ignore-errors (delete-directory root t)))
  ;; The head of a document past the window says "at least".
  (let* ((root (make-temp-file "yeah-digest-head" t))
         (lines (cl-loop for i from 1 to 400 collect
                         (format "the line %04d of the document\n" i)))
         (doc (yeah-check--write-file
               (expand-file-name "doc.md" root)
               (apply #'concat lines)))
         (head (let ((yeah-digest--head-max-bytes 4096))
                 (yeah-digest--head doc 10))))
    (unless (and (stringp head)
                 (string-match-p "the line 0001" head))
      (push "the head of a big document lost its first lines" failures))
    (unless (and (stringp head)
                 (string-match-p "at least" head))
      (push "the head of a big document does not say at least how many lines it holds" failures))
    (ignore-errors (delete-directory root t)))
  ;; The head of a small document says exactly.
  (let* ((root (make-temp-file "yeah-digest-small" t))
         (doc (yeah-check--write-file
               (expand-file-name "doc.md" root)
               (mapconcat #'identity
                          (cl-loop for i from 1 to 40 collect
                                   (format "the line %04d\n" i))
                          "")))
         (head (let ((yeah-digest--head-max-bytes 1048576))
                 (yeah-digest--head doc 10))))
    (unless (and (stringp head)
                 (string-match-p "the line 0001" head))
      (push "the head of a small document lost its first lines" failures))
    (unless (and (stringp head)
                 (string-match-p "\\[30 more lines\\]" head))
      (push "the head of a small document does not say exactly how many lines it holds" failures))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "digest-window: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-digest-never-reads-a-file-whole.el ends here

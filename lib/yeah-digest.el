;;; yeah-digest.el --- a digest of the project for the model -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A digest of the project: what the project is made of, what its documents
;; say at their beginning, and what specification it holds.
;;
;; The tool answers the question what this project is in one call.  The model
;; that has no such call answers it with dozens: it reads the tree, then the
;; documents one by one, then the specification, and every one of those
;; reads costs a call and a fold.  The live run of 2026-11-30 read one file
;; eight times and called three hundred and twenty-eight tools to answer a
;; question that the digest answers in one.
;;
;; The handler is a synchronous Elisp operation: it reads the files of the
;; project and starts no subprocess.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-files)
(require 'yeah-result)

(defconst yeah-digest--depth 2
  "How deep the digest walks the tree of the project.")

(defconst yeah-digest--file-limit 5000
  "How many files the digest counts below one directory of the project.")

(defconst yeah-digest--document-limit 6
  "How many documents the digest carries the head of.")

(defconst yeah-digest--head-limit 12
  "How many lines of a document the digest carries.")

(defconst yeah-digest--ignored-directories
  yeah-files--ignored-directories
  "The directories the digest does not walk into.")

(defun yeah-digest--canonical-root (directory)
  "Return the canonical name of the project directory DIRECTORY.
The root of the project is the directory of the run, and a directory that
is not there is an error the model is told about."
  (let ((canonical (file-truename (or directory default-directory))))
    (unless (file-directory-p canonical)
      (user-error "Directory is not a directory: %s" canonical))
    canonical))

(defun yeah-digest--files-below (directory depth)
  "Return the files below DIRECTORY, at most DEPTH levels deep.
The directories of the build and of the version control are not walked
into, and the walk stops at DEPTH levels, so that the digest of a project
is bounded by the size of the project and not by the size of its history."
  (let ((files nil)
        (count 0))
    (when (> depth 0)
      (dolist (entry (directory-files directory t
                                     directory-files-no-dot-files-regexp t))
        (when (file-directory-p entry)
          (unless (member (file-name-nondirectory entry)
                           yeah-digest--ignored-directories)
            (setq files (append files
                                (yeah-digest--files-below entry (1- depth))))))
        (when (file-regular-p entry)
          (push entry files)
          (setq count (1+ count))
          (when (> count yeah-digest--file-limit)
            (setq depth 0)))))
    files))

(defun yeah-digest--tree (root)
  "Return the tree of the project at ROOT as text.
Every entry of the root is named, and a directory is named with the number
of the files below it.  The directories of the build and of the version
control are named and not walked into."
  (let ((lines nil))
    (dolist (entry (directory-files root t directory-files-no-dot-files-regexp t))
      (let ((name (file-name-nondirectory entry)))
        (if (file-directory-p entry)
            (if (member name yeah-digest--ignored-directories)
                (push (format "  %s/ (skipped)" name) lines)
              (push (format "  %s/  %d files"
                            name (length (yeah-digest--files-below entry
                                                          yeah-digest--depth)))
                    lines))
          (push (format "  %s  %d bytes"
                        name (or (file-attribute-size
                                   (file-attributes entry))
                                  0))
                lines))))
    (concat "the tree of the project:\n"
            (mapconcat #'identity (nreverse lines) "\n"))))

(defconst yeah-digest--head-max-bytes (* 256 1024)
  "Maximum bytes the head of a document inserts into memory.
The head of a document answers with its first lines, and a document
can be a log of hundreds of megabytes -- the insert of the whole file
to count its lines is the freeze the read window of wave i55 already
refused.  The head reads at most this many bytes and says at least how
many lines the file holds.")

(defconst yeah-digest--spec-max-bytes 1048576
  "Maximum bytes of the specification the digest reads whole.
A JSON text is parsed, and a window of a JSON text is a broken text: the
guard of the reader of the specification is a refusal, not a window.
The standing specification of this project is half a megabyte; a
megabyte is the ceiling the digest accepts before it names the file too
large to read.")

(defun yeah-digest--head (file lines)
  "Return the first LINES lines of FILE, or nil when it cannot be read.
A file past `yeah-digest--head-max-bytes' is read as a window of its
first bytes, and the note says at least how many lines the file holds."
  (let ((windowed nil))
    (condition-case nil
        (with-temp-buffer
          (let* ((coding-system-for-read 'utf-8-unix)
                 (size (or (file-attribute-size
                            (file-attributes file))
                           0)))
            (setq windowed (and size (> size yeah-digest--head-max-bytes)))
            (if windowed
                (insert-file-contents file nil 0
                                      yeah-digest--head-max-bytes)
              (insert-file-contents file))
            (when (and windowed (> (buffer-size) 0))
              (goto-char (point-max))
              (unless (eq (char-before) ?\n)
                (delete-region (line-beginning-position) (point-max)))))
          (let ((total (count-lines (point-min) (point-max))))
            (goto-char (point-min))
            (forward-line (1- (min lines total)))
            (let ((text (buffer-substring-no-properties (point-min) (point))))
              (concat text
                      (if (> total lines)
                          (format "\n  [%s%d more lines]"
                                  (if windowed "at least " "")
                                  (- total lines))
                        "")))))
      (error nil))))

(defun yeah-digest--document-order (a b)
  "Return non-nil when the document A comes before the document B.
The file that names the project comes first, and the rest follow the order
of their names, so that the digest of a project reads in the order a reader
of the project reads."
  (let ((ra (file-name-nondirectory a))
        (rb (file-name-nondirectory b)))
    (cond ((and (equal ra "README.md") (not (equal rb "README.md"))) t)
          ((and (equal rb "README.md") (not (equal ra "README.md"))) nil)
          ((string< ra rb) t)
          (t nil))))

(defun yeah-digest--documents (root)
  "Return the head of the documents of the project at ROOT as text.
The documents of the root come first, and the documents of the directory
`docs' after them."
  (let* ((docs (expand-file-name "docs" root))
         (candidates (append (directory-files root t "\\.md\\'")
                              (when (file-directory-p docs)
                                (directory-files docs t "\\.md\\'"))))
         (ordered (sort candidates #'yeah-digest--document-order))
         (lines nil))
    (dolist (file (cl-subseq ordered 0 (min yeah-digest--document-limit
                                                (length ordered))))
      (let ((head (yeah-digest--head file yeah-digest--head-limit)))
        (when head
          (push (format "  %s:\n%s" (file-relative-name file root)
                        (mapconcat (lambda (line) (concat "    " line))
                                   (split-string head "\n") "\n"))
                lines))))
    (when lines
      (concat "the documents of the project (the head of each):\n"
              (mapconcat #'identity (nreverse lines) "\n")))))

(defun yeah-digest--read-json (file)
  "Return the parsed FILE as a plist, or nil when it cannot be read.
The specification of a project is JSON, and the way of the kernel of
reading it is the way of every other file of the tree: a string that is
parsed, and not a reader of its own.  A JSON text cannot be read as a
window: a cut JSON is a broken JSON, so the guard of this reader is a
refusal -- a specification past `yeah-digest--spec-max-bytes' is a file
the digest names as too large to read, not a text it reads whole."
  (condition-case nil
      (let ((size (or (file-attribute-size (file-attributes file)) 0)))
        (if (> size yeah-digest--spec-max-bytes)
            nil
          (with-temp-buffer
            (let ((coding-system-for-read 'utf-8-unix))
              (insert-file-contents file))
            (json-parse-string (buffer-string)
                               :object-type 'plist :array-type 'list))))
    (error nil)))

(defun yeah-digest--spec (root)
  "Return the standing specification of the project at ROOT as text.
The specification of a project of this shape is the file `spec.json' and
the waves of the work: the number of the claims, and the last of the waves
with their titles."
  (let ((spec (expand-file-name "spec.json" root))
        (waves (expand-file-name "waves" root))
        (lines nil))
    (when (file-readable-p spec)
      (let ((claims (condition-case nil
                        (length (plist-get (yeah-digest--read-json spec) :claims))
                      (error nil))))
        (when claims
          (push (format "  spec.json holds %d claims" claims) lines))))
    (when (file-directory-p waves)
      (let ((files (sort (directory-files waves t "\\.json\\'") #'string<)))
        (push (format "  waves/ holds %d waves" (length files)) lines)
        (dolist (file (cl-subseq files (max 0 (- (length files) 4))))
          (let ((title (condition-case nil
                          (plist-get (yeah-digest--read-json file) :title)
                        (error nil))))
            (when title
              (push (format "    %s: %s"
                            (file-name-nondirectory file) title)
                    lines))))))
    (when lines
      (concat "the standing specification:\n"
              (mapconcat #'identity (nreverse lines) "\n")))))

(defun yeah-digest--project (&optional directory)
  "Return the digest of the project at DIRECTORY."
  (let* ((root (yeah-digest--canonical-root directory))
         (parts (list (format "the project at %s" root)
                      (yeah-digest--tree root)
                      (yeah-digest--documents root)
                      (yeah-digest--spec root))))
    (mapconcat #'identity (delq nil parts) "\n\n")))

(defun yeah-digest-text (&optional directory)
  "Return the digest of the project at DIRECTORY, or nil when there is none.
The digest is what the tool `project-digest' answers with.  The run of a
project may carry it in its first request, so that the model knows the
project before it asks about it."
  (condition-case nil
      (when (and (stringp directory) (file-directory-p directory))
        (yeah-digest--project directory))
    (error nil)))

(defun yeah-digest-tree-text (&optional directory)
  "Return the tree of the project at DIRECTORY, or nil when there is none.
The tree is the map of the project: the names of the files it holds.  It is
the part of the digest that a run carries in every request, because it is
the part that keeps a model from walking the project by hand."
  (condition-case nil
      (when (and (stringp directory) (file-directory-p directory))
        (yeah-digest--tree (yeah-digest--canonical-root directory)))
    (error nil)))

(defun yeah-digest-tools ()
  "Return the specification of the digest tool for Yeah's registry."
  (list
   (list :name "project-digest"
         :description "Return a digest of the project: the tree of the files, the head of the documents that describe it, and the standing specification. Use it to learn what a project is before reading its files one by one; the reads that follow are reads of the files the digest names."
         :input (list (list :name "directory" :type 'string :optional t))
         :kind "read"
         :risk "read"
         :output-limit yeah-files--output-limit
         :handler #'yeah-digest--project)))

(provide 'yeah-digest)
;;; yeah-digest.el ends here

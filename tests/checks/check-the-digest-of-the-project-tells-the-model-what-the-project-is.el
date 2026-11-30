;;; check-the-digest-of-the-project-tells-the-model-what-the-project-is.el --- the digest of the project -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The digest of a project answers the question "what is this project" in
;; one call: the tree of the files, the head of the documents that describe
;; it, and the standing specification it holds.
;;
;; The model that has no such call answers the question with dozens: it
;; reads the tree, then the documents one by one, then the specification,
;; and every one of those reads costs a call and a fold.  The live run of
;; 2026-11-30 read one file eight times and called three hundred and
;; twenty-eight tools to answer a question that the digest answers in one.
;;
;; Four things are checked here.
;;
;; 1. The digest names the directories of the project and the files of its
;;    root.
;; 2. The digest carries the head of the documents of the project, so that
;;    the model knows what the project says without reading the documents.
;; 3. The digest carries the number of the claims of the standing
;;    specification.
;; 4. The digest carries the titles of the last waves of the work.
;;
;; The control of the claim takes the documents out of the digest: the
;; check then fails by its own assertion.
;;
;; Exit codes: 0 -- the digest tells the model what the project is;
;; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-digest)
(require 'yeah-result)
(require 'yeah-tools)

(defconst yeah-check--title "the title of the wave"
  "The title of the wave of the project of the check.")

(defun yeah-check--project ()
  "Return a project of the check and the root of it.
The project is small and it holds one of everything the digest carries."
  (let* ((root (make-temp-file "yeah-digest" t))
         (docs (expand-file-name "docs" root))
         (waves (expand-file-name "waves" root))
         (lib (expand-file-name "lib" root)))
    (make-directory docs t)
    (make-directory waves t)
    (make-directory lib t)
    (with-temp-file (expand-file-name "README.md" root)
      (insert "the readme of the project\nthe second line of the readme\n"))
    (with-temp-file (expand-file-name "STATUS.md" docs)
      (insert "the status of the project\n"))
    (with-temp-file (expand-file-name "one.el" lib)
      (insert "(defun one () 1)\n"))
    (with-temp-file (expand-file-name "spec.json" root)
      (insert "{\"schema_version\": 7, \"claims\": [{\"id\": \"one\"}, {\"id\": \"two\"}]}\n"))
    (with-temp-file (expand-file-name "wave-x.json" waves)
      (insert (format "{\"id\": \"wave-x\", \"title\": \"%s\"}\n" yeah-check--title)))
    root))

(let* ((root (yeah-check--project))
       (failures nil))
  (unless (yeah-tools-get "project-digest")
    (yeah-tools-register (car (yeah-digest-tools))))
  (let* ((result (yeah-tools-call "project-digest" (list root)))
         (text (yeah-result-model-text result)))
    ;; 1. the tree of the project.
    (unless (and (string-match-p "lib/" text)
                 (string-match-p "README.md" text))
      (push "the digest does not name the tree of the project" failures))
    ;; 2. the head of the documents of the project.
    (unless (string-match-p "the readme of the project" text)
      (push "the digest does not carry the head of the documents" failures))
    ;; 3. the number of the claims of the specification.
    (unless (string-match-p "2 claims" text)
      (push "the digest does not carry the number of the claims" failures))
    ;; 4. the titles of the last waves of the work.
    (unless (string-match-p (regexp-quote yeah-check--title) text)
      (push "the digest does not carry the titles of the waves" failures)))
  (ignore-errors (delete-directory root t t))
  (dolist (failure failures)
    (message "digest: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-digest-of-the-project-tells-the-model-what-the-project-is.el ends here

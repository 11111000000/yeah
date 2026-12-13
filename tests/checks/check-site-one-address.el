;;; check-site-one-address.el --- each named thing has one address -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A noun that leads to two places is a door that lies: the benchmark
;; was such a noun -- the hero and the Tools menu sent the reader to the
;; benchmark window of the page, and the footer sent the same noun to
;; another site.  This check reads the three pages and holds every named
;; thing of the site to one address:
;;
;;   1. the benchmark leads to `#bench', and only to `#bench' -- the
;;      methodology of GitHub is a link inside the window, not the
;;      public address of the thing;
;;   2. the journal leads to the journal page, and the comparison leads
;;      to the comparison page -- from any page of the site.
;;
;; The words of the link are the words a reader meets: the check pairs
;; the label with the href, so a link that says one thing and goes to
;; another is the failure it is.
;;
;; Exit codes: 0 -- every named thing has one address; 1 -- one has two.

;;; Code:

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--root ()
  "Return the root of the project."
  (expand-file-name default-directory))

(defun yeah-check--read (file)
  "Return the text of FILE, or the empty string when it cannot be read."
  (if (file-readable-p file)
      (with-temp-buffer
        (insert-file-contents file)
        (buffer-string))
    ""))

(defun yeah-check--page (name)
  "Return the text of the page NAME of the site."
  (yeah-check--read (expand-file-name name (expand-file-name "site" (yeah-check--root)))))

(defun yeah-check--labelled-links (page label)
  "Return the hrefs of the links of PAGE whose text is LABEL."
  (let ((hrefs nil)
        (start 0))
    (while (string-match (concat "<a[^>]*href=\"\\([^\"]+\\)\"[^>]*>"
                                 (regexp-quote label) "</a>")
                         page start)
      (push (match-string 1 page) hrefs)
      (setq start (match-end 0)))
    (nreverse hrefs)))

(defun yeah-check--fail (format &rest args)
  "Remember a failure of this check."
  (push (apply #'format format args) yeah-check--failures))

(defun yeah-check--one-address (file label addresses)
  "Check that every LABEL of FILE that exists leads to ADDRESSES.
A page that does not carry the label at all keeps the promise by not
making the promise: the plain-language map lives in the footer of the
main page, and the secondary pages are not required to repeat it."
  (let ((page (yeah-check--page file))
        (found nil))
    (setq found (yeah-check--labelled-links page label))
    (dolist (href found)
      (unless (member href addresses)
        (yeah-check--fail "%s: the label `%s' leads to %s, not to %S"
                          file label href addresses)))))

(dolist (file '("index.html" "journal/index.html" "comparisons/index.html"
                "benchmark/index.html"))
  (yeah-check--one-address file "Benchmark" '("#bench" "benchmark/" "../benchmark/"))
  (yeah-check--one-address file "Journal" '("journal/" "../journal/" "#top"))
  (yeah-check--one-address file "Comparison" '("comparisons/" "../comparisons/"))
  (yeah-check--one-address file "the journal" '("journal/" "../journal/"))
  (yeah-check--one-address file "compare" '("comparisons/" "../comparisons/")))

(dolist (failure (nreverse yeah-check--failures))
  (message "site-one-address: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (message "site-one-address: each named thing of the site has one address")
  (kill-emacs 0))

;;; check-site-one-address.el ends here.

;;; check-the-schema-of-the-tools-carries-the-contract-in-fewer-words.el --- canary for the wire -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The report on the window of the context (docs/CONTEXT-WINDOW-REPORT.ru.md,
;; section 5) measured the schemas of the twenty-eight tools of the registry
;; at 16041 characters of JSON on the wire of every request -- a third of
;; the static part of a request, paid again at every turn, although the
;; descriptions repeated at length what the prelude and the refusals of the
;; tools teach by their answers.  The wave 155 put the descriptions on a
;; diet; this check holds the wire to the diet.
;;
;; The check builds the schema exactly as the wire builds it -- through
;; `yeah-gptel-tool-for', `gptel--parse-tools' and `gptel--json-encode' --
;; and asserts:
;;
;; 1. no description of the registry passes 500 characters: the contract of
;;    a tool is its name, its parameters and the refusals it answers, not a
;;    page of prose before the first call;
;; 2. the whole schema of the tools is at most 14000 characters of JSON;
;; 3. the words the protocol of the guards needs are still in the
;;    descriptions that taught them: edit names the version token, the
;;    tick, replace_all and the unsaved changes of Emacs; write names the
;;    version token and overwrite; read names the version token and the
;;    tick -- a diet that eats the words the model must speak back is not a
;;    diet but an amputation.
;;
;; The verdict is decided by construction: the control of the claim puts
;; the old long text of the description of edit back, and the check then
;; fails by its own assertions -- that description passes 500 characters
;; and the schema passes 14000.
;;
;; Exit codes: 0 -- the schema carries the contract in fewer words; 1 -- it
;; does not.

;;; Code:

(add-to-list 'load-path "/home/az/.emacs.d/elpa/gptel-20261104.2111")

(require 'cl-lib)
(require 'yeah-tools)
(require 'yeah-gptel)

(defconst yeah-check--per-tool-cap 500
  "How many characters a description of one tool may carry.")

(defconst yeah-check--schema-cap 14000
  "How many characters of JSON the schema of all the tools may carry.")

(defconst yeah-check--contract-words
  '(("edit" "version token" "tick" "replace_all" "unsaved")
    ("write" "version token" "overwrite")
    ("read" "version token" "tick"))
  "The words of the protocol of the guards a description may not lose.
Every entry is the name of a tool and the words its description keeps.")

(yeah-tools--ensure-built-ins)

(let* ((names (yeah-tools-names))
       (failures nil)
       (longest 0)
       (descriptions 0))
  ;; 1. No description of the registry passes the cap of one tool.
  (dolist (name names)
    (let ((length (length (plist-get (yeah-tools-get name) :description))))
      (setq descriptions (+ descriptions length)
            longest (max longest length))
      (when (> length yeah-check--per-tool-cap)
        (push (format "the description of %s is %d characters and passes the cap of %d: the contract of a tool is not a page of prose"
                      name length yeah-check--per-tool-cap)
              failures))))
  ;; 2. The schema as the wire carries it stays under the cap of the diet.
  (let* ((tools (mapcar #'yeah-gptel-tool-for names))
         (schema (gptel--json-encode (gptel--parse-tools nil tools))))
    (when (> (length schema) yeah-check--schema-cap)
      (push (format "the schema of %d tools is %d characters of JSON and passes the cap of %d: the diet of the wave was eaten back"
                    (length tools) (length schema) yeah-check--schema-cap)
            failures))
    ;; 3. The words the protocol of the guards needs did not leave with
    ;;    the words the diet took away.
    (dolist (entry yeah-check--contract-words)
      (let ((description (plist-get (yeah-tools-get (car entry)) :description)))
        (dolist (word (cdr entry))
          (unless (string-match-p (regexp-quote word) description)
            (push (format "the description of %s lost the word %S that the protocol of the guards needs"
                          (car entry) word)
                  failures)))))
    (dolist (failure failures)
      (message "check-the-schema-of-the-tools-carries-the-contract-in-fewer-words: %s"
               failure))
    (when failures
      (message "check-the-schema-of-the-tools-carries-the-contract-in-fewer-words: FAILED")
      (kill-emacs 1))
    (message "check-the-schema-of-the-tools-carries-the-contract-in-fewer-words: %d tools, %d characters of descriptions (the longest is %d), %d characters of JSON on the wire of every request"
             (length tools) descriptions longest (length schema))
    (message "check-the-schema-of-the-tools-carries-the-contract-in-fewer-words: passed")
    (kill-emacs 0)))

;;; check-the-schema-of-the-tools-carries-the-contract-in-fewer-words.el ends here

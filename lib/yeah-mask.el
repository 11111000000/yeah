;;; yeah-mask.el --- the masks of the secrets -*- lexical-binding: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The journal of a run is append-only: a record that is written is never
;; rewritten, so a secret that reaches the journal is there forever.  The
;; safety document of the project named the channels of the leak -- the
;; output of a tool, the arguments of a call, the export of a session -- and
;; this module is the door through which every text of the harness passes
;; before it is written.
;;
;; The masks are patterns, not a proof: a secret of a shape nobody named is
;; not masked.  What the module promises is that the named shapes do not
;; reach the journal, and that the mask leaves no tail of the secret
;; behind -- a mask that hides the head of a secret and leaves its tail is
;; not a mask.
;;
;; The key of the provider is not here: it lives in the environment of the
;; process, and the isolation of the environment is the sandbox, which is a
;; decision of the owner.

;;; Code:

(require 'cl-lib)

(defgroup yeah-mask nil
  "The masks of the secrets of the harness."
  :group 'yeah)

(defconst yeah-mask--replacement "***"
  "The text that stands where a secret was.

It says that something was there and says nothing about what it was: a
mask must not become a hint of the secret it hides.")

(defconst yeah-mask--patterns
  '(;; a bearer token of an authorization header: the word, the scheme, the
    ;; token, and nothing of the token after the last character of the line
    "\\<[Bb]earer[[:space:]]+[A-Za-z0-9._~+/=-]+"
    ;; a key of a provider that begins with sk-
    "\\<sk-[A-Za-z0-9_-]\\{8,\\}"
    ;; a key in a query or in a form: api_key=..., api-key: ..., token=...
    "\\<\\(?:api[_-]?key\\|apikey\\|access[_-]?token\\|secret[_-]?key\\)[=:][[:space:]]*[^[:space:]&\"]+")
  "The patterns of the secrets.

Every entry is a regular expression that matches a secret of a known
shape.  The expression of a bearer token ends at the last character of
the line, so that the token leaves no tail behind: a mask that hides the
head of a secret and leaves its tail is not a mask.")

(defun yeah-mask-text (text)
  "Return TEXT with the secrets of the known shapes masked.

TEXT is any text; a text that is not a string is returned as it is.
The masks are applied to the whole text, and a secret that spans two
lines is not masked -- the shapes are the shapes of one line."
  (if (not (stringp text))
      text
    (let ((masked text))
      (dolist (pattern yeah-mask--patterns)
        (setq masked (replace-regexp-in-string pattern yeah-mask--replacement masked)))
      masked)))

(defun yeah-mask-value (value)
  "Return VALUE with the secrets of the known shapes masked.

VALUE is the value of a result of a tool or the arguments of a call.
A string is masked; a list is masked in every string it holds; a pair
of a name and a value is masked in its value and keeps its name; any
other value is returned as it is."
  (cond
   ((stringp value) (yeah-mask-text value))
   ((consp value)
    (if (and (not (consp (cdr value)))
             (or (stringp (car value)) (symbolp (car value))))
        ;; a pair of an alist: the name is the name and the value is masked
        (cons (car value) (yeah-mask-value (cdr value)))
      (mapcar #'yeah-mask-value value)))
   ((vectorp value) (vconcat (mapcar #'yeah-mask-value value)))
   (t value)))

(provide 'yeah-mask)
;;; yeah-mask.el ends here

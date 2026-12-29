;;; yeah-i18n-ru.el --- the Russian catalog data of Yeah -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The Russian data of `yeah-i18n': the catalog entries and the plural
;; rule of the language.  Loaded lazily, only when `yeah-language' is
;; ru.  The entries arrive with the migration waves: the mechanism and
;; the rule land first (wave i298), the kernel strings land with their
;; wave, the mobile strings with theirs; the audit of each wave names
;; exactly the keys its call sites introduced.  The mobile layer
;; merges its own entries through its own data file
;; (`yeah-i18n-ru-mobile'), so the kernel carries no translation of a
;; surface it does not have.

;;; Code:

(require 'yeah-i18n)

(defconst yeah-i18n-ru--catalog
  '(;; The entries land with the migration waves; the audit of each
    ;; wave names exactly the keys its call sites introduced.
    )
  "The Russian catalog: English source text to Russian translation.
A counted string carries a vector [one few many].")

(defun yeah-i18n-ru--plural (n)
  "The Russian plural index of N: 0 one, 1 few, 2 many.
The rule of the Russian language: 11-14 are many; a last digit of 1 is
one; 2-4 are few; the rest are many.  The language data owns the rule;
the debrief migration retires the copy that lived in
`yeah-debug--ru-form', so one rule answers for the whole kernel."
  (let ((ten (mod n 10))
        (hundred (mod n 100)))
    (cond
     ((and (>= hundred 11) (<= hundred 14)) 2)
     ((= ten 1) 0)
     ((memq ten '(2 3 4)) 1)
     (t 2))))

(yeah-i18n-register 'ru yeah-i18n-ru--catalog #'yeah-i18n-ru--plural)

(provide 'yeah-i18n-ru)
;;; yeah-i18n-ru.el ends here

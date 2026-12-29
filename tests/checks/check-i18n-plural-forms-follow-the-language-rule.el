;;; check-i18n-plural-forms-follow-the-language-rule.el --- the count picks the form of the language -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; Wave i298: `yeah-trn' picks the plural form by the rule of the
;; person's language, not by the English two-form rule: Russian 1 is
;; one, 2-4 are few, 5 and 11-14 are many, 21 is one again.  The
;; English setting answers the English pair; a language whose catalog
;; lacks the entry falls back to the English pair.  The rule lives in
;; the language data file, so the mechanism knows no language.
;;
;; Control (must answer exit 1):
;;   sed -i 's/((and (>= hundred 11) (<= hundred 14)) 2)/((and (>= hundred 11) (<= hundred 14)) 0)/' lib/yeah-i18n-ru.el
;;
;; Exit codes: 0 -- every count picks its form; 1 -- a count picks a
;; wrong one.

;;; Code:

(require 'yeah-i18n)
(require 'yeah-i18n-ru)

(let ((failures nil))
  (yeah-i18n-register 'ru
                      '(("%d file" . ["%d файл" "%d файла" "%d файлов"])))
  (let ((yeah-language 'ru))
    (dolist (case '((1 . "%d файл") (2 . "%d файла") (4 . "%d файла")
                    (5 . "%d файлов") (11 . "%d файлов") (14 . "%d файлов")
                    (21 . "%d файл") (22 . "%d файла") (100 . "%d файлов")))
      (unless (equal (yeah-trn "%d file" "%d files" (car case) (car case))
                     (format (cdr case) (car case)))
        (push (format "ru count %d picks the wrong form" (car case))
              failures)))
    (unless (equal (yeah-trn "%d ghost" "%d ghosts" 5 5) "5 ghosts")
      (push "a missing ru plural entry does not fall back to the English pair"
            failures)))
  (let ((yeah-language 'en))
    (unless (equal (yeah-trn "%d file" "%d files" 1 1) "1 file")
      (push "the English singular does not answer the singular key" failures))
    (unless (equal (yeah-trn "%d file" "%d files" 2 2) "2 files")
      (push "the English plural does not answer the plural key" failures)))
  (dolist (failure failures)
    (message "i18n-plural: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-i18n-plural-forms-follow-the-language-rule.el ends here

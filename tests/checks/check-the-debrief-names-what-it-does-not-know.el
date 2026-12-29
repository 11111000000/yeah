;;; check-the-debrief-names-what-it-does-not-know.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The freeze report of 2026-12-11 asked «что повторилось?» and the
;; kernel had no answer: the report of an empty evening skipped its
;; emptiness.  The debrief owes the person the name of every blank:
;; an unarmed recorder, a missing journal, an empty event list and
;; an empty *Messages* are named, not skipped.

;; Control: the sed that silences the empty recorder line
;;   sed -i 's/самописец не включался/самописец молчит/' lib/yeah-i18n-ru.el
;; turns this check red.

;;; Code:

(require 'cl-lib)
(require 'yeah-debrief)

(let* ((home (make-temp-file "yeah-debrief-empty" t))
       (default-directory (file-name-as-directory home))
       (yeah-data-home home)
       (yeah-debug-directory (expand-file-name "debug" home))
       (yeah-debug--armed nil)
       (yeah-debug--armed-origin nil)
       ;; The report speaks the language of the person; this check
       ;; walks the Russian road (the English road is the unit test's).
       (yeah-language 'ru)
       (failures nil)
       (text nil))
  (with-current-buffer (get-buffer-create "*Messages*")
    (let ((inhibit-read-only t))
      (erase-buffer)))
  (setq text (yeah-debrief-text))
  (unless (string-match-p "самописец не включался" text)
    (push "the unarmed recorder is not named" failures))
  (unless (string-match-p "журналы не найдены" text)
    (push "the missing journals are not named" failures))
  (unless (string-match-p "событий нет" text)
    (push "the empty event list is not named" failures))
  (unless (string-match-p "пусто" text)
    (push "the empty *Messages* is not named" failures))
  (unless (string-match-p "Что делать" text)
    (push "the next step of the person is not named" failures))
  (dolist (failure failures)
    (message "debrief-unknown: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-debrief-names-what-it-does-not-know.el ends here

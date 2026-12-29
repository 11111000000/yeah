;;; check-i18n-kernel-catalog-complete.el --- the kernel catalog covers every kernel call site -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; Wave i300: every user-facing string of the kernel goes through
;; `yeah-tr' with a literal English key, and the Russian catalog
;; carries every key the kernel names -- no missing entry, no dead
;; entry, no format-letter mismatch, no dynamic key, no unreadable
;; file.  The audit reads the kernel as Elisp forms; the check reads
;; the audit.  The vacuity guard: the report must name call sites, or
;; the empty lists are a report about nothing.
;;
;; Control (must answer exit 1):
;;   sed -i '/("Allow once" . "Разрешить один раз")/d' lib/yeah-i18n-ru.el
;;
;; Exit codes: 0 -- the catalog covers the kernel; 1 -- a direction
;; names an item, or the report names no call sites.

;;; Code:

(require 'yeah-i18n)
(require 'yeah-i18n-ru)

(let* ((files (directory-files "lib" t "\\.el\\'"))
       (report (yeah-i18n-audit files 'ru))
       (failures nil))
  (unless (> (plist-get report :call-sites) 0)
    (push "the audit names no call sites: the empty lists prove nothing"
          failures))
  (dolist (direction '(:missing :dead :specs :dynamic :unreadable))
    (let ((items (plist-get report direction)))
      (when items
        (push (format "%s names %d item(s), first: %S"
                      direction (length items) (car items))
              failures))))
  (unless (> (hash-table-count (yeah-i18n--catalog 'ru)) 0)
    (push "the Russian catalog is empty" failures))
  (dolist (failure failures)
    (message "i18n-kernel-complete: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-i18n-kernel-catalog-complete.el ends here

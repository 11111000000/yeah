;;; check-i18n-audit-names-missing-dead-and-broken-formats.el --- the audit bites in every direction -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; Wave i298: the audit reads the source as Elisp forms and names, in
;; one report, the keys a catalog lacks (:missing), the entries no
;; call site names (:dead), the translations whose format conversion
;; letters differ from the key (:specs), and the calls whose key is
;; not a literal string (:dynamic).  This is the machine that makes
;; adding a translation mechanical: the audit names the work, the
;; data file fills it, the audit turns green.  A check that cannot
;; fail is a comment; the control below removes one direction and the
;; check must redden by the real assertion.
;;
;; Control (must answer exit 1):
;;   sed -i 's/(push key dead)/(ignore key)/' lib/yeah-i18n.el
;;
;; Exit codes: 0 -- every direction names its fixture; 1 -- a
;; direction is silent or names the wrong item.

;;; Code:

(require 'yeah-i18n)

(let* ((root (make-temp-file "yeah-i18n-audit" t))
       (fixture (expand-file-name "fixture.el" root))
       (failures nil))
  (with-temp-file fixture
    (insert "(yeah-tr \"Alpha %s\" 1)\n"
            "(yeah-tr \"Beta %d\" 2)\n"
            "(yeah-tr (concat \"Dyn\" \"amic\"))\n"
            "(defun f () (yeah-tr \"Gamma\"))\n"
            "(yeah-trn \"%d item\" \"%s items\" 3)\n"
            ;; The tail of a definition is not a call of its name: a
            ;; function named yeah-tr must not read as a dynamic key.
            "(defun yeah-tr (x) \"doc\" x)\n"))
  ;; Gamma is present, Alpha is missing, the entry of the Beta key
  ;; carries %s where the key carries %d, Ghost is dead, the concat
  ;; key is dynamic, and the English pair of the yeah-trn call differs.
  (yeah-i18n-register 'ru
                      '(("Beta %d" . "Бета %s")
                        ("Ghost" . "Призрак")
                        ("Gamma" . "Гамма")))
  (let* ((report (yeah-i18n-audit (list fixture) 'ru))
         (missing (plist-get report :missing))
         (dead (plist-get report :dead))
         (specs (plist-get report :specs))
         (dynamic (plist-get report :dynamic))
         (unreadable (plist-get report :unreadable)))
    (unless (member "Alpha %s" missing)
      (push ":missing does not name the called-but-absent key" failures))
    (unless (member "%d item" missing)
      (push ":missing does not name the yeah-trn singular key" failures))
    (when (member "Gamma" missing)
      (push ":missing names a key the catalog carries" failures))
    (unless (member "Ghost" dead)
      (push ":dead does not name the entry no call site names" failures))
    (when (member "Gamma" dead)
      (push ":dead names an entry a call site names" failures))
    (unless (member "Beta %d" specs)
      (push ":specs does not name the %d key whose translation carries %s" failures))
    (unless (member "%d item" specs)
      (push ":specs does not name the broken English yeah-trn pair" failures))
    (unless (member fixture dynamic)
      (push ":dynamic does not name the file of the non-literal key" failures))
    (when unreadable
      (push ":unreadable names a file that reads" failures))
    (unless (member '("Alpha %s" . "") (yeah-i18n-skeleton report))
      (push "the skeleton does not carry the missing key" failures)))
  ;; A file that does not read is named, never silently skipped.
  (let ((broken (expand-file-name "broken.el" root)))
    (with-temp-file broken (insert "(defun broken ()\n"))
    (unless (member broken (plist-get (yeah-i18n-audit (list broken) 'ru)
                                      :unreadable))
      (push ":unreadable does not name the file that does not read" failures)))
  (ignore-errors (delete-directory root t))
  (dolist (failure failures)
    (message "i18n-audit: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-i18n-audit-names-missing-dead-and-broken-formats.el ends here

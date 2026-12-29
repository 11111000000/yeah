;;; check-icon-registry.el --- canary for the icon registry -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; `yeah-faces--kind-specs' is the central registry of the decoration of
;; Yeah: every semantic kind names a face, a readable label and an
;; optional Nerd Icon.  The registry is only honest if the icon names it
;; carries are names the decoration font actually renders: a name
;; missing from the nerd-icons data table yields nil from the provider,
;; and a typo yields the picture of another glyph.  This check reads the
;; data table of the codicon set (the same table the APK of the port
;; ships) and verifies that every :icon of the registry names a real
;; codicon, that every kind resolves through `yeah-faces--kind-spec' to
;; a face that exists and a non-empty label, and that the run-state
;; kinds the words of the kernel name (`running', `awaiting-approval',
;; `deferred', `done', `cancelled', `abandoned', `blocked', `idle',
;; `unknown') are in the registry, and that the machinery kinds the
;; journal draws (`approval', `activity', `event', `bookkeeping',
;; `todo') are present with their pinned glyphs.  A consumer may ask a
;; state by its own word; the registry answers.
;;
;; The path of the data directory is taken from the environment
;; variable YEAH_NERD_ICONS_DATA.  Without it the check looks in the
;; payload of the mobile repository and in the installed nerd-icons
;; package.  When no data table is found anywhere, the glyph audit is
;; skipped with an explicit notice and the structural part still runs:
;; the structural part needs no font.
;;
;; The falsifier: rename an :icon in the registry to a name absent from
;; the data table (say "nf-cod-nosuchglyph") and the check fails on it;
;; delete a state entry and it fails on the required kinds.
;;
;; Exit codes: 0 - the registry is sound (or the glyph audit skipped);
;; 1 - it is not.

;;; Code:

(require 'yeah-faces)

(defvar icon-registry-check--data-dirs
  (list (getenv "YEAH_NERD_ICONS_DATA")
        "/home/az/Projects/yeah-mobile/payload/yeah-mobile/nerd-icons/data"
        (when-let* ((lib (locate-library "nerd-icons")))
          (expand-file-name "data" (file-name-directory lib))))
  "Places searched for `nerd-icons-data-codicon.el', first hit wins.")

(defun icon-registry-check--codicon-names-in (file)
  "Return the codicon names listed by the data source FILE, or nil.
The data file pairs every name with its glyph on one line: a quoted
name inside a quoted cons cell.  The audit needs the names alone, so
the scan reads them by pattern instead of evaluating the source: the
table of private-use characters is huge, machine-generated, and this
station's reader misbehaves on buffer input (measured on 2026-12-28),
while a line scan names a name whatever the buffer's syntax holds.
No data file, no names."
  (when (file-regular-p file)
    (let ((names ())
          (case-fold-search nil))
      (with-temp-buffer
        (insert-file-contents file)
        (goto-char (point-min))
        (while (re-search-forward
                "^[ \t]*(\"\\(nf-cod-[0-9a-zA-Z_.-]+\\)\"" nil t)
          (push (match-string-no-properties 1) names))
        (nreverse names)))))

(defun icon-registry-check--codicon-names ()
  "Return the list of codicon names, or nil when no data table is found."
  (catch 'found
    (dolist (dir icon-registry-check--data-dirs)
      (when (and dir (file-directory-p dir))
        (let ((names (icon-registry-check--codicon-names-in
                      (expand-file-name "nerd-icons-data-codicon.el" dir))))
          (when names
            (throw 'found names)))))
    nil))

(let* ((registry yeah-faces--kind-specs)
       (required-kinds '(user assistant reasoning metadata dimmed file buffer
                         tool pending running success warning error grants
                         code output key-hint button
                         awaiting-approval deferred done cancelled abandoned
                         blocked idle history unknown close refresh
                         approval activity event bookkeeping todo))
       (required-icons '(("awaiting-approval" . "nf-cod-watch")
                         ("done" . "nf-cod-pass")
                         ("cancelled" . "nf-cod-stop_circle")
                         ("abandoned" . "nf-cod-stop_circle")
                         ("blocked" . "nf-cod-error")
                         ("idle" . "nf-cod-history")
                         ("history" . "nf-cod-history")
                         ("unknown" . "nf-cod-question")
                         ("close" . "nf-cod-close")
                         ("refresh" . "nf-cod-refresh")
                         ("approval" . "nf-cod-shield")
                         ("activity" . "nf-cod-pulse")
                         ("event" . "nf-cod-broadcast")
                         ("bookkeeping" . "nf-cod-note")
                         ("todo" . "nf-cod-checklist")))
       (failures ())
       (codicons (icon-registry-check--codicon-names)))
  ;; The structural part: the registry resolves, and every entry carries
  ;; a face that exists and a readable label.
  (dolist (kind required-kinds)
    (unless (assq kind registry)
      (push (format "the registry names no %S kind" kind) failures)))
  (dolist (entry registry)
    (let* ((kind (car entry))
           (spec (yeah-faces--kind-spec kind))
           (face (plist-get spec :face))
           (label (plist-get spec :label))
           (icon (plist-get (cdr entry) :icon)))
      (unless (equal spec (cdr entry))
        (push (format "%S does not resolve to its own entry" kind) failures))
      (unless (facep face)
        (push (format "%S names a face that does not exist: %S" kind face)
              failures))
      (unless (and (stringp label) (not (string-empty-p label)))
        (push (format "%S has no readable label" kind) failures))
      (when (and icon (not (string-prefix-p "nf-cod-" icon)))
        (push (format "%S names a non-codicon icon: %S" kind icon)
              failures))))
  (dolist (pair required-icons)
    (let ((icon (plist-get (cdr (assq (intern (car pair)) registry)) :icon)))
      (unless (equal icon (cdr pair))
        (push (format "the %S kind carries %S, not %S"
                      (car pair) icon (cdr pair))
              failures))))
  ;; The glyph part: every named icon exists in the data table of the
  ;; font, which is the table the APK ships.
  (if (null codicons)
      (message (concat "icon-registry: SKIP the glyph audit -- no nerd-icons "
                       "data table found (set YEAH_NERD_ICONS_DATA)"))
    (let ((bare 0))
      (dolist (entry registry)
        (let ((icon (plist-get (cdr entry) :icon)))
          (cond
           ((null icon)
            (setq bare (1+ bare)))
           ((not (member icon codicons))
            (push (format "%S names an icon absent from the codicon data: %S"
                          (car entry) icon)
                  failures)))))
      (message "icon-registry: %d entries audited against %d codicon glyphs (%d kinds name no icon by design)"
               (length registry) (length codicons) bare)))
  (dolist (failure (nreverse failures))
    (message "icon-registry: FAIL: %s" failure))
  (if failures
      (kill-emacs 1)
    (message "icon-registry: the registry is sound")
    (kill-emacs 0)))

;;; check-icon-registry.el ends here

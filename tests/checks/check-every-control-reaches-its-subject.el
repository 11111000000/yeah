;;; check-every-control-reaches-its-subject.el --- every control changes something -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A control whose pattern matches nothing reaches nothing: the run of
;; the method answers inconclusive, and inconclusive is not pass.  The
;; race of 2026-12-08 recorded one (the first control of the claim
;; the-model-is-told-a-quiet-command-may-be-working replaced one sentence
;; while the word appeared twice, and the telling survived the mutation).
;; The second case arrived on 2026-12-11: the first control of the claim
;; the-buffer-of-a-job-holds-its-tail named three closing parentheses
;; where the subject held two, the sed matched nothing, and this check
;; named the control that reached nothing before the merge took the
;; broken claim in.
;;
;; This check applies every control of every active claim to a copy of
;; the files the control names (spec.json is always among them) and
;; requires the control to change at least one of them.  Each control
;; runs against a restored copy, so one control's changes never cover
;; another's.
;;
;; The check was a python heredoc inside a shell wrapper until the wave
;; of 2026-12-17: the tree that asks sed and emacs to prove its claims
;; no longer asks python to read its own spec.  The check is Elisp now,
;; on the platform of the kernel it guards.
;;
;; Exit codes: 0 — every control reaches its subject; 1 — a control
;; reaches nothing, or names no file, or has no control at all, or the
;; floor of the claims is not met.

;;; Code:

(require 'cl-lib)
(require 'json)

(defun control-reach--root ()
  "Return the root of the repository this check lives in."
  (directory-file-name
   (file-name-directory
    (directory-file-name
     (file-name-directory
      (directory-file-name
       (file-name-directory load-file-name)))))))

(defun control-reach--claims (root)
  "Return the claims of the spec at ROOT."
  (plist-get
   (with-temp-buffer
     (insert-file-contents (expand-file-name "spec.json" root))
     (json-parse-string (buffer-string)
                        :object-type (quote plist)
                        :array-type (quote list)))
   :claims))

(defun control-reach--collect (claims)
  "Return (CONTROLS . FAILURES) of the non-archived CLAIMS.
A claim without a control is a failure, not a skip: a claim whose
falsifier cannot bite is not established."
  (let ((controls nil)
        (failures nil))
    (dolist (claim claims)
      (unless (eq (plist-get claim :archived) t)
        (let ((control (plist-get claim :control)))
          (if (or (null control) (not (stringp control))
                  (string-empty-p control))
              (push (format "the claim %s has no control"
                            (plist-get claim :id))
                    failures)
            (push (cons (plist-get claim :id) control) controls)))))
    (cons (nreverse controls) (nreverse failures))))

(defun control-reach--named-files (root controls)
  "Return the files of ROOT the CONTROLS name, plus spec.json.
A candidate that climbs with .. is skipped; a candidate without a
slash must end in .md or .json, the way the python reader required;
a candidate that is not a regular file of the tree is skipped."
  (let ((named (list "spec.json")))
    (dolist (pair controls)
      (let ((control (cdr pair))
            (start 0))
        (while (string-match "[A-Za-z0-9._/-]+" control start)
          (let ((candidate (match-string 0 control)))
            (setq start (match-end 0))
            (when (and (not (string-match-p "\\.\\." candidate))
                       (or (string-match-p "/" candidate)
                           (string-match-p "\\.\\(?:json\\|md\\)\\'"
                                           candidate)))
              (when (file-regular-p (expand-file-name candidate root))
                (cl-pushnew candidate named :test #'equal)))))))
    named))

(defun control-reach--bytes (path)
  "Return the raw bytes of the file at PATH."
  (with-temp-buffer
    (set-buffer-multibyte nil)
    (insert-file-contents-literally path)
    (buffer-string)))

(defun control-reach--write (path bytes)
  "Write BYTES to the file at PATH, without a message."
  (with-temp-buffer
    (set-buffer-multibyte nil)
    (insert bytes)
    (write-region (point-min) (point-max) path nil)))

(defun control-reach--run ()
  "Run the check and return its exit code."
  (let* ((root (control-reach--root))
         (claims (control-reach--claims root))
         (collected (control-reach--collect claims))
         (controls (car collected))
         (failures (cdr collected)))
    (if (< (length controls) 30)
        (progn
          (message "control-reach: only %d controls found; the reader of the spec is broken"
                   (length controls))
          (dolist (pair (seq-take controls 5))
            (message "control-reach: saw %s" (car pair)))
          (dolist (failure failures)
            (message "control-reach: %s" failure))
          1)
      (let* ((named (control-reach--named-files root controls))
             (tmp (expand-file-name ".math/control-reach-check" root))
             (pristine nil))
        (when (file-directory-p tmp)
          (delete-directory tmp t t))
        (dolist (name named)
          (let ((dst (expand-file-name name tmp)))
            (make-directory (file-name-directory dst) t)
            (copy-file (expand-file-name name root) dst t)
            (push (cons name (control-reach--bytes dst)) pristine)))
        (unwind-protect
            (dolist (pair controls)
              ;; Restore only what a control changed: one control's
              ;; changes never cover another's answer, and a write per
              ;; control is cheaper than a write per file per control.
              (dolist (entry pristine)
                (let ((dst (expand-file-name (car entry) tmp)))
                  (unless (string= (control-reach--bytes dst) (cdr entry))
                    (control-reach--write dst (cdr entry)))))
              ;; `let*' and not `let': the initforms of a plain `let'
              ;; are evaluated before any variable is bound, so a
              ;; call-process in the binding list would still run in
              ;; the directory of the Emacs that loaded the check --
              ;; the first version of this rewrite edited the living
              ;; tree instead of the copy, and the guard of the copy
              ;; saw no change at all.
              (let* ((default-directory (file-name-as-directory tmp))
                     (exit (call-process "sh" nil nil nil "-c" (cdr pair))))
                (unless (cl-some
                         (lambda (entry)
                           (not (string=
                                 (control-reach--bytes
                                  (expand-file-name (car entry) tmp))
                                 (cdr entry))))
                         pristine)
                  (push (format "the control of %s reaches nothing (exit %s)"
                                (car pair) exit)
                        failures))))
          (when (file-directory-p tmp)
            (delete-directory tmp t t)))
        (if failures
            (progn
              (dolist (failure failures)
                (message "control-reach: %s" failure))
              1)
          (message "control-reach: %d controls, every one reaches its subject (%d files in the copy)"
                   (length controls) (length named))
          0)))))

(let ((code (control-reach--run)))
  (when (/= code 0)
    (kill-emacs code)))

;;; check-every-control-reaches-its-subject.el ends here

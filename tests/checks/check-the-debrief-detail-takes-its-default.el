;;; check-the-debrief-detail-takes-its-default.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-19 04:13 UTC called the debrief with
;; (""), meaning "the report", and the tool answered a refusal:
;; "debrief_text: the detail must be human or full".  The same session
;; read `journal-query', whose rake already takes last="" as the
;; default -- two tools of one session disagreed about what an empty
;; argument means.  An empty detail carries no opinion, so it is the
;; default now; a detail that names something else is still refused,
;; by name.
;;
;; Control: the sed that keeps the empty detail instead of the default
;;   sed -i 's/(setq detail "human"))/(setq detail detail))/' lib/yeah-debrief.el
;; turns this check red: the empty detail is refused again.

;;; Code:

(require 'cl-lib)
(require 'yeah-debrief)

(let* ((home (make-temp-file "yeah-debrief-default" t))
       (default-directory (file-name-as-directory home))
       (yeah-debrief-file (expand-file-name "yeah-debrief.txt" home))
       (yeah-data-home home)
       (yeah-debug-directory (expand-file-name "debug" home))
       (yeah-debug--armed nil)
       (yeah-debug--armed-origin nil)
       (failures nil))
  (with-current-buffer (get-buffer-create "*Messages*")
    (let ((inhibit-read-only t))
      (erase-buffer)))
  ;; The empty string is the default, not a refusal.
  (let ((empty (yeah-debrief-tool "")))
    (unless (plist-get empty :ok)
      (push "the empty detail was refused instead of taken as the default"
            failures))
    (unless (equal (plist-get (plist-get empty :metadata) :detail) "human")
      (push "the empty detail did not answer as human" failures))
    (unless (and (stringp (plist-get empty :content))
                 (> (length (plist-get empty :content)) 0))
      (push "the empty detail answered without its report" failures))
    (unless (file-exists-p yeah-debrief-file)
      (push "the default answer wrote no file" failures)))
  ;; nil answers too.
  (let ((bare (yeah-debrief-tool nil)))
    (unless (and (plist-get bare :ok)
                 (equal (plist-get (plist-get bare :metadata) :detail)
                        "human"))
      (push "a call without a detail was refused or lost its default"
            failures)))
  ;; A detail that names something else is still refused, by name.
  (let ((bad (condition-case err
                 (progn (yeah-debrief-tool "verbose") nil)
               (user-error err))))
    (unless (and bad (string-match-p "human or full" (format "%S" bad)))
      (push "a made-up detail was not refused by name" failures)))
  (delete-directory home t)
  (dolist (failure failures)
    (message "debrief-default: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-debrief-detail-takes-its-default.el ends here

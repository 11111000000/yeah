;;; check-the-debrief-tool-writes-its-file.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The report the debrief text carries promises «Файл уже записан»,
;; and the live session of 2026-12-16 09:01 UTC paid for the promise:
;; debrief_text answered with it, the read of the same path answered
;; «File does not exist» -- the promise and the action were two roads.
;; The tool road now keeps the promise: the file is written before the
;; answer travels, the answer names the path in its metadata, and the
;; content of the file is the content of the answer.

;; Control: the sed that keeps the path and drops the write
;;   sed -i 's/(yeah-debrief--write-tool-file text)/(progn nil yeah-debrief-file)/' lib/yeah-debrief.el
;; turns this check red by its own assertion: the answer names a file
;; the tool road never wrote, and the file does not exist.

;;; Code:

(require 'cl-lib)
(require 'yeah-debrief)

(let* ((home (make-temp-file "yeah-debrief-tool-file" t))
       (default-directory (file-name-as-directory home))
       (yeah-debrief-file (expand-file-name "yeah-debrief.txt" home))
       (yeah-data-home home)
       (yeah-debug-directory (expand-file-name "debug" home))
       (yeah-debug--armed nil)
       (yeah-debug--armed-origin nil)
       (failures nil)
       (result nil))
  (with-current-buffer (get-buffer-create "*Messages*")
    (let ((inhibit-read-only t))
      (erase-buffer)))
  (setq result (yeah-debrief-tool))
  (let ((content (plist-get result :content))
        (metadata (plist-get result :metadata)))
    (unless (and (stringp content) (> (length content) 0))
      (push "the tool answered without its report" failures))
    (unless (and (stringp content)
                 (string-match-p "Файл уже записан" content))
      (push "the report does not carry the promise of the file" failures))
    (unless (file-exists-p yeah-debrief-file)
      (push "the promised file does not exist after the answer" failures))
    (when (file-exists-p yeah-debrief-file)
      (let ((body nil))
        (with-temp-buffer
          (insert-file-contents yeah-debrief-file)
          (setq body (buffer-string)))
        ;; The report is cut at its cap before the file is written, so
        ;; the file holds exactly what the answer carried.
        (unless (equal body content)
          (push "the file holds a text the answer did not carry" failures))))
    (unless (and (plistp metadata)
                 (equal (plist-get metadata :file) yeah-debrief-file))
      (push "the metadata of the answer does not name the file" failures)))
  (dolist (failure failures)
    (message "debrief-tool-file: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-debrief-tool-writes-its-file.el ends here

;;; check-the-debrief-copy-survives-a-half-alive-emacs.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The freeze that asks for the debrief may have taken the clipboard
;; with it.  The copy writes the file to the disk before it asks the
;; kill ring for anything, so the person whose Emacs is half dead
;; still holds the whole report in one file.

;; Control: the sed that skips the file
;;   sed -i 's/(yeah-debrief--write-file text)/(ignore text)/' lib/yeah-debrief.el
;; turns this check red.

;;; Code:

(require 'cl-lib)
(require 'yeah-debrief)

(let* ((home (make-temp-file "yeah-debrief-half" t))
       (default-directory (file-name-as-directory home))
       (yeah-data-home home)
       (yeah-debug-directory (expand-file-name "debug" home))
       (yeah-debrief-file (expand-file-name "report.txt" home))
       (failures nil)
       (path nil))
  (cl-letf (((symbol-function 'kill-new)
             (lambda (_text)
               (signal 'error '("the clipboard is dead")))))
    (condition-case err
        (setq path (yeah-debrief-copy))
      (error (push (format "the copy died with the clipboard: %s"
                           (error-message-string err))
                   failures))))
  (unless (and path (stringp path))
    (push "the copy did not answer with the path" failures))
  (unless (file-exists-p yeah-debrief-file)
    (push "the file was not written before the clipboard" failures))
  (unless (and (file-exists-p yeah-debrief-file)
               (> (file-attribute-size
                   (file-attributes yeah-debrief-file))
                  0))
    (push "the written file is empty" failures))
  (dolist (failure failures)
    (message "debrief-half-alive: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-debrief-copy-survives-a-half-alive-emacs.el ends here

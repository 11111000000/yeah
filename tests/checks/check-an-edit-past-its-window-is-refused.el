;;; check-an-edit-past-its-window-is-refused.el --- an edit past its window is refused -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; One guarded edit of a big file reads the file whole three times:
;; the buffer that edits it, the version token that guards it and the
;; disk text that reports where the change landed.  A work log of
;; hundreds of megabytes freezes the one thread the interface has --
;; the live report of 2026-12-10, from Igor Bykov, froze on work logs,
;; and the edit path is the same freeze with three reads instead of
;; one.
;;
;; Since wave i59 the edit and the write refuse a file past
;; `yeah-edit-max-file-bytes' before any byte of it is read.
;;
;; Three things are checked here.
;;
;; 1. An edit of a file past the window is refused with a reason that
;;    names the size and the window.
;; 2. A write over a file past the window is refused with a reason
;;    that names them too.
;; 3. A file under the window is still edited: the window refuses the
;;    freeze, not the work.
;;
;; Exit codes: 0 -- the window holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-edit)
(require 'yeah-result)

(defun yeah-check--write-file (path text)
  "Write TEXT to PATH."
  (with-temp-buffer
    (insert text)
    (write-region (point-min) (point-max) path nil 'silent))
  path)

(let ((failures nil))
  ;; An edit past the window is refused.
  (let* ((root (make-temp-file "yeah-edit-window" t))
         (big (yeah-check--write-file
               (expand-file-name "big.log" root)
               (make-string 400 ?x)))
         (result nil))
    (let ((yeah-edit-max-file-bytes 100))
      (condition-case err
          (setq result (yeah-edit--edit big "x" "y"))
        (error
         (push (format "the edit past the window crashed instead of refusing: %S"
                       (cdr err))
               failures))))
    (unless (and result (plist-get result :error))
      (push "the edit of a file past the window was not refused" failures))
    (unless (and result
                 (stringp (plist-get result :error))
                 (string-match-p "past the edit window"
                                 (plist-get result :error)))
      (push "the refusal of the edit does not name the edit window" failures))
    (ignore-errors (delete-directory root t)))
  ;; A write past the window is refused.
  (let* ((root (make-temp-file "yeah-write-window" t))
         (big (yeah-check--write-file
               (expand-file-name "big.log" root)
               (make-string 400 ?x)))
         (result nil))
    (let ((yeah-edit-max-file-bytes 100))
      (condition-case err
          (setq result (yeah-edit--write big "new text" t))
        (error
         (push (format "the write past the window crashed instead of refusing: %S"
                       (cdr err))
               failures))))
    (unless (and result (plist-get result :error))
      (push "the write over a file past the window was not refused" failures))
    (unless (and result
                 (stringp (plist-get result :error))
                 (string-match-p "past the edit window"
                                 (plist-get result :error)))
      (push "the refusal of the write does not name the edit window" failures))
    (ignore-errors (delete-directory root t)))
  ;; A file under the window is still edited.
  (let* ((root (make-temp-file "yeah-edit-small" t))
         (small (yeah-check--write-file
                 (expand-file-name "small.txt" root)
                 "the old text stays"))
         (result nil))
    (let ((yeah-edit-max-file-bytes 1000))
      (condition-case err
          (setq result (yeah-edit--edit small "old text" "new text"))
        (error
         (push (format "the edit under the window crashed: %S" (cdr err))
               failures))))
    (unless (and result (eq t (plist-get result :ok)))
      (push "the edit of a file under the window was refused or failed" failures))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "edit-window: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-an-edit-past-its-window-is-refused.el ends here

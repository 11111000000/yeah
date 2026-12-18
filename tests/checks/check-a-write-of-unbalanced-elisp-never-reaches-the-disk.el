;;; check-a-write-of-unbalanced-elisp-never-reaches-the-disk.el --- the write boundary refuses unbalance -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; Wave i162 moved the boundary before the bytes: the edit and write
;; tools refuse a change that leaves an Elisp (.el) file unbalanced.
;; The refusal is a structured tool error that names the file, the
;; line, the column and the open paren that was never closed; the
;; bytes never reach the disk, and an edit that was applied in memory
;; is rolled back by its own atomic-change-group.
;;
;; This check drives the handlers the way the registry drives them:
;;
;;   1. write of unbalanced Elisp -- refused, disk untouched, the
;;      position fields present;
;;   2. write of balanced Elisp -- lands, as before;
;;   3. write of unbalanced text into a non-Elisp file -- lands, the
;;      scope of the boundary is honest;
;;   4. an edit that would leave the file unbalanced -- refused, the
;;      disk byte-identical, the refusal carries the place;
;;   5. the repair path -- a file that is broken on disk (made
;;      outside the tools) is fixed by one balancing edit.
;;
;; Exit codes: 0 -- the boundary holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-edit)

(let* ((dir (make-temp-file "yeah-write-boundary" t))
       (failures nil))
  (cl-labels ((report (name condition)
               (unless condition (push name failures))))
    ;; 1. the write of unbalanced Elisp
    (let* ((path (expand-file-name "broken.el" dir))
           (r (yeah-edit--write path "(defun f ()\n" nil))
           (meta (plist-get r :metadata)))
      (report "T1: the broken write answered ok" (not (plist-get r :ok)))
      (report "T1: the broken write touched the disk" (not (file-exists-p path)))
      (report "T1: the refusal names no line" (integerp (plist-get meta :line)))
      (report "T1: the refusal names no column" (integerp (plist-get meta :column)))
      (report "T1: the refusal names no opener" (integerp (plist-get meta :opener-line)))
      (report "T1: the refusal is not marked written"
              (null (plist-get meta :written))))
    ;; 2. the write of balanced Elisp lands
    (let* ((path (expand-file-name "ok.el" dir))
           (r (yeah-edit--write path "(defun f ()\n  (message \"hi\"))\n" nil)))
      (report (format "T2: the balanced write was refused: %S" (plist-get r :error))
              (plist-get r :ok))
      (report "T2: the balanced write never landed" (file-exists-p path)))
    ;; 3. a non-Elisp file keeps its advisory road
    (let ((r (yeah-edit--write (expand-file-name "note.txt" dir) "(not lisp (" nil)))
      (report "T3: the non-Elisp write was refused" (plist-get r :ok)))
    ;; 4. the edit that would leave the file unbalanced
    (let* ((path (expand-file-name "ok.el" dir))
           (before (with-temp-buffer
                     (insert-file-contents path)
                     (buffer-string)))
           (r (yeah-edit--edit path "(message \"hi\")" "(message \"hi\"" nil nil))
           (after (with-temp-buffer
                    (insert-file-contents path)
                    (buffer-string))))
      (report "T4: the breaking edit answered ok" (not (plist-get r :ok)))
      (report "T4: the breaking edit reached the disk" (string= before after))
      (report "T4: the refusal names no line" (integerp (plist-get (plist-get r :metadata) :line))))
    ;; 5. the repair path: one balancing edit fixes a broken file
    (let* ((path (expand-file-name "broken2.el" dir))
           (_ (with-temp-buffer
                (insert "(defun g () (skip)\n")
                (write-region (point-min) (point-max) path nil 'silent)))
           (r (yeah-edit--edit path "(skip)" "(skip))" nil nil))
           (disk (with-temp-buffer
                   (insert-file-contents path)
                   (buffer-string))))
      (report (format "T5: the balancing repair was refused: %S" (plist-get r :error))
              (plist-get r :ok))
      (report "T5: the repaired file is still broken"
              (string= disk "(defun g () (skip))\n"))))
  (ignore-errors (delete-directory dir t))
  (dolist (failure failures)
    (message "write-boundary: %s" failure))
  (if failures
      (progn
        (message "write-boundary: %d failure(s)" (length failures))
        (kill-emacs 1))
    (message "write-boundary: the boundary holds")
    (kill-emacs 0)))

;;; check-a-write-of-unbalanced-elisp-never-reaches-the-disk.el ends here.

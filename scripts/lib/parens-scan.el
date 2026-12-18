;;; parens-scan.el --- the batch scan of paren balance for scripts/dev parens -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The inner loop of the paren balance.  The file list arrives in
;; YEAH_PARENS_FILES, one path per line; the walk visits every file,
;; runs check-parens in its buffer, and answers the file, the line and
;; the column of the first imbalance -- with the position of the open
;; paren that was never closed, when that is the shape.  The verdict is
;; the exit code: 0 balanced, 1 unbalanced.  The gate stays
;; byte-compile-all; this scan is the loop an agent runs while it edits,
;; so an unbalanced write costs a fraction of a second and names its
;; place instead of being discovered by the gate.

;;; Code:

(let* ((files (split-string (or (getenv "YEAH_PARENS_FILES") "") "\n" t))
       (bad 0))
  (dolist (f files)
    (let ((buf (find-file-noselect f))
          failure)
      (with-current-buffer buf
        (emacs-lisp-mode)
        (condition-case err
            (save-excursion
              (goto-char (point-min))
              (check-parens))
          (error
           (let* ((opener (nth 1 (syntax-ppss (point-max))))
                  (where (if opener opener (point)))
                  (where-line (progn (goto-char where) (line-number-at-pos)))
                  (where-col (progn (goto-char where) (1+ (current-column)))))
             (setq failure
                   (format "%s:%d:%d: %s%s"
                           f where-line where-col
                           (error-message-string err)
                           (if opener
                               (format
                                " (an unclosed paren opened at %d:%d)"
                                (progn (goto-char opener) (line-number-at-pos))
                                (progn (goto-char opener) (1+ (current-column))))
                             ""))))))
        (if failure
            (progn
              (message "parens: FAIL %s" failure)
              (setq bad (1+ bad)))
          (message "parens: ok %s" f))
        (kill-buffer buf))))
  (message "parens: %d file(s) checked, %d unbalanced" (length files) bad)
  (kill-emacs (if (> bad 0) 1 0)))

;;; parens-scan.el ends here.

;;; check-the-debrief-keeps-the-eyes-bounded.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The debrief exists to explain a freeze, not to cause one: the
;; *Messages* tail is cut at its cap, and the whole human report is
;; cut at its own.  A huge evening must not freeze the reader of
;; its own report.

;; Control: the sed that raises the messages cap
;;   sed -i 's/2048  "Maximum characters/999999  "Maximum characters/' lib/yeah-debrief.el
;; turns this check red.

;;; Code:

(require 'cl-lib)
(require 'yeah-debrief)

(let* ((home (make-temp-file "yeah-debrief-bound" t))
       (default-directory (file-name-as-directory home))
       (yeah-data-home home)
       (yeah-debug-directory (expand-file-name "debug" home))
       (filler (apply #'concat (make-list 5000 "ab ")))
       (failures nil)
       (tail nil)
       (report nil))
  (with-current-buffer (get-buffer-create "*Messages*")
    (let ((inhibit-read-only t))
      (erase-buffer)
      (insert filler)))
  (unwind-protect
      (progn
        (setq tail (yeah-debrief--messages-tail))
        (unless (<= (length tail) 3000)
          (push (format "the *Messages* tail is %d, past 3000"
                        (length tail))
                failures))
        (setq report (yeah-debrief-text))
        (unless (<= (length report) 20000)
          (push (format "the human report is %d, past 20000"
                        (length report))
                failures))
        (unless (string-match-p "ab " report)
          (push "the *Messages* tail did not reach the report" failures)))
    (with-current-buffer "*Messages*"
      (let ((inhibit-read-only t))
        (erase-buffer))))
  (dolist (failure failures)
    (message "debrief-bound: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-debrief-keeps-the-eyes-bounded.el ends here

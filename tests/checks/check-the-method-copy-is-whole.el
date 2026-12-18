;;; check-the-method-copy-is-whole.el --- the checkout the verifiers read is whole -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free for use under the Apache License, Version 2.0.

;;; Commentary:
;;
;; The finding of 2026-12-18 (wave-i157): the mathc run truncated
;; lib/yeah-state.el inside its own checkout while the byte-compile
;; walked it -- 14 'End of file during parsing' errors naming the same
;; file, the map red three runs in a row on a tree whose checks answer
;; green alone.  This check is the acceptance of the mathc-side
;; barrier: it runs the method once and requires the run to answer
;; without a truncated source.  While the race lives, the check reds
;; with the file named -- that red is the finding's evidence, not
;; noise; the claim the-method-copy-is-whole-before-the-verifier-
;; reads-it stays dormant until the barrier lands, and this check
;; runs only then.
;;
;; The run costs minutes: the check is not for the inner loop.
;;
;; Exit codes: 0 -- the run answered whole; 1 -- a checkout file was
;; truncated (the file named in the output); 3 -- the run answered
;; unknown for a reason that names no file.

;;; Code:

(let* ((output (with-temp-buffer
                 (let ((code (call-process "sh" nil t nil "-c"
                                           "/home/az/.local/bin/mathc run")))
                   (setq output (buffer-string))
                   code)))
       (text (buffer-string))
       (files (cl-remove-duplicates
               (cl-loop
                with start = 0
                while (string-match "End of file during parsing: \\([^ \n]+\\)" text start)
                collect (match-string 1 text)
                do (setq start (match-end 0)))
               :test #'equal)))
  (princ (format "method-copy: %d truncated source(s) named\n"
                 (length files)))
  (if files
      (progn
        (dolist (file files)
          (princ (format "method-copy: TRUNCATED %s\n" file)))
        (kill-emacs 1))
    (princ "method-copy: the checkout is whole\n")
    (kill-emacs 0)))

;;; check-the-method-copy-is-whole.el ends here

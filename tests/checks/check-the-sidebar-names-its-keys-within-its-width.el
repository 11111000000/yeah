;;; check-the-sidebar-names-its-keys-within-its-width.el --- sidebar hints -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The audit of 2026-12-13 found the sidebar header truncated by its
;; own window: at the default width of 34 columns the hint read
;; "RET open · g refres" and the word of `q' was gone.  This check
;; holds the header to the width it lives in: the compact hint fits
;; the default sidebar width, names every key it promises (RET, g, q)
;; and keeps the full reading in its tooltip.
;;
;; The verdict is decided by construction: the control of the claim
;; widens the hint back to the long form, and the check then fails by
;; its own assertion, because the header no longer fits.
;;
;; Exit codes: 0 -- the hints fit and name the keys; 1 -- they do not.

;;; Code:

(require 'cl-lib)
(require 'yeah-sidebar)

(defvar yeah-check--failures nil
  "The failures this check found.")

(let* ((default-width (default-value 'yeah-sidebar-window-width))
       (buffer (yeah-sidebar--buffer (make-temp-file "yeah-sidebar-check" t))))
  (unwind-protect
      (with-current-buffer buffer
        (let* ((parts (mapcar (lambda (part)
                                (if (stringp part) part ""))
                              header-line-format))
               (text (string-join parts ""))
               (width (string-width text)))
          (unless (<= width default-width)
            (push (format "the sidebar header is %d columns wide, the window is %d"
                          width default-width)
                  yeah-check--failures))
          (dolist (key (list "RET" "g" "q"))
            (unless (string-match-p (regexp-quote key) text)
              (push (format "the sidebar header lost its %s key" key)
                    yeah-check--failures)))
          (let ((hint (seq-find (lambda (part)
                                  (and (stringp part)
                                       (string-match-p "RET" part)))
                                header-line-format)))
            (unless (and hint (get-text-property 0 'help-echo hint))
              (push "the compact hint carries no tooltip with the full reading"
                    yeah-check--failures)))))
    (kill-buffer buffer)))

(dolist (failure yeah-check--failures)
  (message "sidebar-hints: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (kill-emacs 0))

;;; check-the-sidebar-names-its-keys-within-its-width.el ends here

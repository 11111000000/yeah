;;; yeah-platform.el --- platform knowledge tools -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; Tools that answer from the running Emacs itself, so the model does not
;; guess what the platform knows: the clock, exact arithmetic through Calc,
;; and the Info manuals.  The live pilots measured the failures these tools
;; close: a model computed a sum through `bash', whose arithmetic overflows
;; at 64 bits, and a model that guesses dates guesses them wrong.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'yeah-result)

(declare-function calc-eval "calc" (str &optional sep &rest args))
(declare-function Info-mode "info" ())
(declare-function Info-find-node "info" (filename nodename &optional no-going-back))

(defconst yeah-platform--calc-input-limit 2000
  "The maximum length of one Calc expression, in characters.")

(defun yeah-platform-now ()
  "Return the current time in UTC and in the local time zone."
  (let ((utc (format-time-string "%Y-%m-%dT%H:%M:%SZ" nil t))
        (local (format-time-string "%Y-%m-%dT%H:%M:%S%:z")))
    (yeah-result-ok
     (format "%s (UTC); local: %s" utc local)
     (list :utc utc :local local))))

(defun yeah-platform-calc (expression)
  "Evaluate the Calc algebraic EXPRESSION and return the exact result.
The language is Calc's, not Elisp; nothing is evaluated as code.  The input
is bounded, and a malformed expression is refused, not guessed at."
  (condition-case err
      (progn
        (unless (stringp expression)
          (signal 'user-error
                  (list (format "yeah-platform-calc: expression must be a string, got %S"
                                (type-of expression)))))
        (when (> (length expression) yeah-platform--calc-input-limit)
          (signal 'user-error
                  (list (format "yeah-platform-calc: expression exceeds %d characters"
                                yeah-platform--calc-input-limit))))
        (require 'calc)
        ;; Calc reports a broken expression by returning an error list of
        ;; the shape (CODE MESSAGE) instead of signalling; a string is a
        ;; value, and a symbolic formula is an honest value as well.
        (let ((value (calc-eval expression)))
          (cond
           ((and (stringp value) (not (string-empty-p value)))
            (yeah-result-ok value (list :expression expression)))
           ((and (consp value) (stringp (nth 1 value)))
            (yeah-result-error
             (format "calc refused the expression: %s" (nth 1 value))
             (list :expression expression :calc-error (nth 0 value))))
           (t
            (yeah-result-error
             (format "calc returned no value for: %s" expression))))))
    (error (yeah-result-error (error-message-string err)))))

(defun yeah-platform--parse-node (node)
  "Split NODE into (MANUAL NAME).
NODE is \"(elisp)Cons Cells\" or a bare node name, which defaults to the
Elisp manual."
  (let ((manual "elisp")
        (name (string-trim node)))
    (when (string-prefix-p "(" name)
      (let ((close (string-match ")" name)))
        (when close
          (setq manual (substring name 1 close)
                name (string-trim (substring name (1+ close)))))))
    (list manual (if (string-empty-p name) "Top" name))))

(defun yeah-platform-manual (node)
  "Return the text of the Info NODE without evaluating anything.
NODE is like \"(elisp)Cons Cells\" or \"(emacs)Buffers\"; a bare node name
defaults to the Elisp manual.  A missing manual or node is an honest error,
never a guess."
  (condition-case err
      (progn
        (unless (stringp node)
          (signal 'user-error
                  (list (format "yeah-platform-manual: node must be a string, got %S"
                                (type-of node)))))
        (let* ((parsed (yeah-platform--parse-node node))
               (manual (nth 0 parsed))
               (name (nth 1 parsed))
               (buffer (get-buffer-create " *yeah-platform-manual*")))
          (unwind-protect
              (with-current-buffer buffer
                (Info-mode)
                ;; Info narrows the buffer to the node it found: the region
                ;; between point-min and point-max is the node, and nothing
                ;; else in the manual file is returned.
                (Info-find-node manual name)
                (yeah-result-from-output
                 (buffer-substring-no-properties (point-min) (point-max))
                 nil
                 (list :manual manual :node name)))
            (kill-buffer buffer))))
    (error (yeah-result-error (error-message-string err)))))

(defun yeah-platform-tools ()
  "Return the platform knowledge tool specifications, in stable order."
  (list
   (list :name "now"
         :description
         "Return the current date and time in UTC and in the local time zone. Use it whenever the task depends on today's date, on a deadline or on a duration; do not guess the date."
         :input nil
         :kind "read"
         :risk "read"
         :handler #'yeah-platform-now)
   (list :name "calc"
         :description
         "Evaluate an exact arithmetic expression with Emacs Calc: arbitrary-precision integers, fractions, powers and functions, for example 2^100 or 1/3 + 1/6. Prefer it to shell arithmetic, which overflows at 64 bits. The expression is Calc algebraic syntax, not Elisp; nothing runs as code."
         :input (list (list :name "expression" :type 'string))
         :kind "read"
         :risk "read"
         :handler #'yeah-platform-calc)
   (list :name "manual"
         :description
         "Read a node of an Emacs Info manual without evaluating anything. node is like \"(elisp)Cons Cells\", \"(emacs)Buffers\" or a bare node name, which defaults to the Elisp manual. Use it to check the real behaviour of an Emacs API instead of trusting memory."
         :input (list (list :name "node" :type 'string))
         :kind "read"
         :risk "read"
         :handler #'yeah-platform-manual)))

(provide 'yeah-platform)
;;; yeah-platform.el ends here

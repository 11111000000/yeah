;;; yeah-eval.el --- the evaluation of the living Emacs -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The evaluation of the living Emacs is the meta-capability: code
;; that runs here can do everything the person's Emacs can do -- read
;; the files, the network, the configuration and the key of the API
;; that lives in it.  The kernel keeps it behind its own explicit
;; grant: a wildcard rule -- the allow-everything of the auto profile
;; or of a generous person -- never opens it, and only a rule that
;; names the action exactly does (`yeah-perm-effect' holds the
;; carve-out, and every road of the decision asks through it).  The
;; grant the person gave is visible in the ledger (`yeah-grants-ui')
;; and the mode line counts it; the retract takes it back.
;;
;; The handler evaluates the forms of CODE in order and answers with
;; the printed value of the last one, bounded like the output of every
;; tool.  An error is a failed tool, not a crash: the answer names the
;; error, and the person's Emacs keeps living.

;;; Code:

(require 'cl-lib)

;; `read-eval' is special: the reader of the code binds it to nil, and a
;; binding of a lexical file is no binding of a special variable unless
;; the file says so (`yeah-emacs' says it the same way).
(defvar read-eval)

(defconst yeah-eval--result-limit 32768
  "The bound of the printed value the handler answers with.
The same bound the output of every tool carries.")

(defun yeah-eval (code)
  "Evaluate the forms of CODE in the living Emacs.
CODE is one or many Elisp forms: the forms read in order and evaluate
in order, and the answer carries the printed value of the last one,
bounded by `yeah-eval--result-limit' while it prints
\(`yeah-eval--print').  An error of the code is a failed tool: the
refusal names the error, and the Emacs keeps living.  Whatever the last
value is -- a symbol, nil, a circle -- the answer is that value: the
first version told \"no forms\" of the symbol it used as its own
marker.

This tool runs with the risk \"execute\" in the Emacs of the person,
and it opens only behind its own explicit grant -- the road is
`yeah-perm-effect', and the ledger (`yeah-grants-ui') takes the grant
back.

There is no bound of time here: code that loops forever loops in the
Emacs of the person, and no timer of this tool stops it.  The child
Emacs (`eval-child') is the road for code that may hang."
  (unless (stringp code)
    (signal 'user-error
            (list (format "yeah-eval: CODE must be a string, got %S"
                          (type-of code)))))
  (let ((read-eval nil)
        (read-any nil)
        (last-value nil))
    (condition-case err
        (with-temp-buffer
          (insert code)
          (goto-char (point-min))
          (while (progn (skip-chars-forward " \t\r\n") (not (eobp)))
            (setq last-value (eval (read (current-buffer)) t)
                  read-any t)))
      (end-of-file
       (signal 'user-error
               (list "yeah-eval: CODE does not read: the form is not closed")))
      (error
       (signal 'user-error
               (list (format "yeah-eval: %s: %s"
                             (car err) (error-message-string err))))))
    (if read-any
        (yeah-eval--print last-value)
      "(no forms: CODE held none)")))

(defun yeah-eval--print (value)
  "Return VALUE printed, and stop at the limit while printing.
The printer writes into a sink that counts its characters and stops
at `yeah-eval--result-limit': a value that prints longer is cut there,
and the answer says so.  The first version printed the whole value
into a string and cut the string after -- a list of a hundred
thousand elements was built in the memory of the person's Emacs only
to be thrown away (measured on 2026-12-24: 302076 characters of
strings for a list whose answer is a thousand); a circle it answered
with a lie -- (1 2 1 2 . #2) for a circle of two -- and a value nested
deep it failed with the raw \"Apparently circular structure being
printed\" of the printer.

The print runs with `print-circle': a circular structure prints with
its labels and ends.  The circle costs one walk of the whole value
before the first character (measured on 2026-12-24, Emacs 30.2: a
list of two million numbers takes about 630 ms with the walk and
0.3 ms without), so the cut bounds the string the Emacs builds and
never the time of the walk.  A print cut in the middle leaves the
printer whole: the next value prints with its labels too."
  (let ((count 0)
        (chars nil)
        (sink nil))
    (setq sink
          (lambda (chunk &rest _)
            ;; the stream is handed one character at a time (Emacs
            ;; 30.2), and a newer Emacs may hand a run of them
            (dolist (char (if (characterp chunk) (list chunk) chunk))
              (when (> (cl-incf count) yeah-eval--result-limit)
                (throw 'yeah-eval--enough t))
              (push char chars))))
    (let ((cut (catch 'yeah-eval--enough
                 (let ((print-circle t)) (prin1 value sink))
                 nil)))
      (concat (concat (nreverse chars))
              (when cut
                (format "\n[truncated: the value prints longer than %d characters]"
                        yeah-eval--result-limit))))))

(defun yeah-eval-tools ()
  "Return the specification of the evaluation of the living Emacs."
  (list
   (list :name "eval"
         :description "Evaluate Elisp code in this live Emacs and answer with the printed value of the last form. The evaluation runs with the person's whole Emacs in reach -- their files, their network, their configuration -- so it is the strongest tool you have and the purpose-built tools (read, edit, grep, git, the buffers) cover everything they cover: use the evaluation for what no tool covers. It opens only behind its own explicit grant: the person is asked once, the grant stands until the ledger takes it back, and no wildcard rule opens it."
         :input (list (list :name "code" :type 'string))
         :kind "execute"
         :risk "execute"
         :resource "elisp"
         :handler #'yeah-eval)))

(provide 'yeah-eval)
;;; yeah-eval.el ends here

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

(defconst yeah-eval--result-limit 32768
  "The bound of the printed value the handler answers with.
The same bound the output of every tool carries.")

(defun yeah-eval (code)
  "Evaluate the forms of CODE in the living Emacs.
CODE is one or many Elisp forms: the forms read in order and evaluate
in order, and the answer carries the printed value of the last one,
bounded by `yeah-eval--result-limit'.  An error of the code is a
failed tool: the refusal names the error, and the Emacs keeps living.
This tool runs with the risk \"execute\" in the Emacs of the person,
and it opens only behind its own explicit grant -- the road is
`yeah-perm-effect', and the ledger (`yeah-grants-ui') takes the grant
back."
  (unless (stringp code)
    (signal 'user-error
            (list (format "yeah-eval: CODE must be a string, got %S"
                          (type-of code)))))
  (let ((read-eval nil)
        (last-value 'yeah-eval--no-forms))
    (condition-case err
        (with-temp-buffer
          (insert code)
          (goto-char (point-min))
          (while (progn (skip-chars-forward " \t\r\n") (not (eobp)))
            (setq last-value (eval (read (current-buffer)) t))))
      (end-of-file
       (signal 'user-error
               (list (format "yeah-eval: CODE does not read: the form is not closed"))))
      (error
       (signal 'user-error
               (list (format "yeah-eval: %s: %s"
                             (car err) (error-message-string err))))))
    (let ((printed (if (eq last-value 'yeah-eval--no-forms)
                       "(no forms: CODE held none)"
                     (prin1-to-string last-value))))
      (if (> (length printed) yeah-eval--result-limit)
          (format "%s\n[truncated: %d > %d characters]"
                  (substring printed 0 yeah-eval--result-limit)
                  (length printed) yeah-eval--result-limit)
        printed))))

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

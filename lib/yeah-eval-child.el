;;; yeah-eval-child.el --- the evaluation in a child Emacs -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The evaluation of Elisp in a child Emacs is the standing road: the
;; person asked for it to be always possible, and the child is why it
;; can be.  The child Emacs (`the same binary, --batch') takes the
;; code, answers on its stdout and dies -- a crash of the code is a
;; crash of the child, a hang of the code is bounded by the timeout,
;; and the parent keeps living.  The boundary stays honest: the child
;; runs with the account of the person, so it is isolation from the
;; crash and from the hang, not isolation from the account -- this
;; module is not a sandbox, and the analysis of a real process
;; boundary is the wave that waits for the review of the owner
;; (docs/PLAN.md #13).
;;
;; The permission road is the ordinary road of the kernel: the first
;; call asks, a standing grant covers the next, and the journal
;; records both.  The resource is its own (`elisp-child'), so a grant
;; of the living evaluation does not open the child, and a grant of
;; the child does not open the living Emacs.

;;; Code:

(require 'cl-lib)

(defconst yeah-eval-child--result-limit 32768
  "The bound of the output the tool answers with.")

(defcustom yeah-eval-child-timeout 120
  "Seconds a child evaluation may run before it is stopped.
The refusal names the timeout: unknown is never pass."
  :type 'integer
  :group 'yeah)

(defun yeah-eval-child (code &optional timeout)
  "Evaluate CODE in a child Emacs and answer with its output.
CODE runs in `emacs -Q --batch' -- the same binary that carries this
kernel, no user configuration, no init file.  TIMEOUT bounds the
child: a child that runs over it is stopped and the tool refuses by
name.  The answer carries the output of the child (stdout and stderr,
bounded) and its exit status."
  (unless (stringp code)
    (signal 'user-error
            (list (format "yeah-eval-child: CODE must be a string, got %S"
                          (type-of code)))))
  (unless (or (null timeout) (and (integerp timeout) (> timeout 0)))
    (signal 'user-error
            (list (format "yeah-eval-child: TIMEOUT must be a positive integer, got %S"
                          (type-of timeout)))))
  (let* ((seconds (or timeout yeah-eval-child-timeout))
         (binary (expand-file-name invocation-name invocation-directory))
         (buffer (generate-new-buffer " *yeah-eval-child*"))
         (err-buffer (generate-new-buffer " *yeah-eval-child-err*"))
         (process nil)
         (done nil)
         (deadline (+ (float-time) seconds))
         (answer nil))
    (unwind-protect
        (progn
          (setq process
                (make-process
                 :name "yeah-eval-child"
                 :buffer buffer
                 :command (list binary "-Q" "--batch" "--eval" code)
                 :connection-type 'pipe
                 :stderr err-buffer
                 :noquery t
                 :sentinel (lambda (_process _event) (setq done t))))
          (while (and (not done) (< (float-time) deadline))
            (accept-process-output process 0.2))
          (cond
           ((process-live-p process)
            (delete-process process)
            (signal 'user-error
                    (list (format "yeah-eval-child: the child did not answer within %d seconds: unknown is never pass"
                                  seconds))))
           (t
            (let* ((raw (with-current-buffer buffer (buffer-string)))
                   (err (with-current-buffer err-buffer (buffer-string)))
                   (output (if (> (length raw) yeah-eval-child--result-limit)
                               (concat
                                (substring raw 0 yeah-eval-child--result-limit)
                                (format "\n[truncated: %d > %d characters]"
                                        (length raw)
                                        yeah-eval-child--result-limit))
                             raw))
                   (status (process-exit-status process)))
              (setq answer
                    (format "%s%s\nexit: %d"
                            (if (string-empty-p output)
                                "(no output)"
                              output)
                            (if (string-empty-p err)
                                ""
                              (concat "\nstderr: " err))
                            status))))))
      (when (and process (process-live-p process))
        (delete-process process))
      (when (buffer-live-p buffer)
        (kill-buffer buffer))
      (when (buffer-live-p err-buffer)
        (kill-buffer err-buffer)))
    answer))

(defun yeah-eval-child-tools ()
  "Return the specification of the evaluation in a child Emacs."
  (list
   (list :name "eval-child"
         :description "Evaluate Elisp code in a child Emacs (the same binary, batch mode, no init) and answer with its output and exit status. The child protects this Emacs: a crash of the code is a crash of the child, a hang is bounded by the timeout, and the agent keeps living. The child runs with the account of the person -- it is not a security sandbox. The ordinary permission road covers it: the first call asks, a standing grant covers the next, the journal records both. Use it for experiments that may crash or hang, and for Elisp that needs a bare Emacs."
         :input (list (list :name "code" :type 'string)
                      (list :name "timeout" :type 'integer :duration t
                            :optional t))
         :kind "execute"
         :risk "execute"
         :resource "elisp-child"
         :handler #'yeah-eval-child)))

(provide 'yeah-eval-child)
;;; yeah-eval-child.el ends here

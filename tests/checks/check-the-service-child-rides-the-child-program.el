;;; check-the-service-child-rides-the-child-program.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The service child must start through the same program every other
;; child of the kernel uses (`yeah-child-program'): on the port of
;; Android that is the launcher the package ships, and /proc/self/exe
;; there names a libemacs the OS cannot exec alone.  The phone of
;; 2026-12-29 answered "no service on socket" exactly because the
;; service tried /proc/self/exe and the child died before binding it.
;; This check binds the configured program to a name no PATH carries
;; and asserts the resolution falls on the child program.
;;
;; Exit codes: 0 -- the resolution rides the child program; 1 -- not.

;;; Code:

(require 'yeah-service)

(let* ((failures nil)
       (process-environment
        (cl-remove-if (lambda (entry)
                        (string-prefix-p "EMACS=" entry))
                      process-environment)))
  (let ((yeah-service-emacs "definitely-not-an-emacs-binary"))
    (let ((program (yeah-service--emacs-program)))
      (unless (equal program (yeah-child-program))
        (push (format "the service program is %S, not the child program %S"
                      program (yeah-child-program))
              failures))
      (unless (file-executable-p program)
        (push (format "the service program %S is not executable" program)
              failures))))
  (dolist (failure failures)
    (message "service-child-program: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-the-service-child-rides-the-child-program.el ends here

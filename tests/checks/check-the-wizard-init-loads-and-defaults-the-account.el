;;; check-the-wizard-init-loads-and-defaults-the-account.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The service init of the wizard (wave i196): the file the wizard
;; writes loads in a clean Emacs, registers the provider, builds the
;; routes of its accounts through the contract, and defaults the model
;; of a session to the account the wizard named.  The fakes stand at
;; the seam the contract names -- the constructors of gptel -- which is
;; the same seam the live service fills with the real gptel.
;;
;; Control: the sed that drops the default from the generator turns
;; this check red -- the init loads and routes, and the default is
;; gone, and the failure names the road.

;;; Code:

(let* ((lib (directory-file-name
             (file-name-directory (locate-library "yeah-configure"))))
       (repo (expand-file-name ".." lib))
       (inner (expand-file-name "tests/support/yeah-configure-inner.el" repo))
       (dir (make-temp-file "yeah-configure-init-check" t))
       (out (make-temp-file "yeah-configure-init-check-out"))
       (process-environment
        (cons (concat "YEAH_CONFIGURE_SCENARIO=init")
              (cons (concat "YEAH_CONFIGURE_DIR=" dir) process-environment)))
       (status (call-process
                (concat invocation-directory invocation-name)
                nil (list out out) nil
                "-Q" "--batch" "-L" lib "-l" inner))
       (answer (with-temp-buffer
                 (insert-file-contents out)
                 (buffer-string))))
  (unless (and (zerop status) (string-match-p "PASS init" answer))
    (message "wizard-init: the generated init did not load and default (exit %s)" status)
    (message "%s" answer)
    (kill-emacs 1))
  (message "wizard-init: the init loads, the routes land, the default is the account the wizard named")
  (delete-directory dir t)
  (delete-file out)
  (kill-emacs 0))

;;; check-the-wizard-init-loads-and-defaults-the-account.el ends here

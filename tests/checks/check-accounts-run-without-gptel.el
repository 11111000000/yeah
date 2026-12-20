;;; check-accounts-run-without-gptel.el --- accounts run with no gptel in sight -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The neutrality of the accounts layer (wave i194): in a clean Emacs
;; whose load path holds the lib of this repository and nothing else --
;; no gptel, no transport -- the module requires, the generated
;; accounts.el loads, the routes of the keyed account land in
;; `yeah-model-backends', the keyless account is skipped, the keys file
;; lands owner-only, and the generated code names no secret and no
;; gptel.  The provider of the transport is a fake: backends are plain
;; lists, the probe answers.
;;
;; Control: a gptel require injected into lib/yeah-accounts.el turns
;; this check red -- the clean Emacs cannot load the module, and the
;; failure names the road.

;;; Code:

(let* ((lib (directory-file-name
             (file-name-directory (locate-library "yeah-accounts"))))
       (repo (expand-file-name ".." lib))
       (inner (expand-file-name "tests/support/yeah-accounts-inner.el" repo))
       (dir (make-temp-file "yeah-accounts-check" t))
       (out (make-temp-file "yeah-accounts-check-out"))
       (process-environment
        (cons (concat "YEAH_ACCOUNTS_SCENARIO=full")
              (cons (concat "YEAH_ACCOUNTS_DIR=" dir) process-environment)))
       (status (call-process
                (concat invocation-directory invocation-name)
                nil (list out out) nil
                "-Q" "--batch" "-L" lib "-l" inner))
       (answer (with-temp-buffer
                 (insert-file-contents out)
                 (buffer-string))))
  (unless (and (zerop status) (string-match-p "PASS full" answer))
    (message "accounts-without-gptel: the clean Emacs did not hold (exit %s)" status)
    (message "%s" answer)
    (kill-emacs 1))
  (message "accounts-without-gptel: the layer runs, loads and routes with no gptel on the path")
  (delete-directory dir t)
  (delete-file out)
  (kill-emacs 0))

;;; check-accounts-run-without-gptel.el ends here

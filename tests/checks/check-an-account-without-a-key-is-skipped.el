;;; check-an-account-without-a-key-is-skipped.el --- no key, no route -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The honesty of the accounts layer (wave i194): a client is never
;; offered what the transport cannot run, so an account whose key is
;; absent -- gone from the environment and from the keys file, or
;; present but empty -- builds no routes.  The scenario runs in the
;; same clean gptel-less Emacs the neutrality check uses.
;;
;; Control: the sed that replaces the keyless guard of
;; lib/yeah-accounts.el -- "(when (and key (not (string-empty-p
;; key)))" -- with "(when t" turns this check red: the guard is gone,
;; the hollow account builds its route, and the counts the scenario
;; reads are wrong (four routes where three belong, four where only the
;; explicit local account belongs).

;;; Code:

(let* ((lib (directory-file-name
             (file-name-directory (locate-library "yeah-accounts"))))
       (repo (expand-file-name ".." lib))
       (inner (expand-file-name "tests/support/yeah-accounts-inner.el" repo))
       (dir (make-temp-file "yeah-accounts-keyless" t))
       (out (make-temp-file "yeah-accounts-keyless-out"))
       (process-environment
        (cons "YEAH_ACCOUNTS_SCENARIO=keyless"
              (cons (concat "YEAH_ACCOUNTS_DIR=" dir) process-environment)))
       (status (call-process
                (concat invocation-directory invocation-name)
                nil (list out out) nil
                "-Q" "--batch" "-L" lib "-l" inner))
       (answer (with-temp-buffer
                 (insert-file-contents out)
                 (buffer-string))))
  (unless (and (zerop status) (string-match-p "PASS keyless" answer))
    (message "keyless-skip: the keyless account was not skipped honestly (exit %s)" status)
    (message "%s" answer)
    (kill-emacs 1))
  (message "keyless-skip: the keyless account built no route, the keyed one did")
  (delete-directory dir t)
  (delete-file out)
  (kill-emacs 0))

;;; check-an-account-without-a-key-is-skipped.el ends here

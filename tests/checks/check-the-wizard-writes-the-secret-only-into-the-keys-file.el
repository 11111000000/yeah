;;; check-the-wizard-writes-the-secret-only-into-the-keys-file.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The secret of the wizard (wave i196): the apply core writes the key
;; only into the keys file of mode 0600 -- the accounts code and the
;; service init name no secret, the keys file names the key by its
;; environment name, and the specs read back as the wizard wrote them.
;; An update with an empty key keeps the stored one and replaces the
;; account without duplicating it.
;;
;; Control: the sed that writes no keys at all turns this check red --
;; the keys file loses the secret, and the failure names the road.

;;; Code:

(let* ((lib (directory-file-name
             (file-name-directory (locate-library "yeah-configure"))))
       (repo (expand-file-name ".." lib))
       (inner (expand-file-name "tests/support/yeah-configure-inner.el" repo))
       (dir (make-temp-file "yeah-configure-check" t))
       (out (make-temp-file "yeah-configure-check-out"))
       (process-environment
        (cons (concat "YEAH_CONFIGURE_SCENARIO=secret")
              (cons (concat "YEAH_CONFIGURE_DIR=" dir) process-environment)))
       (status (call-process
                (concat invocation-directory invocation-name)
                nil (list out out) nil
                "-Q" "--batch" "-L" lib "-l" inner))
       (answer (with-temp-buffer
                 (insert-file-contents out)
                 (buffer-string))))
  (unless (and (zerop status) (string-match-p "PASS secret" answer))
    (message "wizard-secret: the keys file did not keep the only copy (exit %s)" status)
    (message "%s" answer)
    (kill-emacs 1))
  (message "wizard-secret: the key lives in the keys file alone, mode 0600, and the code names no secret")
  (delete-directory dir t)
  (delete-file out)
  (kill-emacs 0))

;;; check-the-wizard-writes-the-secret-only-into-the-keys-file.el ends here

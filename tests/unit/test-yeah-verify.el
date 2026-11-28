;;; test-yeah-verify.el --- ERT tests for yeah-verify -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; Tests for `lib/yeah-verify.el'.  The layers are checked here on the
;; text they read, and the canary of the wave checks the same layers on
;; the result of the edit that the model reads.

;;; Code:

(require 'ert)
(require 'yeah-verify)

(defun yeah-verify-test--buffer (text)
  "Return a buffer that holds TEXT."
  (let ((buffer (generate-new-buffer " *yeah-verify test*")))
    (with-current-buffer buffer
      (insert text))
    buffer))

(defun yeah-verify-test--layer (verification layer)
  "Return the plist of LAYER in VERIFICATION, or nil."
  (cl-find-if (lambda (entry) (equal (plist-get entry :layer) layer))
              (plist-get verification :layers)))

(ert-deftest yeah-verify-elisp-readable-file-is-verified ()
  (let* ((buffer (yeah-verify-test--buffer "(defun add (a b)\n  (+ a b))\n"))
         (verification (yeah-verify-buffer buffer "/tmp/add.el")))
    (unwind-protect
        (progn
          (should (eq 'partial (plist-get verification :status)))
          (should (equal "syntax"
                         (plist-get (yeah-verify-test--layer verification "syntax")
                                    :layer)))
          (should (eq 'verified
                      (plist-get (yeah-verify-test--layer verification "syntax")
                                 :status)))
          (should (member "syntax"
                          (mapcar (lambda (entry) (plist-get entry :layer))
                                  (plist-get verification :verified)))))
      (kill-buffer buffer))))

(ert-deftest yeah-verify-elisp-broken-file-is-not-verified ()
  (let* ((buffer (yeah-verify-test--buffer "(defun add (a b)\n  (+ a b)\n"))
         (verification (yeah-verify-buffer buffer "/tmp/add.el")))
    (unwind-protect
        (progn
          (should (eq 'failed (plist-get verification :status)))
          (should (eq 'failed
                      (plist-get (yeah-verify-test--layer verification "syntax")
                                 :status)))
          (should (plist-get verification :diagnostics))
          (should-not (member "syntax"
                              (mapcar (lambda (entry) (plist-get entry :layer))
                                      (plist-get verification :verified)))))
      (kill-buffer buffer))))

(ert-deftest yeah-verify-elisp-comment-at-the-end-is-readable ()
  (let* ((buffer (yeah-verify-test--buffer "(defun add (a b) 1)\n;; the end\n"))
         (verification (yeah-verify-buffer buffer "/tmp/add.el")))
    (unwind-protect
        (progn
          (should (eq 'verified
                      (plist-get (yeah-verify-test--layer verification "syntax")
                                 :status))))
      (kill-buffer buffer))))

(ert-deftest yeah-verify-elisp-eval-form-is-refused ()
  (let* ((buffer (yeah-verify-test--buffer "#.(message \"boom\")\n"))
         (verification (yeah-verify-buffer buffer "/tmp/add.el")))
    (unwind-protect
        (progn
          (should (eq 'failed (plist-get verification :status)))
          (should (string-match-p "does not evaluate"
                                  (car (plist-get verification :diagnostics)))))
      (kill-buffer buffer))))

(ert-deftest yeah-verify-unknown-language-is-not-verified ()
  (let* ((buffer (yeah-verify-test--buffer "the sum of two numbers\n"))
         (verification (yeah-verify-buffer buffer "/tmp/notes.yeahcheck")))
    (unwind-protect
        (progn
          (should (eq 'unverified (plist-get verification :status)))
          (should (string-match-p "not known to the harness"
                                  (plist-get (yeah-verify-test--layer verification "syntax")
                                             :detail))))
      (kill-buffer buffer))))

(ert-deftest yeah-verify-language-without-a-grammar-says-why ()
  (let* ((buffer (yeah-verify-test--buffer "def add(a, b):\n    return a + b\n"))
         (verification (yeah-verify-buffer buffer "/tmp/add.py"))
         (layer (yeah-verify-test--layer verification "syntax")))
    (unwind-protect
        (progn
          ;; The layer either ran or it did not, and a layer that did not
          ;; run says why.
          (should (memq (plist-get layer :status) '(verified failed skipped)))
          (unless (eq 'verified (plist-get layer :status))
            (should (plist-get layer :detail))))
      (kill-buffer buffer))))

(ert-deftest yeah-verify-flymake-is-skipped-without-flymake ()
  (let* ((buffer (yeah-verify-test--buffer "(defun add (a b) 1)\n"))
         (verification (yeah-verify-buffer buffer "/tmp/add.el")))
    (unwind-protect
        (progn
          (should (eq 'skipped
                      (plist-get (yeah-verify-test--layer verification "flymake")
                                 :status)))
          (should (string-match-p "flymake"
                                  (plist-get (yeah-verify-test--layer verification "flymake")
                                             :detail))))
      (kill-buffer buffer))))

(ert-deftest yeah-verify-large-text-is-not-verified ()
  (let* ((yeah-verify-max-bytes 16)
         (buffer (yeah-verify-test--buffer "(defun add (a b) 1)\n"))
         (verification (yeah-verify-buffer buffer "/tmp/add.el")))
    (unwind-protect
        (progn
          (should (eq 'unverified (plist-get verification :status)))
          (should (string-match-p "the limit of the verification"
                                  (plist-get (car (plist-get verification :not-verified))
                                             :reason))))
      (kill-buffer buffer))))

(ert-deftest yeah-verify-report-names-both-lines ()
  (let* ((buffer (yeah-verify-test--buffer "(defun add (a b) 1)\n"))
         (verification (yeah-verify-buffer buffer "/tmp/add.el"))
         (report (yeah-verify-report verification)))
    (unwind-protect
        (progn
          (should (string-match-p "\\`Verified: " report))
          (should (string-match-p "\nNot verified: " report))
          (should (string-match-p "syntax" report))
          (should (string-match-p "flymake" report)))
      (kill-buffer buffer))))

;;; test-yeah-verify.el ends here

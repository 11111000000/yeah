;;; test-yeah-service-hygiene.el --- the start form of the service child -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;; A service child is a fresh Emacs: it loads the init of the person, and a
;; package such as openwith installs a file name handler that opens files in
;; external programs.  The hygiene form the start carries strips such a
;; handler and turns the mode off before the child serves.  The test evals
;; the same form in this batch Emacs with a planted entry and asks for the
;; entry to go and the rest to stay.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-service)

(defvar yeah-service-hygiene-test--fired nil
  "Non-nil when the planted stub handler ran.")

(defun yeah-service-hygiene-test--stub (operation &rest _)
  "A foreign handler: it fires on insert-file-contents."
  (when (eq operation 'insert-file-contents)
    (setq yeah-service-hygiene-test--fired t)
    (error "Opened file in external program")))

(ert-deftest yeah-service-hygiene-a-start-form-strips-openwith ()
  "The hygiene form removes a planted openwith entry and keeps the rest."
  (let ((form (yeah-service--hygiene-eval))
        (path (make-temp-file "yeah-service-hygiene-")))
    (unwind-protect
        (progn
          (with-temp-file path (insert "text\n"))
          ;; An openwith-shaped entry first, then a plain entry of this
          ;; test: the strip must take the first and leave the second.
          ;; The symbols stay defined (fboundp/boundp): the form removes
          ;; only the alist entry and turns the mode off.
          (defvar openwith-mode nil)
          (setq openwith-mode t)
          (defalias 'openwith-file-handler 'yeah-service-hygiene-test--stub)
          (defalias 'openwith-mode (lambda (arg) (setq openwith-mode arg)))
          (let ((file-name-handler-alist
                 (list (cons "\\.png\\'" 'openwith-file-handler)
                       (cons "\\.txt\\'" 'yeah-service-hygiene-test--stub))))
            (eval (car (read-from-string form)) t)
            ;; The definitions stay; only the alist entry goes.
            (should (and (fboundp 'openwith-file-handler)
                         (boundp 'openwith-mode)))
            (should-not (rassq 'openwith-file-handler
                               file-name-handler-alist))
            ;; The txt entry survives: only openwith is stripped.
            (let ((rest (rassq 'yeah-service-hygiene-test--stub
                               file-name-handler-alist)))
              (should (equal (car rest) "\\.txt\\'")))))
      (delete-file path))))

(provide 'test-yeah-service-hygiene)
;;; test-yeah-service-hygiene.el ends here

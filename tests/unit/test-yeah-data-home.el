;;; test-yeah-data-home.el --- the data home survives the load order -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The service of 2026-12-31 died of a load order: yeah-lease.el defined
;; `yeah-data-home' with nil before yeah-product.el's defcustom ran, the
;; product default never applied, and every session root of the service
;; built under the process cwd -- inside the read-only store of the
;; orchestrator.  The control is the order itself: a plain Emacs that
;; loads lease first and product second must still read the product
;; default.  On the broken subject the same order reads nil.

;;; Code:

(require 'ert)

(defconst test-yeah-data-home--lib
  (expand-file-name
   "lib"
   (locate-dominating-file (or load-file-name buffer-file-name default-directory)
                           (lambda (dir)
                             (file-directory-p (expand-file-name "lib" dir))))))

(defun test-yeah-data-home--fresh-default (order)
  "Load lib modules in ORDER in a plain batch Emacs; return `yeah-data-home'.
ORDER is a list of feature symbols required in that order."
  (let* ((emacs (expand-file-name "emacs" invocation-directory))
         (forms (mapconcat
                 (lambda (feature)
                   (format "(require '%s)" feature))
                 order " "))
         (eval-form (concat "(progn " forms
                            " (princ (format \"%S\""
                            " (default-value 'yeah-data-home))))")))
    (with-temp-buffer
      (let ((exit (call-process emacs nil t nil
                                "-Q" "--batch"
                                "-L" test-yeah-data-home--lib
                                "--eval" eval-form)))
        (unless (zerop exit)
          (ert-fail (format "the probe emacs exited %s: %s" exit (buffer-string))))
        (when (eq (buffer-size) 0)
          (ert-fail "the probe emacs printed nothing"))
        (read (buffer-string))))))

(defun test-yeah-data-home--expected-default ()
  "Return the value the product defcustom installs on a clean load."
  (expand-file-name
   "yeah/"
   (or (getenv "XDG_DATA_HOME")
       (expand-file-name ".local/share/" (getenv "HOME")))))

(ert-deftest test-yeah-data-home/lease-before-product-keeps-the-default ()
  "The lease-first order of the service start keeps the product default."
  (should (equal (test-yeah-data-home--fresh-default '(yeah-lease yeah-product))
                 (test-yeah-data-home--expected-default))))

(ert-deftest test-yeah-data-home/service-before-product-keeps-the-default ()
  "The service module must not shadow the product default either."
  (should (equal (test-yeah-data-home--fresh-default '(yeah-service yeah-product))
                 (test-yeah-data-home--expected-default))))

(ert-deftest test-yeah-data-home/session-root-lands-in-the-data-home ()
  "A session root of the project builds under the data home, not the cwd."
  (let* ((yeah-data-home (make-temp-file "yeah-home-" :directory))
         (root (yeah-product-session-root "/"))
         (expected-hash (secure-hash 'sha256 "/")))
    (should (string-prefix-p
             (expand-file-name (format "projects/%s" expected-hash)
                               (file-name-as-directory yeah-data-home))
             (file-name-as-directory root)))))

(provide 'test-yeah-data-home)
;;; test-yeah-data-home.el ends here

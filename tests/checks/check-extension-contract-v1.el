;;; check-extension-contract-v1.el --- the public extension road -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;
;; The v1 contract is the activation boundary of a package: the kernel
;; states its contract version, an extension refuses a different one with
;; a named error, and a package activates a tool through the existing
;; registry.  The example package under examples/extension-v1 is the
;; subject; this check loads it in a clean Emacs, calls the tool, and
;; verifies that it leaves no registry entry after uninstall.
;;
;; The controls change the contract number and the example's handler.
;; Both make this check fail by an assertion, not by an unreadable file.

;;; Code:

(require 'yeah-extension)
(require 'yeah-tools)

(defun yeah-check-extension--root ()
  "Return the root of the repository this check lives in."
  (directory-file-name
   (expand-file-name "../.." (file-name-directory load-file-name))))

(let* ((root (yeah-check-extension--root))
       (example (expand-file-name "examples/extension-v1/example-tool.el"
                                  root))
       (failures nil)
       (installed nil))
  (unless (equal yeah-extension-contract-version 1)
    (push (format "the kernel offers contract %S, not 1"
                  yeah-extension-contract-version)
          failures))

  (unless (condition-case nil
              (progn (yeah-extension-require 1) t)
            (user-error nil))
    (push "the kernel refuses its own contract 1" failures))

  (let ((message
         (condition-case err
             (progn (yeah-extension-require 2) nil)
           (user-error (error-message-string err)))))
    (unless (and message
                 (string-match-p "needs contract 2" message)
                 (string-match-p "offers contract 1" message))
      (push (format "a different contract was not named honestly: %S"
                    message)
            failures)))

  (let ((text (with-temp-buffer
                (insert-file-contents example)
                (buffer-string))))
    (when (string-match-p "(advice-add" text)
      (push "the example package advises a kernel function" failures))
    (when (string-match-p "yeah--" text)
      (push "the example package names a private kernel symbol" failures)))

  (load-file example)
  (unwind-protect
      (progn
        (condition-case err
            (progn
              (example-tool-install)
              (setq installed t))
          (user-error
           (push (format "the example refused to install: %s"
                         (error-message-string err))
                 failures)))
        (when installed
          (let ((spec (yeah-tools-get "example_echo")))
            (unless spec
              (push "the example tool did not enter the kernel registry"
                    failures))
            (unless (equal (yeah-tools-kind "example_echo") "read")
              (push "the example tool did not declare its read kind" failures))
            (unless (equal (yeah-tools-risk "example_echo") "read")
              (push "the example tool did not declare its read risk" failures))
            (unless (equal (yeah-tools-call "example_echo" '("hello"))
                           "example echo: hello")
              (push "the registered tool did not return the example result"
                    failures)))))
    (example-tool-uninstall))

  (when (yeah-tools-get "example_echo")
    (push "uninstall left the example tool in the registry" failures))

  (dolist (failure failures)
    (message "extension-v1: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-extension-contract-v1.el ends here

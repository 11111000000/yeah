;;; yeah-extension.el --- the public extension contract -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; An extension lives in its own Emacs package and activates through the
;; service init file.  This module is the one small compatibility gate it
;; needs: the kernel states which contract version it offers, and an
;; extension refuses to activate when it needs another one.  This is not
;; an extension loader and not a registry of extensions; the registries
;; of tools, accounts, skills and MCP servers already belong to their
;; modules.

;;; Code:

(defconst yeah-extension-contract-version 1
  "The public extension contract this kernel offers.
The version is exact: an extension that requires one contract version
does not silently run against another.  A change of this number is a
core wave with a migration note.")

(defun yeah-extension-require (version)
  "Refuse to continue unless the kernel offers extension contract VERSION.
VERSION must be a positive integer.  The refusal is a `user-error' that
names both the version the extension needs and the version this kernel
offers, so an incompatible installation fails visibly at activation."
  (unless (and (integerp version) (> version 0))
    (user-error
     "yeah-extension-require: contract version must be a positive integer, got %S"
     version))
  (unless (= version yeah-extension-contract-version)
    (user-error
     "yeah-extension-require: the extension needs contract %d; this kernel offers contract %d"
     version yeah-extension-contract-version))
  t)

(provide 'yeah-extension)
;;; yeah-extension.el ends here

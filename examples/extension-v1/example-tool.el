;;; example-tool.el --- a minimal Yeah extension; contract 1 -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of the extension-contract example of Yeah.
;;
;; This file is free software: you can redistribute it and/or modify it
;; under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; One external package, one tool, and the public contracts only.  The
;; person installs this package like any Emacs package and activates it
;; from `yeah-service-init-file' with:
;;
;;   (require 'example-tool)
;;   (example-tool-install)
;;
;; The package defines no registry, advises no kernel or gptel function,
;; and keeps its symbols under `example-tool-'.  The tool declares its
;; kind and risk because the permission system asks by that declaration.

;;; Code:

(require 'yeah-extension)
(require 'yeah-tools)

(defun example-tool--echo (text)
  "Return an echo of TEXT with the example prefix."
  (format "example echo: %s" text))

;;;###autoload
(defun example-tool-install ()
  "Install the example tool after checking the extension contract.
The contract is checked at activation, not in a background loader: an
incompatible kernel refuses with a named `user-error'."
  (interactive)
  (yeah-extension-require 1)
  (yeah-tools-register
   (list :name "example_echo"
         :description "Echo one string through the example extension."
         :input (list (list :name "text" :type 'string))
         :kind "read"
         :risk "read"
         :handler #'example-tool--echo))
  t)

;;;###autoload
(defun example-tool-uninstall ()
  "Remove the example tool from the active registry."
  (interactive)
  (yeah-tools-unregister "example_echo")
  t)

(provide 'example-tool)
;;; example-tool.el ends here

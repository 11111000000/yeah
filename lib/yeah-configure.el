;;; yeah-configure.el --- write the service init file that holds the model -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.
;;
;; This file is part of Yeah.  It is free software under the terms of
;; the Apache License, Version 2.0.

;;; Commentary:
;;
;; `M-x yeah' runs the agent in a clean service Emacs: a batch Emacs
;; never reads the person's init, so the only road to a model is
;; `yeah-service-init-file' -- and a variable name is not a road a new
;; user can walk (the usability walk of 2026-12-18 stopped exactly
;; there).  This command asks four questions, writes the init file the
;; service loads, sets `yeah-service-init-file', and says what else the
;; person must carry: the key travels in the environment, never in the
;; file -- a file that holds a key is a file that leaks it.

;;; Code:


(defvar yeah-service-init-file)

(defun yeah-configure--content (host endpoint model)
  "Return the service init file text for HOST, ENDPOINT and MODEL.
The API key is read from the environment at service start: the file
names no key."
  (concat
   ";; Service init for Yeah: `yeah-service-init-file' loads this in the\n"
   ";; clean service Emacs.  The key comes from the environment:\n"
   ";;   export YEAH_SERVICE_API_KEY=...   # never written into this file\n"
   "(require 'gptel)\n"
   "(require 'gptel-openai)\n"
   (format "(setq gptel-backend\n      (gptel-make-openai \"yeah-service\"\n        :host %S\n        :endpoint %S\n        :key (getenv \"YEAH_SERVICE_API_KEY\")\n        :models '(%s)))\n"
           host endpoint model)
   (format "(setq gptel-model %S)\n" (intern model))))

;;;###autoload
(defun yeah-configure-model ()
  "Write the service init file that configures gptel for `M-x yeah'.
Asks for the host, the endpoint, the model and the file to write; the
API key stays in the environment under YEAH_SERVICE_API_KEY and is
never written into the file.  Sets `yeah-service-init-file' for this
session and tells the person how to keep it."
  (interactive)
  (let* ((host (read-string "API host: " "api.z.ai"))
         (endpoint (read-string "API endpoint: " "/api/paas/v4/chat/completions"))
         (model (read-string "Model: " "glm-5.3-flash"))
         (default-dir (expand-file-name ".config/yeah/" (getenv "HOME")))
         (file (expand-file-name
                (read-file-name "Write the service init file: "
                                default-dir "service-init.el" nil "service-init.el")
                default-dir))
         (key-hint (if (getenv "YEAH_SERVICE_API_KEY")
                       "YEAH_SERVICE_API_KEY is set in this session."
                     "Export YEAH_SERVICE_API_KEY with the key before starting M-x yeah -- the key is never written into the file.")))
    (make-directory (file-name-directory file) t)
    (with-temp-buffer
      (insert (yeah-configure--content host endpoint model))
      (write-region (point-min) (point-max) file nil 'silent))
    (customize-set-variable 'yeah-service-init-file file)
    (message (concat "Wrote %s and set yeah-service-init-file for this session. "
                     "%s "
                     "Keep the setting with customize-save-variable or a line in your init.")
             file key-hint))
  nil)

(provide 'yeah-configure)
;;; yeah-configure.el ends here

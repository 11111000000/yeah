;;; test-yeah-configure.el --- the generated service init is honest -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify it under
;; the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The generated service init file must configure the backend and the
;; model the person named, and it must never hold the key: the key
;; travels in the environment, and a file that holds a key is a file
;; that leaks it.

;;; Code:

(require 'ert)
(require 'yeah-configure)

(ert-deftest yeah-configure-content-names-the-model-and-never-the-key ()
  "The generated content configures host, endpoint and model, reads the
key from the environment, and carries no literal key."
  (let ((content (yeah-configure--content
                  "api.z.ai" "/api/paas/v4/chat/completions" "glm-5.3-flash")))
    (should (string-match-p ":host \"api\\.z\\.ai\"" content))
    (should (string-match-p ":endpoint \"/api/paas/v4/chat/completions\"" content))
    (should (string-match-p ":models '(glm-5\\.3-flash)" content))
    (should (string-match-p "(getenv \"YEAH_SERVICE_API_KEY\")" content))
    (should-not (string-match-p "sk-" content))
    ;; the generated file must read as Elisp
    (with-temp-buffer
      (insert content)
      (goto-char (point-min))
      (should (ignore-errors (forward-sexp) t)))))

(provide 'test-yeah-configure)
;;; test-yeah-configure.el ends here

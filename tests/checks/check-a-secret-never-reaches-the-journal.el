;;; check-a-secret-never-reaches-the-journal.el --- the masks of the secrets -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The journal of a run is append-only: a record that is written is never
;; rewritten, so a secret that reaches it is there forever.  The safety
;; document of the project named the channels of the leak -- the output of a
;; tool, the arguments of a call, the export of a session -- and none of them
;; was closed before this wave.
;;
;; Four things are checked here.
;;
;; 1. The masks cover the shapes that were named: a bearer token of an
;;    authorization header, a key that begins with `sk-', and a key that is
;;    written as `api_key=...'.
;; 2. A mask leaves no tail: what is left of the secret after the mask is
;;    not a part of the secret.
;; 3. The output of a tool is masked before it is written: the result of a
;;    tool that printed a secret holds no secret.
;; 4. The arguments of a call are masked before they are written: the record
;;    of the request of a call holds no secret.
;;
;; The control of the claim is the mask that masks nothing: when it is
;; replaced by the text itself, the check must fail.
;;
;; No network is touched and no model is called.
;;
;; Exit codes: 0 -- a secret does not reach the journal; 1 -- it does.

;;; Code:

(require 'cl-lib)
(require 'yeah-mask)
(require 'yeah-result)

(defconst yeah-check--secret "s3cr3tVALUE1234567890"
  "A secret of the known shapes, used by the check.")

(defun yeah-check--masked (text)
  "Return non-nil when TEXT does not hold the secret of the check."
  (not (string-match-p (regexp-quote yeah-check--secret) text)))

(let ((failures nil))

  ;; 1. the shapes that were named are covered.
  (dolist (text (list (format "Authorization: Bearer %s" yeah-check--secret)
                       (format "sk-%s" yeah-check--secret)
                       (format "api_key=%s" yeah-check--secret)))
    (unless (yeah-check--masked (yeah-mask-text text))
      (push (format "the mask did not cover the secret in %s" text)
            failures)))

  ;; 2. a mask leaves no tail of the secret.
  (dolist (text (list (format "Authorization: Bearer %s" yeah-check--secret)
                       (format "sk-%s" yeah-check--secret)
                       (format "api_key=%s" yeah-check--secret)))
    (let ((masked (yeah-mask-text text)))
      (when (string-match-p "VALUE" masked)
        (push (format "the mask left a tail of the secret: %s" masked)
              failures))))

  ;; 3. the output of a tool is masked before it is written.
  (let ((result (yeah-result-from-output
                 (format "the key is sk-%s and the token is Bearer %s"
                         yeah-check--secret yeah-check--secret))))
    (let ((text (yeah-result-model-text result)))
      (unless (yeah-check--masked text)
        (push "the result of a tool holds the secret" failures))
      (when (string-match-p "VALUE" text)
        (push (format "the result of a tool holds a tail of the secret: %s" text)
              failures))))

  ;; 4. the arguments of a call are masked before they are written.
  (let* ((args (list (cons "path" (format "/tmp/sk-%s" yeah-check--secret))
                      (cons "command" (format "curl -H 'Authorization: Bearer %s'"
                                              yeah-check--secret))))
         (masked (yeah-mask-value args))
         (text (format "%S" masked)))
    (unless (yeah-check--masked text)
      (push "the arguments of a call hold the secret" failures))
    (when (string-match-p "VALUE" text)
      (push (format "the arguments of a call hold a tail of the secret: %s" text)
            failures))
    ;; the arguments of the call itself are untouched: the mask is a copy
    (unless (string-match-p (regexp-quote yeah-check--secret) (format "%S" args))
      (push "the mask changed the arguments of the call instead of a copy of them"
            failures)))

  (dolist (failure failures)
    (message "mask: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-secret-never-reaches-the-journal.el ends here

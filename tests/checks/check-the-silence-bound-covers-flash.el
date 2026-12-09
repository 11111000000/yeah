;;; check-the-silence-bound-covers-flash.el --- flash keeps 360 -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The live turns of 2026-12-08 14:58 and 15:55 were glm-5.3-flash
;; turns the default bound of 240 seconds aborted while the provider
;; was still reasoning; both retries answered.  The entry of
;; `yeah-gptel-request-timeout-alist' named only the senior model, and
;; the routed name of flash ("glm/glm-5.3-flash") matched no entry.
;; The entry now covers both, and this check pins the bound the
;; client can see.
;;
;; Exit codes: 0 -- flash keeps 360 and a stranger keeps 240; 1 --
;; the bound does not follow the model that stalls.

;;; Code:

(require 'yeah-gptel)

(let ((flash (yeah-gptel--timeout-bound "glm/glm-5.3-flash"))
      (senior (yeah-gptel--timeout-bound "glm/glm-5.3"))
      (stranger (yeah-gptel--timeout-bound "gpt-x"))
      (failures nil))
  (unless (and (numberp flash) (= flash 360))
    (push (format "glm/glm-5.3-flash is bound to %S, not 360 -- the model that stalls is aborted again"
                  flash)
          failures))
  (unless (and (numberp senior) (= senior 360))
    (push (format "glm/glm-5.3 is bound to %S, not 360" senior)
          failures))
  (unless (and (numberp stranger) (= stranger 240))
    (push (format "a model no entry names is bound to %S, not the default 240"
                  stranger)
          failures))
  (dolist (failure failures)
    (message "silence-bound-flash: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-silence-bound-covers-flash.el ends here

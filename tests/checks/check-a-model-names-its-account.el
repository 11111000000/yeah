;;; check-a-model-names-its-account.el --- the route of a model -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The service may carry more than one account of a provider, and the
;; client names a model with the account it belongs to (`glm/glm-5.3-flash').
;; The wave that built this wrote the routes into `yeah-model-backends' and
;; made `yeah-gptel-request' read them; this check holds that closed.
;;
;; The check runs the one call site of the model with a fake `gptel-request'
;; and two backends, and asserts:
;;
;; 1. a session model that a route holds runs on the backend of its
;;    account, under the model name the account knows;
;; 2. a session model that no route holds runs on the backend of the
;;    service, under its own name;
;; 3. a caller that named a backend named a backend: the explicit backend
;;    wins, and the route only names the model;
;; 4. the catalog of the session names the routes first, so the client can
;;    choose what the accounts really carry.
;;
;; The verdict is decided by construction: the control of the claim takes
;; the backend of the route out of the request, and the check then fails by
;; its own assertion -- the model of the second account runs on the backend
;; of the first.
;;
;; No network is touched: `gptel-request' is a fake, and the backends are
;; objects of the check.
;;
;; Exit codes: 0 -- a model names its account; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-gptel)
(require 'yeah-model)

(defconst yeah-check--glm-backend 'glm-check-backend
  "The backend of the second account, as the check knows it.")

(defconst yeah-check--routes
  (list (list :name "glm/glm-5.3-flash" :backend yeah-check--glm-backend
              :model 'glm-5.3-flash)
        (list :name "glm/glm-5.3" :backend yeah-check--glm-backend
              :model 'glm-5.3))
  "The routes of the check: the second account carries two models.")

(defun yeah-check--capture (session-model &optional backend)
  "Run the transport the session of SESSION-MODEL runs on, with BACKEND.
Return the backend and the model the one call site bound for the call."
  (let ((captured nil))
    (cl-letf (((symbol-function 'gptel-request)
               (lambda (_prompt &rest _keys)
                 (setq captured (list :backend gptel-backend
                                      :model gptel-model))
                 nil))
              ((symbol-function 'gptel-make-tool) (lambda (&rest _slots) nil))
              (gptel-version "0.9.9.6")
              ;; The backend of the service, as the launch of the check
              ;; knows it: a batch Emacs carries no gptel of its own.
              (gptel-backend 'global-backend)
              (gptel-model 'global-model))
      (let ((yeah-model-backends yeah-check--routes)
            (yeah-model--current session-model))
        (yeah-gptel-request "question" #'ignore :tools nil
                            :backend backend)))
    captured))

(let ((failures nil)
      ;; The client chose the model of the second account.
      (routed (yeah-check--capture "glm/glm-5.3-flash"))
      ;; The client chose a model the service carried before the accounts.
      (plain (yeah-check--capture "MiniMax-M3.1-Flash"))
      ;; The caller named a backend itself.
      (explicit (yeah-check--capture "glm/glm-5.3-flash"
                                     'explicit-check-backend)))
  ;; 1. The model of the second account runs on the backend of that
  ;;    account, under the name the account knows.
  (unless (eq yeah-check--glm-backend (plist-get routed :backend))
    (push (format "the model glm/glm-5.3-flash ran on the backend %S: a model that names its account runs on the backend of that account"
                  (plist-get routed :backend))
          failures))
  (unless (eq 'glm-5.3-flash (plist-get routed :model))
    (push (format "the model glm/glm-5.3-flash reached its account as %S: the account knows the model under its own name"
                  (plist-get routed :model))
          failures))
  ;; 2. A name that no route holds runs on the backend of the service.
  (unless (eq 'global-backend (plist-get plain :backend))
    (push (format "the model MiniMax-M3.1-Flash ran on the backend %S: a name that no route holds runs on the backend of the service"
                  (plist-get plain :backend))
          failures))
  (unless (eq 'MiniMax-M3.1-Flash (plist-get plain :model))
    (push (format "the model MiniMax-M3.1-Flash reached its account as %S"
                  (plist-get plain :model))
          failures))
  ;; 3. The explicit backend of the caller wins; the route names the model.
  (unless (eq 'explicit-check-backend (plist-get explicit :backend))
    (push (format "the explicit backend arrived as %S: a caller that named a backend named a backend"
                  (plist-get explicit :backend))
          failures))
  ;; 4. The catalog of the session names the routes first.
  (let ((names (let ((yeah-model-backends yeah-check--routes)
                     (yeah-model-catalog nil))
                 (yeah-model-names))))
    (unless (equal '("glm/glm-5.3-flash" "glm/glm-5.3") names)
      (push (format "the catalog of the session named %S: the client chooses from the names the accounts hold, in the order the launch wrote them"
                    names)
            failures)))
  (dolist (failure failures)
    (message "check-a-model-names-its-account: %s" failure))
  (when failures
    (message "check-a-model-names-its-account: FAILED")
    (kill-emacs 1))
  (message "check-a-model-names-its-account: glm/glm-5.3-flash ran on its account, MiniMax-M3.1-Flash on the service, the explicit backend won, the catalog named the routes first")
  (message "check-a-model-names-its-account: passed")
  (kill-emacs 0))

;;; check-a-model-names-its-account.el ends here

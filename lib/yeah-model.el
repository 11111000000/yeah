;;; yeah-model.el --- the models a session may run on -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A session runs on a model, and the model is a property of the session: two
;; sessions of the same service may run on different models, and a client may
;; change the model of a session while it works.
;;
;; The catalog of the models is what the client may choose from, and it must
;; name the models that can really run: a model that the transport does not
;; know is a model the harness cannot use.  The catalog of the harness comes
;; first (`yeah-model-catalog'), and the models the transport knows follow it.
;; In the deployment the transport is gptel, and the models of the backend of
;; gptel are the models the plugin registered.
;;
;; The transport of the service is one transport for every session, and the
;; model of a session is bound around the call of that transport: the model in
;; force is a property of the call, and two sessions that work at the same
;; time do not see each other's model.  The transport keeps its shape -- it
;; takes a prompt and a callback -- and the model travels beside it.

;;; Code:

(require 'cl-lib)

(defgroup yeah-model nil
  "The models a session may run on."
  :group 'yeah)

(defvar yeah-model-catalog nil
  "The names of the models a session may run on.
Nil means the catalog is what the transport of the service knows: the
models of the backend of gptel.  A name in this list is offered to the
client whatever the transport knows, and it comes first in the catalog.")

(defvar yeah-model-backends nil
  "The accounts a session may run on, as routes from a name to a backend.
Each entry is a plist `(:name NAME :backend BACKEND :model MODEL)': NAME
is the full name the client gives the session, BACKEND is the gptel
backend of the account the name belongs to, and MODEL is the name of the
model as the account knows it.  The launch fills this list when the
service carries more than one account: two accounts mean two backends,
and every model belongs to the account whose route names it.  A name that
no route holds runs on the one backend of the service, as before.")

(defvar yeah-model--current nil
  "The name of the model the run in force runs on.
It is bound around the call of the model transport: the transport of the
service is one for every session, and the model of a session is a property
of that session.")

(defvar yeah-model--override nil
  "The model a run fell back to, in force around one call of the transport.
A provider that never answered decides the run, and the owner decided on
2026-12-05 that such a run is a failure of the agent: the fallback is the
road that serves the decision.  The run binds this variable around the
call of the transport when it has fallen back, and the transport of the
session reads it before the model of the session, so the fallback holds
for the rest of the run.  Nil means the run never fell back.")

(defun yeah-model-route (name)
  "Return the route of the model NAME, or nil when no route names it.
The route is the plist the launch wrote into `yeah-model-backends': it
tells the transport which backend of which account runs the model and
what the model is called inside that account."
  (and (stringp name)
       (not (string-empty-p name))
       (cl-find name yeah-model-backends
                :test #'equal :key (lambda (route) (plist-get route :name)))))

(defun yeah-model--route-names ()
  "Return the names the routes hold, in the order they were written."
  (delq nil (mapcar (lambda (route) (plist-get route :name))
                    yeah-model-backends)))

(defun yeah-model--transport-names ()
  "Return the names of the models the transport of the service knows.
The transport is gptel, and the models of its backend are the models that
can really run.  A harness without gptel knows no models of its own."
  (when (and (boundp 'gptel-backend)
             (fboundp 'gptel-backend-models)
             gptel-backend)
    (mapcar #'symbol-name (gptel-backend-models gptel-backend))))

(defun yeah-model-names ()
  "Return the names of the models a session may run on, in order.
The names of the accounts come first, the catalog of the harness follows,
and the models the transport knows come last.  A name is in the list once."
  (delete-dups (append (yeah-model--route-names)
                       yeah-model-catalog
                       (yeah-model--transport-names))))

(defun yeah-model-default ()
  "Return the name of the model for a session when nobody chose another.
The model the transport would use comes first, and the first model of the
catalog is the fallback: a session that nobody gave a model still runs on a
model the client can name."
  (or (and (boundp 'gptel-model)
           gptel-model
           (if (symbolp gptel-model) (symbol-name gptel-model) gptel-model))
      (car (yeah-model-names))))

(defun yeah-model-known-p (name)
  "Return non-nil when NAME names a model a session may run on."
  (and (stringp name) (member name (yeah-model-names))))

(defun yeah-model-symbol (name)
  "Return the symbol of the model NAME, as the transport of gptel knows it.
The name comes from the catalog, and the catalog names the models of the
backend: the symbol of such a name is the symbol the backend knows."
  (and (stringp name) (not (string-empty-p name)) (intern name)))

(defun yeah-model-current ()
  "Return the name of the model of the run in force, or nil."
  yeah-model--current)

(defun yeah-model-fallback-for (name)
  "Return the name of the model to fall back to after NAME failed, or nil.
The fallback is a model of another backend: the backend of an account
is the backend its route names, and the backend of the service is
another backend than any account.  Nil names the world with one
backend, where no fallback exists and a provider that never answers
ends the run with its reason."
  (when (stringp name)
    (cl-find-if
     (lambda (candidate)
       (and (stringp candidate)
            (not (equal candidate name))
            (yeah-model-other-backend-p candidate name)))
     (yeah-model-names))))

(defun yeah-model-backend-key (name)
  "Return the key of the backend that carries NAME.
A name a route holds runs on the backend of its account; a name no
route holds runs on the one backend of the service.  Two names run on
one backend only when both are routed to the same account."
  (if-let* ((route (and (stringp name) (yeah-model-route name))))
      (list 'account (plist-get route :backend))
    (list 'service)))

(defun yeah-model-other-backend-p (candidate name)
  "Return non-nil when CANDIDATE lives on another backend than NAME."
  (not (equal (yeah-model-backend-key candidate)
              (yeah-model-backend-key name))))

(provide 'yeah-model)
;;; yeah-model.el ends here

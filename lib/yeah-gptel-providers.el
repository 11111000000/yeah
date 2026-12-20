;;; yeah-gptel-providers.el --- the gptel provider of the accounts contract -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The accounts layer is neutral (lib/yeah-accounts.el): it speaks one
;; provider contract -- a build and a probe -- and no transport.  This
;; module is the gptel side of that contract.  It turns an account spec
;; into the gptel backend of its kind, it probes a backend with one
;; minimal request, and it registers both on the contract once.
;;
;; An account kind without a constructor refuses instead of pretending;
;; gptel must be present, and a probe that met a refusal surfaces the
;; refusal -- a failed probe is an error, never a success.  The kinds
;; are dialects of the providers' own APIs: the day gptel leaves, a new
;; provider module registers the same contract and this file retires.
;;
;; The synchronous probe is the road of batch callers (the checks, the
;; service smoke test): it waits bounded and never spins past its
;; deadline.  Interactive roads ride `yeah-gptel-providers-probe-async',
;; which sends the request and reports through its callback without
;; waiting.

;;; Code:

(require 'cl-lib)
(require 'yeah-accounts)
(require 'yeah-gptel)

(defgroup yeah-gptel-providers nil
  "The gptel provider of the Yeah accounts contract."
  :group 'yeah-gptel)

(defconst yeah-gptel-providers--kinds
  '((openai . (gptel-openai gptel-make-openai))
    (openai-responses . (gptel-openai-responses gptel-make-openai-responses)))
  "The account kinds this provider builds.
Each entry is KIND → (FEATURE CONSTRUCTOR): the feature carries the
constructor, and the constructor builds the backend of the kind.  A
kind this table does not name is a kind the transport cannot build,
and the build refuses instead of pretending.")

(defcustom yeah-gptel-providers-probe-timeout 60
  "Seconds the synchronous probe waits for the provider, or zero for none.
A probe that reached its limit is an unknown, and an unknown is never
a pass: the probe answers the error of its limit, not a pretend ok."
  :type 'integer
  :group 'yeah-gptel-providers)

(defun yeah-gptel-providers-build (spec key)
  "Build the gptel backend of account SPEC with KEY.
The kind of SPEC names the constructor; the host, endpoint and models
of SPEC travel to it under the account's own name.  No gptel, a
missing constructor or an unknown kind refuses."
  (yeah-gptel--require-gptel "the accounts provider")
  (let* ((kind (plist-get spec :kind))
         (entry (assq kind yeah-gptel-providers--kinds))
         (feature (cadr entry))
         (constructor (nth 2 entry)))
    (cond
     ((not entry)
      (user-error
       "yeah-gptel-providers: account %S names kind %S, which this provider does not build"
       (plist-get spec :id) kind))
     ((not (require feature nil t))
      (user-error
       "yeah-gptel-providers: the constructor of kind %S lives in %S, which this gptel installation does not carry"
       kind feature))
     (t (funcall constructor
                 (concat "yeah-" (plist-get spec :id))
                 :host (plist-get spec :host)
                 :endpoint (plist-get spec :endpoint)
                 :key key
                 :models (mapcar #'intern (plist-get spec :models))
                 :stream t)))))

(cl-defun yeah-gptel-providers-probe (backend spec model)
  "Probe BACKEND with one minimal request for MODEL of SPEC.
The request runs without tools, without a stream and without a system
prompt, and the wait is bounded by
`yeah-gptel-providers-probe-timeout'.  The probe answers the text the
provider replied with; a refusal, a dropped request or a reached limit
is the error it is -- a failed probe is never a success.  This road
waits, so it belongs to batch callers; interactive roads ride
`yeah-gptel-providers-probe-async'."
  (yeah-gptel--require-gptel "the accounts probe")
  (let* ((answer nil)
         (failure nil)
         (limited nil)
         (done nil)
         (deadline (and (numberp yeah-gptel-providers-probe-timeout)
                        (> yeah-gptel-providers-probe-timeout 0)
                        (+ (float-time) yeah-gptel-providers-probe-timeout)))
         (fsm (yeah-gptel-request
               (format "Reply with the single word: ready (%s)." model)
               (lambda (response _info)
                 (cond ((stringp response)
                        (setq answer response done t))
                       ((and (consp response) (eq (car response) 'error))
                       (setq failure (cdr response) done t))
                       (t (setq failure (format "unsupported probe answer: %S" response)
                                done t))))
               :backend backend
               :model model
               :tools nil
               :system nil
               :stream nil)))
    (while (not done)
      (when (and deadline (>= (float-time) deadline))
        (setq limited t done t)
        (yeah-gptel--abort-request fsm))
      (unless done
        (accept-process-output nil 0.2)))
    (cond (limited
           (user-error
            "yeah-gptel-providers: the probe of %s/%s met its limit of %s s -- unknown, never a pass"
            (plist-get spec :id)
            model
            (format "%s" yeah-gptel-providers-probe-timeout)))
          (failure
           (user-error "yeah-gptel-providers: the probe of %s/%s failed: %s"
                       (plist-get spec :id) model failure))
          ((stringp answer) answer)
          (t (user-error
              "yeah-gptel-providers: the probe of %s/%s answered nothing -- unknown, never a pass"
              (plist-get spec :id) model)))))

(cl-defun yeah-gptel-providers-probe-async (backend _spec model callback)
  "Probe BACKEND for MODEL of SPEC and report to CALLBACK without waiting.
CALLBACK receives (RESULT INFO): RESULT is the reply text on success
and `(error . REASON)' on failure, and INFO carries what the transport
reported.  The two roads are distinguishable by shape, never by
guessing a string.  The interactive road of the wizard: it sends the
request and returns, and the answer arrives when it arrives."
  (yeah-gptel--require-gptel "the accounts probe")
  (yeah-gptel-request
   (format "Reply with the single word: ready (%s)." model)
   (lambda (response info)
     (cond ((stringp response)
            (funcall callback response info))
           ((and (consp response) (eq (car response) 'error))
            (funcall callback (cons 'error (cdr response)) info))
           (t (funcall callback
                       (format "unsupported probe answer: %S" response)
                       info))))
   :backend backend
   :model model
   :tools nil
   :system nil
   :stream nil))

(defun yeah-gptel-providers-install ()
  "Register the gptel build and probe on the accounts contract.
No gptel refuses: the accounts layer would build nothing and pretend
otherwise, and a pretend success is a failed implementation."
  (yeah-gptel--require-gptel "the accounts provider")
  (yeah-accounts-register-provider
   #'yeah-gptel-providers-build
   #'yeah-gptel-providers-probe)
  t)

(provide 'yeah-gptel-providers)
;;; yeah-gptel-providers.el ends here

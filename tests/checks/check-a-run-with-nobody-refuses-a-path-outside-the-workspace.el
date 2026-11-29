;;; check-a-run-with-nobody-refuses-a-path-outside-the-workspace.el --- the boundary of the workspace is in the kernel -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The boundary of the working directory existed in one entrance only: the
;; layer of the ACP protocol asked the client about a path below another
;; root.  The other three ways into the agent -- the placements `batch' and
;; `service' and the delegation -- went around it, and a tool allowlist says
;; which tools a run may use and not where the work happens.
;;
;; The kernel now has the boundary: a run with nobody at the keyboard
;; refuses a call that names a path outside the workspace of the run, and
;; the refusal names the path and the workspace.
;;
;; Five things are checked here.
;;
;; 1. A call that names a path outside the workspace is refused, whatever
;;    the rules of the tools say.
;; 2. The refusal names the path and the workspace.
;; 3. A call that names a path inside the workspace is allowed, as the rules
;;    of the tools allow it.
;; 4. A rule that names the outside path exactly is an explicit grant, and
;;    the run may take that path.
;; 5. A run with a person asks the person about the outside path instead of
;;    refusing it: the boundary is not a decision above the person.
;;
;; The control of the claim is the kernel without the boundary: when the
;; check for the outside path is removed, the run allows the path and the
;; check must fail.
;;
;; No network is touched and no model is called.
;;
;; Exit codes: 0 -- the kernel refuses a path outside the workspace; 1 -- it
;; does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval)
(require 'yeah-perm)
(require 'yeah-run)
(require 'yeah-tools)

(cl-defun yeah-check--context (root &key answerer rules)
  "Return a run context for the workspace ROOT.

ANSWERER answers the requests the rules do not decide; RULES are the
rules of the run.  The rules of the context allow every tool on every
resource, so that the boundary is the only thing that can refuse."
  (yeah-run-context-create
   :placement 'batch
   :root root
   :session nil
   :transport nil
   :answerer answerer
   :rules (or rules (list (yeah-perm-rule-make "read" "*" 'allow)))))

(let* ((root (make-temp-file "yeah-boundary" t))
       (workspace (expand-file-name "project" root))
       (outside (expand-file-name "secret.txt" root))
       (inside (expand-file-name "notes.txt" workspace))
       (failures nil)
       (asked nil))

  (unwind-protect
      (progn
        (make-directory workspace t)
        (with-temp-file outside (insert "the secret of the host\n"))
        (with-temp-file inside (insert "the note of the project\n"))

        ;; 1. a path outside the workspace is refused.
        (let* ((context (yeah-check--context workspace))
               (policy (yeah-run-context-policy context))
               (decision (funcall policy
                                  (yeah-approval-request
                                   "read" outside (list outside) "call-1"))))
          (unless (eq :deny (plist-get decision :effect))
            (push (format "the run allowed the path %s outside the workspace %s: %S"
                          outside workspace decision)
                  failures))
          ;; 2. the refusal names the path and the workspace.
          (let ((reason (or (plist-get decision :reason) "")))
            (unless (string-match-p (regexp-quote outside) reason)
              (push (format "the refusal does not name the path: %s" reason)
                    failures))
            (unless (string-match-p (regexp-quote workspace) reason)
              (push (format "the refusal does not name the workspace: %s" reason)
                    failures))))

        ;; 3. a path inside the workspace is allowed.
        (let* ((context (yeah-check--context workspace))
               (policy (yeah-run-context-policy context))
               (decision (funcall policy
                                  (yeah-approval-request
                                   "read" inside (list inside) "call-2"))))
          (unless (eq :allow (plist-get decision :effect))
            (push (format "the run refused the path %s inside the workspace: %S"
                          inside decision)
                  failures)))

        ;; 4. a rule that names the outside path is an explicit grant.
        (let* ((context (yeah-check--context workspace))
               (policy (yeah-run-context-policy context)))
          (yeah-run-context-add-rule
           context (yeah-perm-rule-make "read" outside 'allow))
          (let ((decision (funcall policy
                                     (yeah-approval-request
                                      "read" outside (list outside) "call-3"))))
            (unless (eq :allow (plist-get decision :effect))
              (push (format "the rule that names the path was not honoured: %S"
                            decision)
                    failures))))

        ;; 5. a run with a person asks the person.
        (let* ((context (yeah-check--context
                         workspace
                         :answerer (lambda (request)
                                     (setq asked request)
                                     (list :effect :allow :reply :once))))
               (policy (yeah-run-context-policy context))
               (decision (funcall policy
                                  (yeah-approval-request
                                   "read" outside (list outside) "call-4"))))
          (unless asked
            (push "the person was not asked about the path outside the workspace"
                  failures))
          (unless (eq :allow (plist-get decision :effect))
            (push (format "the answer of the person was not honoured: %S" decision)
                  failures)))

        ;; and a run without a workspace has no boundary.
        (let* ((context (yeah-check--context nil))
               (policy (yeah-run-context-policy context))
               (decision (funcall policy
                                  (yeah-approval-request
                                   "read" outside (list outside) "call-5"))))
          (unless (eq :allow (plist-get decision :effect))
            (push (format "a run without a workspace refused a path: %S" decision)
                  failures))))

    (ignore-errors (delete-directory root t)))

  (dolist (failure failures)
    (message "boundary: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-run-with-nobody-refuses-a-path-outside-the-workspace.el ends here

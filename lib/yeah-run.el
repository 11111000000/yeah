;;; yeah-run.el --- the context of one run -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; One run owns its session, its transport, its answerer, its rules, its
;; budget and its deadline.  The kernel used to carry most of that in
;; global variables, which meant two runs in one Emacs shared one truth:
;; one run's "always" became another run's rule, and one run's cancel
;; stopped another run's processes.
;;
;; A run context is the bundle.  The placement creates one, the run reads
;; from it, and nothing outside it has to be consulted.  The rules of a
;; context start as a copy of the persistent rules of the person; they may
;; be widened by the run, and the persistent set changes only when a
;; person answers "always" — a decision about the person, not about the
;; run.
;;
;; The answerer of a context is a policy: the rules of the context decide,
;; and what the rules do not name is asked of the person, when there is a
;; person to ask.  With nobody to ask, the answer is a refusal.

;;; Code:

(require 'cl-lib)
(require 'yeah-approval)
(require 'yeah-debug)
(require 'yeah-files)
(require 'yeah-perm)
(require 'yeah-tools)
(require 'yeah-turn)

(defgroup yeah-run nil
  "The context of one run."
  :group 'yeah)

(cl-defstruct (yeah-run-context (:constructor yeah-run-context--make))
  "Everything one run owns.

ID names the run.  PLACEMENT says where the run lives: `attached',
`service' or `batch'.  ROOT is the root of the workspace of the run:
the place the work of the run happens, and the boundary of the paths
the run may touch.  SESSION is the session the run writes into.
TRANSPORT is the function of (PROMPT CALLBACK) that reaches the model.
ANSWERER answers a request for permission that the rules did not
decide.  RULES are the permission rules of this run.  BUDGET is the
context budget.  DEADLINE is a whole-run timeout in seconds.
INPUT is the frozen input captured at submission.  STEER-SOURCE returns
the pending inputs of the person.  ON-DONE is called once at a terminal
state.  MAX-NUDGES bounds completion supervision.
TOOLS-REGISTRY is the registry snapshot of this run: a tool one run
registers does not appear in another."
  (id nil)
  (placement nil)
  (root nil)
  (session nil)
  (transport nil)
  (answerer nil)
  (rules nil)
  (budget nil)
  (deadline nil)
  (input nil)
  (steer-source nil)
  (on-done nil)
  (max-nudges nil)
  (turn nil)
  (cancelled nil)
  (tools-registry nil))

(defvar yeah-run--counter 0
  "Monotonic suffix for run identifiers.")

(defun yeah-run--fresh-id ()
  "Return a new run identifier."
  (setq yeah-run--counter (1+ yeah-run--counter))
  (format "run-%d" yeah-run--counter))

(cl-defun yeah-run-context-create (&key placement root session transport
                                    answerer rules budget deadline input
                                    steer-source on-done max-nudges id)
  "Return a run context for one run, with the run id ID.

PLACEMENT names where the run lives.  ROOT is the root of the workspace
of the run: the place the work happens, and the boundary of the paths
the run may touch; a run without a root has no boundary.  SESSION is
the session it writes into.  TRANSPORT reaches the model.  ANSWERER
answers the requests the rules do not decide.  RULES are the permission
rules of the run; when they are nil the run starts from a copy of the
persistent rules of the process.  The rules of the carriers that keep
their rules in a file are not copied: they are read when the permission
is computed, and a rule that was saved there outlives the run that
started.
BUDGET, DEADLINE, INPUT, STEER-SOURCE, ON-DONE and MAX-NUDGES are the
rest of what the run needs."
  (let ((context (yeah-run-context--make
                  :id (or id (yeah-run--fresh-id))
                  :placement placement
                  :root root
                  :session session
                  :transport transport
                  :answerer answerer
                  :rules (or rules (copy-sequence (yeah-perm-rules-list)))
                  :budget budget
                  :deadline deadline
                  :input input
                  :steer-source steer-source
                  :on-done on-done
                  :max-nudges max-nudges
                  :tools-registry (yeah-tools-snapshot))))
    (unless (memq placement '(attached service batch))
      (signal 'user-error
              (list (format "yeah-run-context-create: unknown placement %S"
                            placement))))
    context))

(defconst yeah-run--carrier 'run
  "The carrier of the rules a run writes: the rules of this run.
The scope of that carrier is the scope of an answer of the run.")

(defun yeah-run-context-add-rule (context rule)
  "Add RULE to the rules of CONTEXT and return CONTEXT.
The persistent rules of the person are not touched: a run may widen its
own reach for the length of the run."
  (setf (yeah-run-context-rules context)
        (yeah-perm-rules-append (yeah-run-context-rules context) rule))
  context)

(defun yeah-run-context--answer (context request person)
  "Ask PERSON about REQUEST and remember an `always' answer in CONTEXT.
The rules of the context are the run's own: a remembered decision stays
in this run and in no other.  The answer carries the scope of the run,
and the rule it writes carries the same scope: the rule is written
into the carrier of its scope, which is the run itself.  An answer that
names a scope the run does not hold is refused by name."
  (let* ((decision (yeah-approval-scope-decision
                    (funcall person request) yeah-run--carrier))
         (rule (yeah-approval-remember-rule request decision)))
    (when rule
      (yeah-perm-rule-store
       rule yeah-run--carrier
       (lambda (stored)
         (yeah-run-context-add-rule context stored)
         stored)))
    decision))

(defun yeah-run-context--path-of (request)
  "Return the path that REQUEST names, or nil when it names none.

REQUEST is a request for permission.  Its arguments are the arguments
of the call, and the names of those arguments are the names the tool
declared: a call that touches a place names it in the argument `path'
or in the argument `directory'.  A call that names no place has no
path, and the boundary of the workspace is not about it."
  (let* ((action (plist-get request :action))
         (args (plist-get request :args)))
    (when (and (stringp action) (listp args))
      (let* ((named (yeah-tools-named-args action args))
             (path (or (plist-get named :path)
                       (plist-get named :directory))))
        (when (and (stringp path) (> (length path) 0))
          path)))))

(defun yeah-run-context--outside-p (context request)
  "Return non-nil when REQUEST names a path outside the workspace of CONTEXT.

A run without a root has no workspace and no boundary: the boundary is
a property of the place the work happens, and a run that has no place
is a run that was told to work anywhere."
  (let* ((root (yeah-run-context-root context))
         (path (yeah-run-context--path-of request)))
    (and root
         path
         (not (yeah-files--inside-p root path)))))

(defun yeah-run-context--names-path-p (context request)
  "Return non-nil when a rule of CONTEXT names the path of REQUEST exactly.

A rule that names the path is an explicit grant: somebody said yes to
this place, and the run may take it.  A rule that names the tool and
the star says nothing about the place: the allowlist of a placement
says which tools the run may use and not where the work happens."
  (let* ((path (yeah-run-context--path-of request))
         (action (plist-get request :action))
         (rules (append (yeah-perm-file-rules)
                        (yeah-run-context-rules context))))
    (and path
         (cl-some (lambda (rule)
                    (and (member (plist-get rule :action) (list action "*"))
                         (equal (plist-get rule :resource) path)))
                  rules))))

(defun yeah-run-context-policy (context)
  "Return the answerer of CONTEXT.

The rules of the context decide.  What they do not name is asked of the
answerer of the context, when there is one; with nobody to ask, the
answer is a refusal that says so.  A safe read needs no question: when
there is a person to ask, the read answers itself and says why.  An
`always' answer of the person is remembered in the rules of the
context, so the same question is not asked twice.

A call that names a path outside the workspace of the run is refused
before the rules decide, unless a rule names that path exactly or a
person is there to answer.  The rules of a run name the tools it may
use, and a tool allowlist says nothing about the place the work
happens: the boundary of the workspace is a boundary of the place, and
it is the same boundary for every tool that names a path."
  (let ((person (yeah-run-context-answerer context)))
    (lambda (request)
      (yeah-approval-scope-decision
       (let* ((action (plist-get request :action))
              (resource (plist-get request :resource))
              (effect (yeah-perm-effect action resource
                                     (append (yeah-perm-file-rules)
                                             (yeah-run-context-rules context)))))
         (cond
          ((yeah-run-context--outside-p context request)
           (cond
            ((yeah-run-context--names-path-p context request)
             (list :effect :allow :reply :once))
            (person
             (yeah-run-context--answer context request person))
            (t
             (list :effect :deny :reply :reject
                   :reason (format "the path %s is outside the workspace %s"
                                   (yeah-run-context--path-of request)
                                   (yeah-run-context-root context))))))
          ((eq effect 'allow)
           (list :effect :allow :reply :once))
          ((eq effect 'deny)
           (list :effect :deny :reply :reject
                 :reason (format "the rules deny %s on %s" action resource)))
          (t
           (if person
               (or (yeah-approval-no-question-decision request)
                   (yeah-run-context--answer context request person))
             (list :effect :deny :reply :reject
                   :reason (format "the rules ask about %s on %s and nobody answers"
                                   action resource))))))
       yeah-run--carrier))))

(defun yeah-run-context-start (context prompt)
  "Start the run of CONTEXT with PROMPT and return the turn.

The transport, the answerer, the budget, the deadline and the frozen
input all come from CONTEXT: the kernel is told once, and the run owns
the rest."
  (when (yeah-run-context-cancelled context)
    (signal 'user-error
            (list "yeah-run-context-start: the run was cancelled before it started")))
  (yeah-debug--arm-for-run)
  (let ((turn (condition-case err
                 (yeah-turn-run
                  (yeah-run-context-session context)
                  prompt
                  (yeah-run-context-transport context)
                  (yeah-run-context-policy context)
                  (yeah-run-context-budget context)
                  (yeah-run-context-max-nudges context)
                  (lambda (finished)
                    (unwind-protect
                        (when-let* ((done (yeah-run-context-on-done context)))
                          (funcall done finished))
                      (yeah-debug--disarm-for-run)))
                  (yeah-run-context-steer-source context)
                  (yeah-run-context-input context)
                  (yeah-run-context-deadline context)
                  (yeah-run-context-tools-registry context))
               (error (yeah-debug--disarm-for-run)
                      (signal (car err) (cdr err))))))
    (setf (yeah-run-context-turn context) turn)
    turn))

(defun yeah-run-context-cancel (context &optional reason)
  "Cancel the run of CONTEXT because of REASON.
Return non-nil when a running turn was cancelled.  The context stays
cancelled: a cancelled run is not restarted."
  (setf (yeah-run-context-cancelled context) t)
  (if-let* ((turn (yeah-run-context-turn context)))
      (yeah-turn-cancel turn reason)
    nil))

(defun yeah-run-context-cancelled-p (context)
  "Return non-nil when the run of CONTEXT was cancelled."
  (and (yeah-run-context-cancelled context) t))

(provide 'yeah-run)
;;; yeah-run.el ends here

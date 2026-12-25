;;; yeah-perm.el --- the permission rule system -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The agent consults this module before invoking a tool.  A rule combines
;; an action string, a resource string and an effect (`allow', `deny', `ask').
;; Actions match exactly, or by the literal wildcard "*"; resources match
;; exactly or by the literal wildcard "*".  The last matching rule wins, and
;; no match defaults to `ask'.
;; Deny/ask signal `user-error'; callers such as approvals convert these to
;; decisions.
;;
;; Public operations construct/add/list rules, evaluate a query and record a
;; runtime decision.  An allow/always answer adds a persistent rule.  Other
;; decisions use `yeah-perm--session-log-fn' when installed; without that
;; hook the current implementation returns the decision plist unchanged.
;;
;; The global ruleset is the persistent policy of the person.  A run may
;; carry its own rules — `yeah-run-context' in `lib/yeah-run.el' does — and
;; `yeah-perm-effect' and `yeah-perm-evaluate' accept them as an argument,
;; so two runs in one Emacs do not share one truth.
;;
;; The profiles ask by the declaration of the tool and not by a list of
;; names: the tools that change the world are the tools that declare a
;; risk other than `read' (`lib/yeah-risk.el'), and a tool that declares
;; no risk changes the world as far as the rule knows.
;;
;; The SCOPE of a rule says where the rule lives, and the CARRIER of a
;; scope is what holds it: the rules of a run live in the run, the rules
;; of a session live in the session, the rules of a project live in the
;; file of the project (`.yeah/rules.json' of the project) and the rules
;; of the user live in the file of the user (`rules.json' of the
;; configuration of the user).  The correspondence between a scope and
;; its carrier is written in one place (`yeah-perm--carriers'), and the
;; paths of the files come from one place as well.
;;
;; A rule that is written into a carrier is read back from it when the
;; permission is computed: a rule that is saved and never read is a
;; rule that does not exist.  A file that cannot be read is a refusal
;; that names the file and the reason, and not a silence.
;;
;; The rules of the process are not a carrier: they are the rules that
;; the Emacs holds in its memory, and they are the freshest.  They are
;; taken back by `yeah-perm-rules-reset-for-test', and the rules that
;; the process wrote into a carrier are taken back with them: a test
;; does not leave a rule in the file of the person.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'yeah-risk)

(defgroup yeah-perm nil
  "The Yeah permission rule system."
  :group 'yeah)

(defvar yeah-perm--rules nil
  "Current global permission rules in registration order, newest last.
Run-scoped rules replace this global set in the placement stage.")

(defvar yeah-perm--written nil
  "The rules this process wrote into the carriers that keep them in a file.
Each element is a cons (FILE . RULE): the file the rule was written into
and the rule that was written there.  The rules of the process are taken
back by `yeah-perm-rules-reset-for-test', and only the rules that the
process wrote are taken back: a rule that was in the file before is left
where it is.")

(defvar yeah-perm--created nil
  "The files of the carriers that this process created.
Each element is a file that was not there before the process wrote a rule
into it.  A file that this process created and that holds no rule any
more is taken away when the rules of the process are reset.")

(defvar yeah-perm--session-log-fn nil
  "Optional function that records a session-scoped decision.
It receives `(:action ACT :resource RES :reply REPLY :save SAVE)'.  When nil,
`yeah-perm-record-decision' returns that decision plist unchanged.")

(defconst yeah-perm--effects '(allow deny ask)
  "The three effect symbols recognised by the permission system.")

(defconst yeah-perm--scopes
  '(:once :run :session :project :global)
  "The scopes a permission answer may name.
`once' is this call, `run' the rules of the run, `session' the rules of
the session, `project' the rules of the project and `global' the rules
of the user.  This is the one place the scopes are written: every
other place asks for them here and never writes the list again.")

(declare-function yeah-product-project-root "yeah-product" ())

;;;; Where the rules live

(defun yeah-perm--project-root ()
  "Return the root of the project whose rules are read.
The product layer knows the root of the project (`yeah-product-project-root')
and the kernel asks it when the product layer is loaded.  A kernel that
runs without the product layer stands in the directory of the process."
  (if (fboundp 'yeah-product-project-root)
      (yeah-product-project-root)
    (file-truename default-directory)))

(defvar yeah-perm-config-home nil
  "The directory that holds the configuration of the user.
The directory is this one when it is set, and the one of
`XDG_CONFIG_HOME' otherwise -- the one of the home directory when the
variable of the environment is not set either.  A check that must not
touch the machine of the person binds this to a directory of its own:
the rules of the check live there and not in the file of the user.")

(defun yeah-perm--config-home ()
  "Return the directory of the user's permission configuration.
The directory is the one of `yeah-perm-config-home' when that variable is
set, and the one of `XDG_CONFIG_HOME' otherwise -- the one of the home
directory when the variable of the environment is not set either."
  (cond
   (yeah-perm-config-home
    (expand-file-name yeah-perm-config-home))
   ((let ((xdg (getenv "XDG_CONFIG_HOME")))
      (and xdg (not (string= xdg ""))))
    (expand-file-name (getenv "XDG_CONFIG_HOME")))
   (t
    (expand-file-name ".config" (getenv "HOME")))))

(defun yeah-perm--project-rules-file ()
  "Return the file of the project's permission rules.
The file is the `rules.json' of the `.yeah' directory of the project."
  (expand-file-name ".yeah/rules.json" (yeah-perm--project-root)))

(defun yeah-perm--user-rules-file ()
  "Return the file of the user's permission rules.
The file is the `rules.json' of the `yeah' directory of the
configuration of the user."
  (expand-file-name "yeah/rules.json" (yeah-perm--config-home)))

(defconst yeah-perm--carriers
  '((:once once "the scope of the call itself" nil)
    (:run run "the rules of the run" nil)
    (:session session "the rules of the session" nil)
    (:project project "the rules of the project" yeah-perm--project-rules-file)
    (:global global "the rules of the user" yeah-perm--user-rules-file))
  "The four things a rule names: scope, carrier, rules, and file.

Every scope of the dictionary has exactly one carrier, and the
correspondence between a scope and its carrier lives here and nowhere
else: a path asks for the scope of its carrier and never writes the
table again.  The fourth element of an entry is the function that
returns the file of the carrier, and nil when the carrier keeps its
rules in the memory of the path that owns it: the rules of a run live
in the run and the rules of a session live in the session.

The scope `once' is the scope of the call itself: it holds no rule,
and a rule that carries it is refused by name.  The scopes are written
from the most specific one to the broadest one, and the rules are
collected the other way around, because the last matching rule wins.")

;;;; Scopes and rules

(defun yeah-perm--effect-p (x)
  "Non-nil if X is one of the three effect symbols."
  (memq x yeah-perm--effects))

(defun yeah-perm-scopes ()
  "Return the canonical scopes a permission answer may name."
  yeah-perm--scopes)

(defun yeah-perm-scope-p (scope)
  "Return non-nil when SCOPE is one of the canonical scopes."
  (and (memq scope yeah-perm--scopes) t))

(defun yeah-perm-scope-name (scope)
  "Return the plain name of SCOPE, without its colon.
The name is the way a scope is written into a record: the journal and the
interface spell the scope the same way, and the spelling is made here."
  (if (symbolp scope)
      (let ((name (symbol-name scope)))
        (if (string-prefix-p ":" name) (substring name 1) name))
    (format "%S" scope)))

(defun yeah-perm--carrier-entry (scope)
  "Return the entry of the rules table for SCOPE, or nil."
  (seq-find (lambda (candidate) (eq (nth 0 candidate) scope))
            yeah-perm--carriers))

(defun yeah-perm-scope-of-carrier (carrier)
  "Return the scope the rules of CARRIER hold, or nil.
CARRIER is the name of a holder of rules: `once', `run', `session',
`project' or `global'."
  (let ((entry (seq-find (lambda (candidate) (eq (nth 1 candidate) carrier))
                          yeah-perm--carriers)))
    (and entry (nth 0 entry))))

(defun yeah-perm-carrier-of-scope (scope)
  "Return the carrier of the rules of SCOPE, or nil when there is none.
The answer says what the carrier is, so that a refusal can say why."
  (let ((entry (yeah-perm--carrier-entry scope)))
    (and entry (nth 2 entry))))

(defun yeah-perm--rule-p (rule)
  "Non-nil if RULE is a valid rule plist."
  (and (consp rule)
       (stringp (plist-get rule :action))
       (> (length (plist-get rule :action)) 0)
       (stringp (plist-get rule :resource))
       (yeah-perm--effect-p (plist-get rule :effect))))

(defun yeah-perm-rule-make (action resource effect &optional scope)
  "Build a permission rule plist.
ACTION and RESOURCE are strings (RESOURCE may be `\"*\"' as a
wildcard). EFFECT is one of the symbols `allow', `deny', `ask'.
SCOPE, when given, is the canonical scope the rule belongs to: the scope
says where the rule lives.  A rule without a scope keeps the meaning it
had -- it holds where it is written.
The returned plist has shape
`(:action ACTION :resource RESOURCE :effect EFFECT)' and carries
`:scope SCOPE' when a scope was given.
Signals `user-error' on a malformed argument."
  (unless (stringp action)
    (signal 'user-error
            (list (format "yeah-perm-rule-make: action must be a string, got %S"
                          (type-of action)))))
  (unless (stringp resource)
    (signal 'user-error
            (list (format "yeah-perm-rule-make: resource must be a string, got %S"
                          (type-of resource)))))
  (unless (yeah-perm--effect-p effect)
    (signal 'user-error
            (list (format "yeah-perm-rule-make: effect must be allow/deny/ask, got %S"
                          effect))))
  (unless (or (null scope) (yeah-perm-scope-p scope))
    (signal 'user-error
            (list (format "yeah-perm-rule-make: scope must be one of %S, got %S"
                          yeah-perm--scopes scope))))
  (append (list :action action :resource resource :effect effect)
          (when scope (list :scope scope))))

(defvar yeah-perm--grant-count nil
  "The cached number of allow rules that stand, or nil when it is unknown.
The writers of the rules drop the cache and the mode line reads it:
the pulse of a run redraws often, and reading the files of the
carriers that often would make the policy of the person the price of
every redraw.  A file that changed outside this Emacs leaves the
number stale until the rules are written here again -- the ledger
itself reads the rules every time it opens.")

(defun yeah-perm-grants-invalidate ()
  "Drop the cached count of the grants: the next reader counts again.
Every writer of the rules calls it, and a module outside this one that
changes what stands calls it too, by this name: the ledger used to
assign the variable of the cache itself -- the rules of the permissions
leaked through a global of another module."
  (setq yeah-perm--grant-count nil))

(defun yeah-perm-rules-add (rule)
  "Append RULE to the current agent's permission ruleset.
Returns RULE.  Signals `user-error' if RULE is malformed."
  (unless (yeah-perm--rule-p rule)
    (signal 'user-error
            (list (format "yeah-perm-rules-add: malformed rule %S" rule))))
  (setq yeah-perm--rules (append yeah-perm--rules (list rule)))
  (yeah-perm-grants-invalidate)
  rule)

(defun yeah-perm-rules-list ()
  "Return the rules of the process in registration order.
The rules of the process are the rules that the Emacs holds in its
memory.  They are not the carrier of a scope: the scope `global' is the
file of the user.  The rules that decide for the person are the rules
of the process and the rules of the carriers that keep their rules in
a file (`yeah-perm-effective-rules')."
  yeah-perm--rules)

;;;; Profiles

(defun yeah-perm--refusal-cause ()
  "Return the cause of the refusal of the rule, as a string.
The cause is the error of the load of the registry of the tools, and it is
named here: a refusal that does not name its cause is a refusal that the
person cannot act on.  The answer is the empty string when there is no cause
to name."
  (let ((failure (yeah-risk-failure)))
    (if failure
        (format ": %s: %s" (car-safe failure) (error-message-string failure))
      "")))

(defun yeah-perm--mutating-tools ()
  "Return the names of the tools that change the world.
The set is computed from the declarations of the tools (`lib/yeah-risk.el')
and not from a list of names: a tool that says that it changes the world
is in the set, and a tool that declares no risk at all is in the set too,
because a risk that is not known changes the world.

The declarations must be known.  A profile that cannot name the tools that
change the world would allow all of them, and a rule that allows what it
does not know is not a rule.  The refusal names the cause of the missing
declarations, so that the person can act on the cause and not only on the
refusal."
  (unless (yeah-risk--known-p)
    (signal 'user-error
            (list (format "yeah-perm: the risks of the tools are not known: the registry of the tools is not loaded%s"
                          (yeah-perm--refusal-cause)))))
  (yeah-risk-mutating-tools))

(defun yeah-perm-profiles ()
  "Return the names of the permission profiles."
  '("plan" "workspace" "build" "auto"))

(defun yeah-perm-profile (name)
  "Return the rules of the permission profile NAME, or nil.

`plan' denies the tools that change the world: the agent may look, but
not touch.  `workspace' asks for them, but the route that carries the
profile may turn one affirmative answer into a workspace-wide grant;
the profile itself asks on every call and decides nothing else.
`build' asks for them: the person decides each one, and the profile
decides nothing else.  `auto' allows them: there is nobody to ask, and
the mode says so before anybody is asked.  A profile is a mode of work,
not a policy of the person, so its rules are not added to the
persistent ruleset.

The rule asks by the declaration of the tool and not by a list of names:
the tools that change the world are the tools that declare a risk other
than `read', and a tool that declares no risk is one of them."
  (pcase name
    ("plan" (append
             (mapcar (lambda (tool) (yeah-perm-rule-make tool "*" 'deny))
                     (yeah-perm--mutating-tools))
             ;; The plan is a mode of work, and the mode decides: the
             ;; tools of looking are allowed without a question, not left
             ;; to a side channel of safe reads.  A plan mode in which
             ;; `read' or `todo_add' asks is a plan mode that plans
             ;; nothing -- the live session of 2026-12-03 died of that.
             (mapcar (lambda (tool) (yeah-perm-rule-make tool "*" 'allow))
                     (yeah-risk-analysis-tools))))
    ("workspace" (mapcar (lambda (tool) (yeah-perm-rule-make tool "*" 'ask))
                         (yeah-perm--mutating-tools)))
    ("build" (mapcar (lambda (tool) (yeah-perm-rule-make tool "*" 'ask))
                     (yeah-perm--mutating-tools)))
    ("auto" (list (yeah-perm-rule-make "*" "*" 'allow)))
    (_ nil)))

(defun yeah-perm-rules-append (rules rule)
  "Return RULES with RULE appended, without touching the global ruleset.
RULE must be a valid rule plist.  This is how a run keeps rules of its
own: the run asks with its own list, the person answers with the
global one."
  (unless (yeah-perm--rule-p rule)
    (signal 'user-error
            (list (format "yeah-perm-rules-append: malformed rule %S" rule))))
  (append rules (list rule)))

;;;; Rules on disk

(defun yeah-perm--rule->json (rule)
  "Return RULE as the JSON object of a rules file.
The object carries the action, the resource, the effect and the scope:
a rule in a file says where it lives.  The effect and the scope are
spelled as the words the kernel uses for them."
  (list :action (plist-get rule :action)
        :resource (plist-get rule :resource)
        :effect (symbol-name (plist-get rule :effect))
        :scope (yeah-perm-scope-name (plist-get rule :scope))))

(defun yeah-perm--rule-from-json (object file)
  "Return the rule in the JSON object OBJECT, or refuse.
FILE is the file the object was read from: the refusal names it, and it
names the reason as well."
  (unless (and (listp object)
               (stringp (plist-get object :action))
               (stringp (plist-get object :resource))
               (stringp (plist-get object :effect))
               (stringp (plist-get object :scope)))
    (signal 'user-error
            (list (format "yeah-perm: the rules file %s is broken: %S is not a rule"
                          file object))))
  (let* ((effect-name (plist-get object :effect))
         (scope-name (plist-get object :scope)))
    (unless (member effect-name (mapcar #'symbol-name yeah-perm--effects))
      (signal 'user-error
              (list (format "yeah-perm: the rules file %s is broken: %S is not an effect of the rules"
                            file effect-name))))
    (unless (member scope-name (mapcar #'yeah-perm-scope-name yeah-perm--scopes))
      (signal 'user-error
              (list (format "yeah-perm: the rules file %s is broken: %S is not a scope"
                            file scope-name))))
    (list :action (plist-get object :action)
          :resource (plist-get object :resource)
          :effect (intern effect-name nil)
          :scope (intern (concat ":" scope-name) nil))))

(defun yeah-perm--read-rules-file (file)
  "Return the rules in FILE, or nil when there is no file.
A file that is not there is a file of no rules and not an error.  A
file that cannot be read is a refusal that names the file and the
reason: a rule that cannot be read is never ignored."
  (if (not (file-exists-p file))
      nil
    (let* ((text (condition-case err
                     (with-temp-buffer
                       (insert-file-contents file)
                       (buffer-string))
                   (error
                    (signal 'user-error
                            (list (format "yeah-perm: the rules file %s cannot be read: %s"
                                          file (error-message-string err)))))))
           (parsed (condition-case err
                       (json-parse-string text :object-type 'plist :array-type 'list)
                     (error
                      (signal 'user-error
                              (list (format "yeah-perm: the rules file %s is broken: %s"
                                            file (error-message-string err))))))))
      (unless (listp parsed)
        (signal 'user-error
                (list (format "yeah-perm: the rules file %s is broken: it does not hold a list of rules"
                              file))))
      (mapcar (lambda (object) (yeah-perm--rule-from-json object file)) parsed))))

(defun yeah-perm--rules->json (rules)
  "Return RULES as the text of a rules file.
The text is an array of objects, one rule per line: the file is read by
a person as well as by the kernel."
  (if (null rules)
      "[]"
    (concat "[\n  "
            (string-join (mapcar (lambda (rule)
                                   (json-serialize (yeah-perm--rule->json rule)))
                                 rules)
                         ",\n  ")
            "\n]")))

(defun yeah-perm--write-rules-file (file rules)
  "Write RULES into FILE and return FILE.
The file is written atomically: the rules go into a temporary file of
the same directory and the temporary file takes the place of the file.
A reader of the file never sees half of it."
  (let* ((directory (file-name-directory file))
         (temporary nil))
    (make-directory directory t)
    (setq temporary (make-temp-file (expand-file-name "yeah-rules-" directory)))
    (unwind-protect
        (progn
          (with-temp-file temporary
            (insert (yeah-perm--rules->json rules) "\n"))
          (rename-file temporary file t))
      (when (file-exists-p temporary)
        (delete-file temporary)))))

(defun yeah-perm-file-rules ()
  "Return the rules of the carriers that keep their rules in a file.
The broadest carrier comes first: the last matching rule wins, and the
rules of a project are narrower than the rules of the user.
A file that is broken is a refusal that names the file: a rule that
cannot be read is never ignored."
  (let ((rules nil))
    (dolist (entry (reverse yeah-perm--carriers))
      (when-let* ((file (nth 3 entry)))
        (setq rules (append rules (yeah-perm--read-rules-file (funcall file))))))
    rules))

(defun yeah-perm-effective-rules ()
  "Return the rules that decide for the person.
The rules of the carriers that keep their rules in a file come first:
they are the standing policy of the user and of the project.  The
rules of the process come last: they are the rules that the Emacs
holds in its memory, and they are the freshest."
  (append (yeah-perm-file-rules) (yeah-perm-rules-list)))

(defun yeah-perm-grants ()
  "Return the allow rules that stand now, with the carrier of each.
Every element is a plist that carries the rule under `:rule' and the
name of the carrier that holds it under `:origin': `global' and
`project' are the files of the user and of the project, and `process'
is the memory of this Emacs.  The order follows the effective rules:
the broadest carrier first, the freshest last."
  (append
   (let ((grants nil))
     (dolist (entry (reverse yeah-perm--carriers))
       (when-let* ((file-fn (nth 3 entry)))
         (let ((origin (yeah-perm-scope-name (nth 0 entry))))
           (dolist (rule (yeah-perm--read-rules-file (funcall file-fn)))
             (when (eq (plist-get rule :effect) 'allow)
               (push (list :origin origin :rule rule) grants))))))
     (nreverse grants))
   (mapcar (lambda (rule) (list :origin "process" :rule rule))
           (seq-filter (lambda (rule) (eq (plist-get rule :effect) 'allow))
                       (yeah-perm-rules-list)))))

(defun yeah-perm-grants-count ()
  "Return the number of allow rules that stand now.
The number is cached (`yeah-perm--grant-count'): the writers of the
rules drop the cache, and an unknown number is computed once and
held.  The cache is the price of a mode line that redraws often
without reading a file on every redraw."
  (or yeah-perm--grant-count
      (setq yeah-perm--grant-count (length (yeah-perm-grants)))))

(defun yeah-perm--retract-split (rules action resource)
  "Split RULES around the allow rules of ACTION and RESOURCE.
A rule is retracted when it allows, when its action is ACTION and
when its resource is RESOURCE -- or any resource, when RESOURCE is
nil.  Deny rules never move: this road takes back what it gave, and a
refusal is a decision the person made as well.  Return a plist of
`:retracted' and `:kept'."
  (let ((retracted nil)
        (kept nil))
    (dolist (rule rules)
      (if (and (eq (plist-get rule :effect) 'allow)
               (equal action (plist-get rule :action))
               (or (null resource)
                   (equal resource (plist-get rule :resource))))
          (push rule retracted)
        (push rule kept)))
    (list :retracted (nreverse retracted) :kept (nreverse kept))))

(defun yeah-perm-rules-retract (action &optional resource origin)
  "Take back the allow rules of ACTION from the carriers that hold them.
RESOURCE, when given, narrows the retract to the rules of that one
resource; nil takes every resource of the action.  ORIGIN, when given,
names the one carrier to take them from, by the name a grant reports
\(`yeah-perm-grants'): `global', `project' or `process'; nil takes them
from every carrier at once.  The rules of the process leave the memory
of this Emacs, and the rules of the files of the project and of the
user are written back without them, atomically, through the road every
writer uses.  Deny rules are never touched.

Return the rules that were taken back, each as a plist of
`yeah-perm-grants' -- the rule and the carrier it came from.  Signals
`user-error' on an ACTION that is not a string, on a RESOURCE that is
neither a string nor nil, on an ORIGIN no carrier answers to, and when
a rules file cannot be read: a rule that cannot be read is never
ignored.

The retract reads before it moves: every carrier is read and the rules
to take back are named first, and a file that cannot be read stops the
retract before a single rule has moved.  The first version of this
function emptied the rules of the process before it read the first
file, so a broken file left the retract half done -- the grant of the
process gone, the grant of the file standing.  A file that cannot be
written still stops the retract midway and names the file: that
failure is the disk, and it is not hidden.

ORIGIN is the road of the ledger: a row there is one grant in one
carrier, and the row takes back that grant and no other.  The first
version knew every carrier or none, so the grant of the project and
the grant of the user of one action left together."
  (unless (stringp action)
    (signal 'user-error
            (list (format "yeah-perm-rules-retract: ACTION must be a string, got %S"
                          (type-of action)))))
  (unless (or (null resource) (stringp resource))
    (signal 'user-error
            (list (format "yeah-perm-rules-retract: RESOURCE must be a string or nil, got %S"
                          (type-of resource)))))
  (unless (or (null origin) (member origin (yeah-perm--origins)))
    (signal 'user-error
            (list (format "yeah-perm-rules-retract: ORIGIN must be one of %s or nil, got %S"
                          (string-join (yeah-perm--origins) ", ")
                          origin))))
  (let* ((from-process (or (null origin) (equal origin "process")))
         ;; The first phase reads every carrier that is named and keeps
         ;; a file, and names the rules it would lose.  Nothing has
         ;; moved yet.
         (split (if from-process
                    (yeah-perm--retract-split (yeah-perm-rules-list)
                                              action resource)
                  (list :retracted nil :kept (yeah-perm-rules-list))))
         (plans
          (mapcar
           (lambda (entry)
             (list :origin (yeah-perm-scope-name (nth 0 entry))
                   :file (funcall (nth 3 entry))
                   :split (yeah-perm--retract-split
                           (or (yeah-perm--read-rules-file
                                (funcall (nth 3 entry)))
                               nil)
                           action resource)))
           (seq-filter (lambda (entry)
                         (and (nth 3 entry)
                              (or (null origin)
                                  (equal origin
                                         (yeah-perm-scope-name (nth 0 entry))))))
                       (reverse yeah-perm--carriers))))
         (retracted (mapcar (lambda (rule) (list :origin "process" :rule rule))
                            (plist-get split :retracted))))
    ;; The second phase moves what the first one named.  Every read is
    ;; behind us here, so the rules move together or not at all.
    (yeah-perm-grants-invalidate)
    (setq yeah-perm--rules (plist-get split :kept))
    (dolist (plan plans)
      (when (plist-get (plist-get plan :split) :retracted)
        (yeah-perm--write-rules-file (plist-get plan :file)
                                     (plist-get (plist-get plan :split) :kept))
        (setq retracted
              (append retracted
                      (mapcar (lambda (rule)
                                (list :origin (plist-get plan :origin)
                                      :rule rule))
                              (plist-get (plist-get plan :split) :retracted))))))
    retracted))

(defun yeah-perm--origins ()
  "Return the names of the carriers a grant reports.
The memory of this Emacs is one of them, and every carrier that keeps
its rules in a file is another.  The names come from the one table of
the carriers: a list written here again would be a second spelling of
the scopes."
  (cons "process"
        (mapcar (lambda (entry) (yeah-perm-scope-name (nth 0 entry)))
                (seq-filter (lambda (entry) (nth 3 entry))
                            yeah-perm--carriers))))

(defun yeah-perm-rule-store (rule &optional carrier store)
  "Store RULE in the carrier of the scope that RULE carries.
CARRIER is the carrier of the path that stores the rule, and STORE is
the function that stores a rule in it.  A carrier that keeps its rules
in a file is written here.
A scope that has no carrier, a scope that holds no rule and a scope
whose carrier the path does not hold, are refused by name: the rule is
never written into the carrier of another scope.  Return RULE."
  (yeah-perm-grants-invalidate)
  (let* ((scope (plist-get rule :scope))
         (entry (yeah-perm--carrier-entry scope)))
    (cond
     ((null entry)
      (signal 'user-error
              (list (format "yeah-perm-rule-store: the scope %s has no carrier: nothing holds the rules of that scope"
                            scope))))
     ((eq scope :once)
      ;; The scope of the call itself holds no rule: a rule that carries
      ;; it would live nowhere, and a rule that lives nowhere is not a
      ;; rule.
      (signal 'user-error
              (list (format "yeah-perm-rule-store: the scope once holds no rule: it is the scope of the call itself"))))
     ((nth 3 entry)
      (let ((file (funcall (nth 3 entry))))
        (let ((rules (yeah-perm--read-rules-file file)))
          (unless (member rule rules)
            ;; The file is written only when the rule is not there yet:
            ;; a carrier that already holds the rule is left as it is.
            (unless (file-exists-p file)
              (push file yeah-perm--created))
            (push (cons file rule) yeah-perm--written)
            (yeah-perm--write-rules-file file (append rules (list rule))))))
      rule)
     ((and carrier store (eq (nth 1 entry) carrier))
      (funcall store rule))
     (t
      (signal 'user-error
              (list (format "yeah-perm-rule-store: the scope %s has no carrier here: %s"
                            scope (nth 2 entry))))))))

(defun yeah-perm--forget-written-rules ()
  "Take back the rules that this process wrote into the carriers.
Only the rules that this process wrote are taken back: a rule that was
in the file before is left where it is.  A file that this process created
and that holds no rule any more is taken away.  A file that cannot be
read is left alone: the reset of the tests never dies."
  (dolist (entry yeah-perm--written)
    (let ((file (car entry))
          (rule (cdr entry)))
      (condition-case nil
          (let ((rules (yeah-perm--read-rules-file file)))
            (when (member rule rules)
              (let ((rest (delete rule rules)))
                (if (and (null rest) (member file yeah-perm--created))
                    (delete-file file)
                  (yeah-perm--write-rules-file file rest)))))
        (error nil))))
  (setq yeah-perm--written nil)
  (setq yeah-perm--created nil))

(defun yeah-perm-rules-reset-for-test ()
  "Drop every rule; for the test only.
Not exported; documented here so test authors can find it.
Matches the convention used by `yeah-emcp--reset-for-test' and
`yeah-tools-reset-for-test'.
The rules that this process wrote into the carriers that keep their rules
in a file are taken back as well: a test that leaves a rule in the file
of the user has changed the machine of the person, and a test does not
change the machine of the person."
  (yeah-perm--forget-written-rules)
  (yeah-perm-grants-invalidate)
  (setq yeah-perm--rules nil))

;;;; Evaluation

(defun yeah-perm--rule-matches-p (rule action resource)
  "Non-nil if RULE matches a query `(ACTION RESOURCE)'.
A rule matches when its action is exactly ACTION **or** the literal
wildcard `\"*\"', and its resource is exactly RESOURCE **or** the literal
wildcard `\"*\".  The wildcard of the action is the rule of the profile
that speaks about every action at once; a rule of the person that names
an action names one action."
  (declare (pure t) (side-effect-free t))
  (and (or (string= action (plist-get rule :action))
           (string= "*" (plist-get rule :action)))
       (or (string= resource (plist-get rule :resource))
           (string= "*" (plist-get rule :resource)))))

(defun yeah-perm-effect (action resource &optional rules)
  "Return the effect RULES give for `(ACTION RESOURCE)'.

RULES defaults to the rules that decide for the person: the rules of
the process and the rules of the carriers that keep their rules in a
file (`yeah-perm-effective-rules').  The effect is one of `:allow',
`:deny' or `:ask'.  The last matching rule wins, and no match means
`:ask'.  This is the query without the signal: a caller that has
somewhere else to ask asks there."
  (let* ((rules (or rules (yeah-perm-effective-rules)))
          ;; The evaluation of the living Emacs is the meta-capability:
          ;; a wildcard -- the allow-everything of a profile or of a
          ;; generous person -- never opens it, and only a rule that
          ;; names the action exactly does.  The filter lives here, so
          ;; every road of the decision -- the standing rules, the
          ;; profile, the evaluate -- asks the same question.
          ;;
          ;; A refusal stands however wide it is written.  The filter
          ;; drops a wide ALLOW and nothing else: the first version kept
          ;; the rules that named the action exactly and dropped every
          ;; other rule, so `deny * *' -- the person who refused
          ;; everything -- refused the living Emacs not at all, and the
          ;; call asked instead of being refused.
          (rules (if (equal action "eval")
                     (seq-filter (lambda (rule)
                                   (or (not (eq (plist-get rule :effect) 'allow))
                                       (equal "eval" (plist-get rule :action))))
                                 rules)
                   rules)))
    (let ((last-match nil)
          (rule nil)
          (rest rules))
    (while rest
      (setq rule (car rest))
      (when (yeah-perm--rule-matches-p rule action resource)
        (setq last-match rule))
      (setq rest (cdr rest)))
    (if last-match
        (plist-get last-match :effect)
        'ask))))

(defun yeah-perm-evaluate (action resource &optional rules)
  "Evaluate `(ACTION RESOURCE)' against the current ruleset.
RULES may name another ruleset; the current global one is used when it
is nil.  Scans the rule list in registration order; the **last**
matching rule wins.  Returns `:allow' on the happy path.
On `:deny', raises `(user-error \"deny: <action> on <resource>\")'.
On `:ask', raises `(user-error \"ask: <action> on <resource>\")'.
When no rule matches, the default effect is `:ask'.

The matching algorithm is documented at the top of this file."
  (pcase (yeah-perm-effect action resource rules)
    ('allow :allow)
    ('deny
     (signal 'user-error
             (list (format "deny: %s on %s" action resource))))
    ('ask
     (signal 'user-error
             (list (format "ask: %s on %s" action resource))))
    (_
     (signal 'user-error
             (list (format "the rules say %s on %s" action resource))))))

(defun yeah-perm-record-decision (action resource reply save)
  "Record a runtime decision for `(ACTION RESOURCE)'.
REPLY is one of `allow', `deny', `ask'.  SAVE is nil for
session-only, the symbol `always' to persist.

When REPLY is `allow' and SAVE is `always', add an allow rule through
`yeah-perm-rules-add'.  Otherwise pass the decision to
`yeah-perm--session-log-fn' when installed, or return its plist unchanged
when no session-log hook is configured."
  (unless (stringp action)
    (signal 'user-error
            (list (format "yeah-perm-record-decision: action must be a string, got %S"
                          (type-of action)))))
  (unless (stringp resource)
    (signal 'user-error
            (list (format "yeah-perm-record-decision: resource must be a string, got %S"
                          (type-of resource)))))
  (unless (yeah-perm--effect-p reply)
    (signal 'user-error
            (list (format "yeah-perm-record-decision: reply must be allow/deny/ask, got %S"
                          reply))))
  (unless (or (null save) (eq save 'always))
    (signal 'user-error
            (list (format "yeah-perm-record-decision: save must be nil or `always', got %S"
                          save))))
  (if (and (eq reply 'allow) (eq save 'always))
      (yeah-perm-rules-add
       (yeah-perm-rule-make action resource 'allow))
    (let ((decision (list :action action
                          :resource resource
                          :reply reply
                          :save save)))
      (if yeah-perm--session-log-fn
          (funcall yeah-perm--session-log-fn decision)
        decision))))

(provide 'yeah-perm)
;;; yeah-perm.el ends here

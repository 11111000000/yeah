;;; yeah-tools.el --- the in-process tool registry -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The Yeah agent loop calls "tools" by name.  The tools themselves
;; are plain Elisp functions, registered against a name and a
;; declared `:input' shape.  This file is the in-process registry
;; the loop dispatches against; it is the **kernel** counterpart to
;; `lib/yeah-emcp.el' (the MCP-server registry).
;;
;; Where `emcp' is for external MCP clients, the tools registry is
;; internal to the loop.  The two registries have the same shape on
;; purpose: a tool that lives in both is registered once in each,
;; and the same handler function serves both sides.
;;
;; Public operations register/unregister/lookup tools and validate and
;; dispatch calls.  Built-in specifications are collected in
;; `lib/yeah-builtins.el'; handlers return structured results from
;; `lib/yeah-result.el' or legacy values accepted at the boundary.

;;; Code:

(require 'cl-lib)
(require 'yeah-builtins)
(require 'yeah-result)
(require 'yeah-risk)

(defgroup yeah-tools nil
  "The Yeah in-process tool registry."
  :group 'yeah)

(defvar yeah-tools--registry (make-hash-table :test 'equal :size 16)
  "Current global table mapping tool names to specification plists.
Each value has shape (:name NAME :description DESC :input PARAMS :handler FN).
Run-scoped registries replace global sharing in the placement stage.")

(defvar yeah-tools--order nil
  "List of tool names in the order they were first registered.
Used by `yeah-tools-names' so the exposed order is stable.")

(defvar yeah-tools--registry-override nil
  "The registry of the current run, or nil for the shared registry.
A run binds this so its tools are its own: a tool one run registers does
not appear in another run, and a tool one run may not use is not
advertised to its model.")

(defvar yeah-tools--order-override nil
  "The registration order of the current run, or nil for the shared one.
The value is a one-element vector holding the order list, so a run that
adds a name updates the snapshot it shares with the run.")

;;;; The registry

(defun yeah-tools--active-registry ()
  "Return the registry of the current run, or the shared one."
  (or yeah-tools--registry-override yeah-tools--registry))

(defun yeah-tools--active-order ()
  "Return the registration order of the current run, or the shared one."
  (if yeah-tools--order-override
      (aref yeah-tools--order-override 0)
    yeah-tools--order))

(defun yeah-tools-snapshot ()
  "Return a registry snapshot for a run of its own.
The snapshot shares the tool specifications (they are immutable) but not
the table or the order, so the run registers and removes its own tools."
  (yeah-tools--ensure-built-ins)
  (cons (copy-hash-table yeah-tools--registry)
        (vector (copy-sequence yeah-tools--order))))

(defmacro yeah-tools-with-registry (snapshot &rest body)
  "Run BODY with the run registry SNAPSHOT (from `yeah-tools-snapshot')."
  (declare (indent 1))
  `(let ((yeah-tools--registry-override (car ,snapshot))
         (yeah-tools--order-override (cdr ,snapshot)))
     ,@body))

(defvar yeah-tools--built-in-p nil
  "Non-nil after `yeah-tools--ensure-built-ins' has run.")

(defsubst yeah-tools--type-check (value type)
  "Non-nil if VALUE matches the declared TYPE symbol."
  (pcase type
    ('string    (stringp value))
    ('integer   (integerp value))
    ('number    (numberp value))
    ('symbol    (symbolp value))
    ('boolean   (booleanp value))
    ;; The type `t' is what a tool of an MCP server declares for a
    ;; parameter whose JSON schema names a type the registry does not
    ;; know (an array, an object): any value the model sends is the
    ;; value the server receives, and the server judges it.
    ('t         t)
    (_          nil)))

(defsubst yeah-tools--string-number (value)
  "Return the number that the string VALUE names, or nil.
The model speaks strings: an argument that names a whole or decimal
number enters the tool as the number it names -- the live run of
2026-12-03 lost four of twelve calls to a string where the schema of
its own sensor wanted a number.  A string that names no number is not
coerced: the type check refuses it by name."
  (when (and (stringp value)
             (string-match-p "\\`-?[0-9]+\\(?:\\.[0-9]+\\)?\\'" value))
    (string-to-number value)))

(defconst yeah-tools--kinds
  '("read" "edit" "delete" "move" "search" "execute" "think" "fetch"
    "switch_mode" "other")
  "The kinds a call of a tool may carry on the wire of ACP.
The list is the vocabulary of the protocol; a tool that declares a kind
outside it is refused by name.")

(defun yeah-tools-kind-known-p (kind)
  "Return non-nil when KIND is a kind of the vocabulary of the protocol.
KIND is a string; a kind that is not a string is not known, and neither
is a kind outside `yeah-tools--kinds'."
  (and (stringp kind)
       (cl-member kind yeah-tools--kinds :test #'equal) t))

(defun yeah-tools--spec-p (spec)
  "Non-nil if SPEC is a valid tool spec plist."
  (and (consp spec)
       (stringp (plist-get spec :name))
       (> (length (plist-get spec :name)) 0)
       (stringp (plist-get spec :description))
       (listp (plist-get spec :input))
       (functionp (plist-get spec :handler))))

(defun yeah-tools-register (spec)
  "Register SPEC in the tools registry and return it.

SPEC is a plist of shape

  (:name NAME :description DESC
   :input ((:name PARAM :type TYPE [:optional t] [:duration t]) ...)
   :handler FN
   [:kind KIND] [:concurrency MODE] [:async t] [:resource RESOURCE]
   [:timeout SECONDS] [:output-limit CHARACTERS])

where NAME is a string, DESC is a string, PARAM is a string, TYPE
is one of `string', `integer', `symbol', `boolean', and FN is a
function.  Required parameters come first; optional ones come last.

Three more fields are optional and say what the tool is and how it runs:

  :kind        the kind of the call of this tool on the wire of ACP:
               `read', `edit', `delete', `move', `search', `execute',
               `think', `fetch', `switch_mode' or `other'.  A client
               renders a call by its kind, and the kind of a tool is a
               fact of the tool and not a guess of its name.  A tool that
               declares no kind has the kind `other'; a tool that declares
               a kind outside this vocabulary is refused by name.

  :risk        the risk the tool carries: `read', `write', `execute' or
               `destroy'.  The risk says whether the tool changes the
               world, and the permission rule asks by that declaration and
               not by the name of the tool: a tool that declares the risk
               `read' changes nothing, and a tool that declares one of
               the other three may change the world.  A tool that declares
               no risk has a risk that is not known, and a risk that is
               not known changes the world: the rule asks about it, and
               the absence of a declaration never makes the rule softer.
               A tool that declares a risk outside this vocabulary is
               refused by name.

  :concurrency  `shared' (the default) or `exclusive'.  A shared tool
                may run alongside the other shared tools of the same
                answer; an exclusive tool runs alone, and everything
                else waits for it.

  :resource     the name of what the tool touches: the files it edits,
                the repository it writes into, the shell it runs in.  The
                resource is a lock: two calls that declare one resource
                never run at the same time, and the lock lasts from the
                start of a call until the call settles.  The field is
                optional, and the lock is switched on by the
                declaration: a tool that declares no resource is never
                held back by another call.  A tool that changes the
                world says what it touches; a tool that only reads
                declares nothing, because it needs no lock.  A resource
                that is not a nonempty string is refused by name.

  :async        non-nil when the handler takes a continuation: it is
                called as (FN ARGS DONE) and calls DONE with the
                result.  A tool that waits — on a process, on a timer —
                says so, and the scheduler does not block on it.

Two more fields are optional and say what the tool may do at once.  They
are the limits of the tool, and the model cannot lift them:

  :timeout      the upper bound of the work that one call of the tool
                may start, in seconds.  The kernel stops waiting for the
                call at that bound and closes it with a failure that
                names the bound.  Only an asynchronous tool may declare
                a timeout: the kernel cannot interrupt the handler of a
                synchronous tool, and a promise it cannot keep is
                refused at the registration.

  :output-limit the upper bound of the output of one call of the tool,
                in characters.  The whole text of an output that does not
                fit goes into a private artifact, and the model reads
                the tail of it.  The limit that applies is the smaller
                of the declared one and the global one
                (`yeah-result-output-limit'): the global limit is a
                ceiling that a declaration cannot raise.  A tool that
                declares no limit works by the global limit.

A parameter of the input that says how long the work may take is marked
with `:duration t'.  A call that asks for a duration longer than the
timeout of the tool is refused by name.

Signals `user-error' if SPEC is malformed, if SPEC declares a kind
outside the vocabulary of the protocol, if SPEC declares a risk outside
the vocabulary of the kernel, if SPEC declares a resource that is not a
nonempty string, if SPEC declares a timeout or an output limit that is
not a positive integer, if SPEC declares a timeout and is not
asynchronous, or if a tool with the same `:name' is already
registered."
  (unless (yeah-tools--spec-p spec)
    (signal 'user-error
            (list (format "yeah-tools-register: malformed spec %S" spec))))
  (let ((name (plist-get spec :name))
        (kind (plist-get spec :kind))
        (risk (plist-get spec :risk))
        (resource (plist-get spec :resource))
        (timeout (plist-get spec :timeout))
        (output-limit (plist-get spec :output-limit)))
    (when (and kind (not (yeah-tools-kind-known-p kind)))
      (signal 'user-error
              (list (format "yeah-tools-register: the tool %S declares the kind %S, which is not in the vocabulary of the protocol"
                             name kind))))
    (when (and risk (not (yeah-risk-known-p risk)))
      (signal 'user-error
              (list (format "yeah-tools-register: the tool %S declares the risk %S, which is not in the vocabulary of the kernel"
                             name risk))))
    (when (and resource
               (not (and (stringp resource) (> (length resource) 0))))
      (signal 'user-error
              (list (format "yeah-tools-register: the tool %S declares the resource %S, which is not a nonempty string"
                             name resource))))
    (when (and (plist-member spec :timeout)
               (not (and (integerp timeout) (> timeout 0))))
      (signal 'user-error
              (list (format "yeah-tools-register: the tool %S declares the timeout %S, which is not a positive integer"
                             name timeout))))
    (when (and (plist-member spec :timeout)
               (not (plist-get spec :async)))
      (signal 'user-error
              (list (format "yeah-tools-register: the tool %S declares the timeout %S, but only an asynchronous tool may declare a timeout"
                             name timeout))))
    (when (and (plist-member spec :output-limit)
               (not (and (integerp output-limit) (> output-limit 0))))
      (signal 'user-error
              (list (format "yeah-tools-register: the tool %S declares the output limit %S, which is not a positive integer"
                             name output-limit))))
    (when (gethash name (yeah-tools--active-registry))
      (signal 'user-error
              (list (format "yeah-tools-register: %S already registered" name))))
    (puthash name spec (yeah-tools--active-registry))
    (if yeah-tools--registry-override
        (unless (member name (aref yeah-tools--order-override 0))
          (aset yeah-tools--order-override 0
                (append (aref yeah-tools--order-override 0) (list name))))
      (unless (member name yeah-tools--order)
        (setq yeah-tools--order (append yeah-tools--order (list name)))))
    spec))

(defun yeah-tools-concurrency (spec)
  "Return the concurrency mode of the tool SPEC: `shared' or `exclusive'.
The default is `shared': a tool that may run alongside the other shared
tools of the same answer.  A tool that writes something nobody else may
touch at the same time declares itself `exclusive'."
  (let ((mode (plist-get spec :concurrency)))
    (if (memq mode '(shared exclusive)) mode 'shared)))

(defun yeah-tools-resource (spec)
  "Return the resource the tool SPEC declares, or nil when it declares none.
The resource is the name of what the tool touches, and it is a lock: two
calls that declare one resource never run at the same time.  A tool that
declares no resource is never held back by another call: the lock is
switched on by the declaration."
  (let ((resource (plist-get spec :resource)))
    (if (and (stringp resource) (> (length resource) 0))
        resource
      nil)))

(defun yeah-tools-timeout (spec)
  "Return the timeout the tool SPEC declares, in seconds, or nil.
The timeout is the upper bound of the work that one call of the tool may
start.  Only an asynchronous tool may declare one: the kernel cannot
interrupt the handler of a synchronous tool, so a promise it cannot keep
is refused at the registration."
  (let ((timeout (plist-get spec :timeout)))
    (if (and (integerp timeout) (> timeout 0))
        timeout
      nil)))

(defun yeah-tools-output-limit (spec)
  "Return the output limit of the tool SPEC, in characters.
The limit is the smaller of the limit the tool declares and the global
limit `yeah-result-output-limit': the global limit is a ceiling that a
declaration cannot raise.  A tool that declares no limit works by the
global limit."
  (let ((declared (plist-get spec :output-limit)))
    (if (and (integerp declared) (> declared 0))
        (min declared yeah-result-output-limit)
      yeah-result-output-limit)))

(defun yeah-tools-unregister (name)
  "Remove the tool registered under NAME.  No-op if absent."
  (when (gethash name (yeah-tools--active-registry))
    (remhash name (yeah-tools--active-registry))
    (if yeah-tools--registry-override
        (aset yeah-tools--order-override 0
              (cl-remove name (aref yeah-tools--order-override 0) :test 'equal))
      (setq yeah-tools--order (cl-remove name yeah-tools--order :test 'equal))))
  nil)

(defun yeah-tools-get (name)
  "Return the spec plist for tool NAME, or nil if absent."
  (gethash name (yeah-tools--active-registry)))

(defun yeah-tools-names ()
  "Return the list of all registered tool names, in registration order."
  (yeah-tools--ensure-built-ins)
  (yeah-tools--active-order))

(defun yeah-tools-kind (name)
  "Return the kind of the tool NAME for the wire.
The kind is what a client needs to render the call: a read, an edit, a
shell.  It is a fact of the tool and not a guess of its name, so a tool
that declares no kind has the kind `other', and so has a name that the
registry does not know."
  (let ((kind (plist-get (yeah-tools-get name) :kind)))
    (if (yeah-tools-kind-known-p kind)
        kind
      "other")))

(defun yeah-tools-risk (name)
  "Return the risk the tool NAME declares, or nil when it declares none.
The risk says whether the tool changes the world, and the permission rule
asks by that declaration and not by the name of the tool.  A tool that
declares no risk has a risk that is not known, and a risk that is not
known changes the world."
  (plist-get (yeah-tools-get name) :risk))

;;;; Arguments of a call

(defun yeah-tools-named-args (name args)
  "Return the arguments ARGS of the tool NAME under the names it declared.
The result is a plist with keyword keys, so that the wire carries the
arguments of a call by their names and not by their places: a client that
looks for `path' or `old_str' finds them.

An optional argument the model did not give is left out: a call that named
no `offset' has no `offset'.  A required argument is always there, even
when it is nil, because a call that did not give it is a call that is
refused.  The values are the JSON-safe ones, so that the wire and the
journal can carry them.

A call whose arguments are not a list has no names: such a call is
refused by the dispatch, and the names of its arguments are not read."
  (let ((spec (yeah-tools-get name)))
    (if (or (null spec)
            (not (listp args)))
        nil
      (let ((params (plist-get spec :input))
            (result nil)
            (index 0))
        (dolist (param params)
          (let ((value (nth index args))
                (optional (plist-get param :optional)))
            (when (or value (not optional))
              (setq result
                    (plist-put result
                               (intern (format ":%s" (plist-get param :name)))
                               (yeah-result-json-safe value))))
            (setq index (1+ index))))
        result))))

(defun yeah-tools--required-count (params)
  "Return the number of required parameters in PARAMS."
  (let ((n 0))
    (dolist (p params)
        (unless (plist-get p :optional)
          (setq n (1+ n))))
    n))

(defun yeah-tools--check-durations (name spec args)
  "Signal a `user-error' for NAME: a duration of ARGS too long for SPEC.
A parameter that the tool declares as a duration (`:duration t') says how
long the work may take.  A call that asks for more than the timeout the
tool declares is refused by name: the registry limits what the model may
ask for, and the model does not lift that limit by asking for more."
  (let ((timeout (yeah-tools-timeout spec)))
    (when timeout
      (let ((params (plist-get spec :input))
            (index 0))
        (dolist (param params)
          (when (plist-get param :duration)
            (let ((value (nth index args)))
              (when (and (integerp value) (> value timeout))
                (signal 'user-error
                        (list (format
                                "yeah-tools-call: %S: the %s of %d seconds is more than the timeout of %d seconds the tool declares"
                                name (plist-get param :name) value timeout))))))
          (setq index (1+ index)))))))

(defun yeah-tools--check-args (name spec args)
  "Signal a `user-error' for NAME unless ARGS fit the input of SPEC.
The count of the arguments, and the type of every one of them, must
match what the tool declared.  This is the gate: a tool is never called
with arguments it did not ask for.  A duration that is longer than the
timeout of the tool is refused as well.  Return the arguments the
handler receives: a string that names a number enters as the number it
names when the tool declared a number or an integer -- the words of the
model and the types of the schema meet at this boundary.  An empty
string in an optional string argument enters as nil, for the same
reason the empty number does: the schema of the catalog marks every
argument, and the model that means absent can only pad the string."
  (let* ((params (plist-get spec :input))
         (req (yeah-tools--required-count params))
         (max (length params))
          (coerced (copy-sequence args))
         (err nil))
    (unless (and (>= (length args) req)
                 (<= (length args) max))
      (signal 'user-error
              (list (format
                      "yeah-tools-call: %S expected %d..%d args, got %d"
                      name req max (length args)))))
    (let ((idx 0))
      (while (and (null err) (< idx (length params)))
        (let* ((p (nth idx params))
               (pname (plist-get p :name))
               (ptype (plist-get p :type))
               (value (nth idx args))
               ;; An empty string in an optional argument is the model's
               ;; way of saying "the default, please": the live session
               ;; of 2026-12-09 spent a refusal on `last=""' -- the rake
               ;; its own quality plan had recorded a day before -- and
               ;; the replay of 2027-01-01 spent its refusals on
               ;; `retry_version=""': the schema of the catalog marks
               ;; every argument, so a model that means absent pads the
               ;; string, and the stale retry of W5 read the padding as
               ;; a second attempt -- an ordinary stale edit answered
               ;; «the retry is spent», and a write of a new file
               ;; refused at all.  The empty string becomes nil, and nil
               ;; passes where the argument is optional.  A required
               ;; string keeps its empty string: there the emptiness can
               ;; be the value (edit replaces old_str with "").
               (named (cond
                       ((and (memq ptype '(string number integer))
                             (stringp value)
                             (string-empty-p (string-trim value))
                             (>= idx req))
                        nil)
                       ((memq ptype '(number integer))
                        (or (yeah-tools--string-number value) value))
                       (t value))))
          (when (not (eq value named))
            (setcar (nthcdr idx coerced) named))
          (when (and named (not (yeah-tools--type-check named ptype)))
            (setq err (format "arg %d (%s) expected %s, got %S"
                              (1+ idx) pname ptype named))))
        (setq idx (1+ idx))))
    (when err
      (signal 'user-error
              (list (format "yeah-tools-call: %S: %s" name err))))
    (yeah-tools--check-durations name spec coerced)
    coerced))

(defun yeah-tools--validate-and-apply (name spec args)
  "Validate ARGS against SPEC for tool NAME, then call the handler.
Returns the handler's result.  Signals `user-error' on count or
type mismatch.  The handler receives the checked arguments -- a string
that names a number arrives as the number it names."
  (apply (plist-get spec :handler)
         (yeah-tools--check-args name spec args)))

;;;; Dispatch

(defun yeah-tools-dispatch (name args &optional done)
  "Run the tool NAME with ARGS and hand the result to DONE.

DONE is called with the result of the tool.  A tool that is not
asynchronous answers at once; a tool that is asynchronous takes the
continuation itself and calls it when it has settled.

The output of the tool is bounded by the limit the tool declares: the
model reads the tail of an output that does not fit, and the whole text
goes into a private artifact.

This is the way into the registry from outside it: the arguments are
checked here, and nowhere else."
  (let ((spec (yeah-tools-get name)))
    (unless spec
      (signal 'user-error
              (list (format "yeah-tools-dispatch: unknown tool name %S" name))))
    (let ((coerced (yeah-tools--check-args name spec args)))
    (let ((limit (yeah-tools-output-limit spec)))
      (if (plist-get spec :async)
          (funcall (plist-get spec :handler) coerced
                   (lambda (result)
                     (let ((bounded (yeah-result-bound result limit)))
                       (when done (funcall done bounded))
                       bounded)))
        (let ((result (yeah-result-bound
                       (apply (plist-get spec :handler) coerced) limit)))
          (when done (funcall done result))
          result))))))

(defun yeah-tools--normalize-value (value)
  "Return VALUE with the JSON booleans and null turned into the Elisp ones.
A model sends JSON: its `false' arrives as the symbol `:json-false', and a
tool that declares a boolean argument has to accept it."
  (if (memq value '(:json-false :json-true :json-null :false :null))
      (if (memq value '(:json-true :true)) t nil)
    value))

(defun yeah-tools-normalize-args (name args)
  "Return the arguments ARGS of the tool NAME in the order the tool declared.

A model names the arguments of a tool; the registry of Yeah expects them
in the order the tool declared.  An argument the model did not give keeps
its place as nil, so that the arguments after it do not move.  Arguments
that are already positional are returned as they are."
  (let ((spec (yeah-tools-get name)))
    (if (or (null spec)
            (not (listp args))
            (null (car args))
            (not (keywordp (car args))))
        args
      (let ((values nil))
        (dolist (param (plist-get spec :input))
          (let ((key (intern (format ":%s" (plist-get param :name)))))
            (setq values
                  (append values
                          (list (yeah-tools--normalize-value
                                 (plist-get args key)))))))
        values))))

(defun yeah-tools-call (name args)
  "Dispatch a tool call: look up NAME, validate ARGS, call handler.

Returns the handler's result.  ARGS is a list of positional
arguments; its length must be between the count of required
parameters and the total count of parameters declared in the
spec.  Each non-nil argument must satisfy the declared `:type'.

The output of the tool is bounded by the limit the tool declares: the
model reads the tail of an output that does not fit, and the whole text
goes into a private artifact.

Signals `user-error' if NAME is not registered, if the arg count
is wrong, if any arg fails the type check, or if a duration is longer
than the timeout the tool declares."
  (let ((spec (gethash name yeah-tools--registry)))
    (unless spec
      (signal 'user-error
              (list (format "yeah-tools-call: unknown tool name %S" name))))
    (unless (listp args)
      (signal 'user-error
              (list (format "yeah-tools-call: args must be a list, got %S"
                            (type-of args)))))
    (condition-case err
        (yeah-result-bound (yeah-tools--validate-and-apply name spec args)
                           (yeah-tools-output-limit spec))
      (user-error
       (signal 'user-error
               (list (format "yeah-tools-call: %S raised: %S"
                             name err)))))))

;;;; Built-ins and tests

(defun yeah-tools--ensure-built-ins ()
  "Populate the registry with the built-in tools, idempotently."
  (unless yeah-tools--built-in-p
    (dolist (spec (yeah-builtins-specs))
      (yeah-tools-register spec))
    (setq yeah-tools--built-in-p t)))

(defun yeah-tools-reset-for-test ()
  "Drop every registration; for the test only.
Not exported; documented here so test authors can find it.
After resetting, the built-in `read' tool is re-registered so the
registry is in the same state as after fresh `require'."
  (clrhash yeah-tools--registry)
  (setq yeah-tools--order nil
        yeah-tools--built-in-p nil)
  (yeah-tools--ensure-built-ins))

(defun yeah-tools--declarations ()
  "Return the declarations of the tools of the registry of the current run.
The value is the alist of (NAME . RISK); the risk of a tool that declares
none is nil.  The registry of the current run is the one that answers, so
a run asks about the tools it has and not about the tools of another run.
The order is the order of the registration, so that the rule of a profile
names the tools the way the registry does."
  (let (declarations)
    (dolist (name (yeah-tools--active-order))
      (let ((spec (yeah-tools-get name)))
        (when spec
          (push (cons name (plist-get spec :risk)) declarations))))
    (nreverse declarations)))

(yeah-risk--install-source #'yeah-tools--declarations)

(yeah-tools--ensure-built-ins)

(provide 'yeah-tools)
;;; yeah-tools.el ends here

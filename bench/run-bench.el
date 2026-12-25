;;; run-bench.el --- run the comparative benchmark task set -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; Development-only apparatus.  It gives the task set of `bench/tasks/' to the
;; harnesses that are configured, runs the check of every task in a fresh
;; temporary workspace, and writes what it measured.  Nothing under `lib/'
;; requires this file, the package does not ship it, and no existing test
;; depends on it: it is a tool of the person who owns the benchmark, not a
;; part of Yeah.
;;
;; Usage:
;;
;;   emacs -Q --batch -L lib -l bench/run-bench.el -- --self-check
;;   emacs -Q --batch -L lib -l bench/run-bench.el -- --run
;;
;; `--self-check' proves three things without a model: every task exists, has a
;; prompt, and has an executable `check.sh' that fails on an untouched
;; workspace; the runner records a harness that could not run as
;; `skipped: no provider', never as a pass; and the filter of the measurement
;; selects exactly the tasks it was asked for and refuses a name the set does
;; not hold.  `--run' measures: it gives every task to every configured
;; harness and records one JSON line per (task, harness) in
;; `bench/results/<timestamp>.jsonl', with the header of the run beside it
;; in `bench/results/<timestamp>.meta.json': when it ran, on which version
;; of Yeah and which task set, and what each harness ran on.
;;
;; The runner reports measurements, never a verdict.  No acceptance threshold
;; for parity is declared, so no status below says that Yeah is as good as
;; another harness; that decision belongs to the owner (docs/PLAN.md, 13).
;;
;; The reason of a row names the cause of the verdict, and not only the
;; verdict: a run that did not finish is told in the words of the journal of
;; the run -- the model answered with an empty message N times, or it
;; described its next step N times and called no tool.  The status of such a
;; row does not change: whether a run that did not finish is a failure of the
;; agent or a run that was never measured is a decision of the owner
;; (docs/PLAN.md, 17.2), and the runner does not take it.
;;
;; Environment:
;;
;;   YEAH_TEST_KEY             the provider key of the Yeah harness
;;   YEAH_TEST_HOST            the provider host, for example api.z.ai
;;   YEAH_TEST_MODEL           the model, for example glm-5.3-flash
;;   YEAH_TEST_ENDPOINT        the chat endpoint of the provider, by default
;;                             /v1/chat/completions; a provider whose OpenAI
;;                             API lives under another path names it here
;;   YEAH_BENCH_EXTERNAL_COMMAND  the command template of the external harness
;;   YEAH_BENCH_EXTERNAL_NAME     the label of the external harness
;;   YEAH_BENCH_TASKS          the tasks of the measurement, comma separated;
;;                             every task of the set when it is not set
;;   YEAH_BENCH_NOTE           a note the person keeps with the run; it
;;                             travels into the header of the run and from
;;                             there to the site, so it names no secret
;;
;; Exit codes:
;;
;;   0  the apparatus did its work; a measurement is not a parity verdict
;;   1  a task of the set is malformed, or the self-check did not hold
;;   2  the arguments or the task set are unusable

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'seq)
(require 'yeah-context)
(require 'subr-x)

(defconst yeah-bench--statuses '("passed" "failed" "blocked" "skipped" "not-available")
  "The five statuses a measurement may carry.  `blocked' means that the
provider failed and the agent was never measured; it is neither a pass nor a
failure of the agent.")

(defconst yeah-bench--cheap-model "glm-5.3-flash"
  "The model the owner named for every live test run (2026-12-08).
A live model run of the benchmark is a test run: the cheap model is the
default, and a different model runs only when the owner names it for
that run, by setting `YEAH_BENCH_MODEL_NAMED_BY_OWNER'.")

(defun yeah-bench--validate-model ()
  "Signal an error when the model of the run is not one the owner named.
The default is the cheap model of the decision of 2026-12-08; another
model is a model the owner names for that run, and naming it is the
explicit act of setting `YEAH_BENCH_MODEL_NAMED_BY_OWNER'.  The model
of the external harness is the business of the person who configures
it: the fairness of the comparison asks the same model on both sides,
and this door guards the side this repository drives."
  (let ((model (or (getenv "YEAH_TEST_MODEL") yeah-bench--cheap-model)))
    (unless (or (equal model yeah-bench--cheap-model)
                (not (string-empty-p
                      (or (getenv "YEAH_BENCH_MODEL_NAMED_BY_OWNER") ""))))
      (error "the model %s is not the cheap model %s of the live runs; set YEAH_BENCH_MODEL_NAMED_BY_OWNER to name a model for this run"
             model yeah-bench--cheap-model))
    model))

(defconst yeah-bench--outcomes '("ran" "skipped" "not-available")
  "The outcomes a harness may report before the check decides the status.")

(defconst yeah-bench--provider-markers
  '("overloaded_error" "rate_limit" "rate limit" "server_error"
    "insufficient capacity" "service unavailable" "no available channel"
    "insufficient_balance_error" "insufficient balance"
    ":http_code \"5" "http_code 5" "http 5"
    "curl failed" "exit code 28" "connection timed out"
    "could not resolve host" "connection refused" "network is unreachable"
    "empty reply from server" "recv failure")
  "Markers that name a failure of the provider or of the transport to it in
the text of a run.  A provider that fails is not an agent that fails: the run
it stopped was never measured, and a measurement of nothing is not a failure
of the agent.")

(defun yeah-bench--provider-error (text)
  "Return the marker that names a provider failure in TEXT, or nil."
  (when (stringp text)
    (let ((down (downcase text)))
      (cl-find-if (lambda (marker) (string-match-p (regexp-quote marker) down))
                  yeah-bench--provider-markers))))

(defconst yeah-bench--yeah-tools
  '("read" "glob" "grep" "edit" "write" "bash" "job-status" "job-read"
    "elisp-check" "introspect" "finish")
  "The tools the Yeah harness may use in a benchmark task.
`finish' is in the list because the system prompt of the harness asks the
model to end the run with it, and the run layer allows it anyway; a tool the
prompt names and the permission refuses is a contradiction the model pays
for in turns.")

(defconst yeah-bench--check-timeout 300
  "Seconds a task check may run before the runner stops it.")

(defconst yeah-bench--turn-timeout 900
  "Seconds one agent turn may run before the runner stops waiting for it.")

(defconst yeah-bench--transcript-limit 2000000
  "Characters of the output of an external harness a transcript keeps.
A journal keeps whole events from its end; a transcript of prose keeps
its end, which is what names the outcome.")


(declare-function yeah-session-open "yeah-session" (session-id &optional root))
(declare-function yeah-control-new "yeah-control"
  (session &optional transport answerer budget max-nudges frozen))
(declare-function yeah-control-ask "yeah-control" (control prompt &optional frozen))
(declare-function yeah-control-active-turn "yeah-control" (control))
(declare-function yeah-gptel-request "yeah-gptel" (prompt callback &rest args))
(declare-function yeah-tools-names "yeah-tools" ())
(declare-function yeah-gptel-tool-for "yeah-gptel" (name))
(declare-function yeah-turn-done "yeah-turn" (turn))
(declare-function yeah-turn-state "yeah-turn" (turn))
(declare-function gptel-make-openai "gptel-openai" (name &rest args))

;;; The task set.

(defvar yeah-bench--directory nil
  "The directory that holds this runner, the manifest and the tasks.
It is remembered while the runner is loaded, because the name of the file
being loaded is only bound during the load.")

(defun yeah-bench--remember-directory ()
  "Remember the directory of the runner; called while the runner is loaded."
  (setq yeah-bench--directory
        (file-name-directory
         (expand-file-name (or load-file-name buffer-file-name default-directory)))))

(defun yeah-bench--root ()
  "Return the root directory of the checkout."
  (expand-file-name ".." (or yeah-bench--directory default-directory)))

(defun yeah-bench--results-directory ()
  "Return the directory that holds the result files."
  (expand-file-name "results" (or yeah-bench--directory default-directory)))

(defun yeah-bench--manifest ()
  "Return the task list of the manifest."
  (let ((file (expand-file-name "manifest.el"
                                (or yeah-bench--directory default-directory))))
    (unless (file-readable-p file)
      (error "the benchmark manifest is not readable: %s" file))
    (load file nil t)
    (let ((manifest (and (boundp 'yeah-bench-manifest) yeah-bench-manifest)))
      (unless (and (listp manifest) manifest)
        (error "the benchmark manifest does not define `yeah-bench-manifest'"))
      manifest)))

(defun yeah-bench--task-directory (task)
  "Return the directory of TASK."
  (expand-file-name (plist-get task :directory) (yeah-bench--root)))

(defun yeah-bench--task-filter ()
  "Return the ids of the tasks the environment asks for.
The names come from `YEAH_BENCH_TASKS', comma separated.  The list is nil
when the environment does not ask for a subset: then every task of the set
is measured."
  (let ((raw (getenv "YEAH_BENCH_TASKS")))
    (when (and (stringp raw) (> (length (string-trim raw)) 0))
      (let ((names (mapcar #'string-trim (split-string (string-trim raw) "," t))))
        (unless (seq-every-p (lambda (name) (> (length name) 0)) names)
          (error "the task filter names an empty task"))
        names))))

(defun yeah-bench--selected-tasks (tasks)
  "Return the tasks of TASKS the environment asks for.
A name the set does not hold is an error, never an empty run: a pilot that
measured nothing would look like a pilot that measured everything."
  (let ((filter (yeah-bench--task-filter)))
    (if (null filter)
        tasks
      (let* ((known (mapcar (lambda (task) (plist-get task :id)) tasks))
             (missing (seq-difference filter known)))
        (when missing
          (error "the task set does not hold the task(s) %s"
                 (string-join missing ", ")))
        (seq-filter (lambda (task) (member (plist-get task :id) filter)) tasks)))))

;;; The validation of the task set.

(defun yeah-bench--rubber-stamp-p (file)
  "Return non-nil when the check FILE is a script that cannot fail."
  (let (code)
    (with-temp-buffer
      (insert-file-contents file)
      (goto-char (point-min))
      (while (not (eobp))
        (let ((line (buffer-substring-no-properties (line-beginning-position)
                                                   (line-end-position))))
          (unless (or (string-match-p "\\`[ \t]*\\'" line)
                      (string-match-p "\\`[ \t]*#" line))
            (push line code)))
        (forward-line 1)))
    (or (null code)
        (cl-every (lambda (line)
                    (member (string-trim line) '("true" ":" "exit 0")))
                  code))))

(defun yeah-bench--problems (task)
  "Return the list of what is wrong with TASK; empty when TASK is well formed."
  (let ((problems nil)
        (id (plist-get task :id))
        (title (plist-get task :title))
        (directory (plist-get task :directory))
        (prompt (plist-get task :prompt))
        (check (plist-get task :check)))
    (unless (and (stringp id) (> (length id) 0))
      (push "the task has no id" problems))
    (unless (and (stringp title) (> (length title) 0))
      (push "the task has no title" problems))
    (unless (and (stringp directory) (> (length directory) 0))
      (push "the task has no directory" problems))
    (unless (and (stringp prompt) (> (length prompt) 0))
      (push "the task has no prompt" problems))
    (unless (and (stringp check) (> (length check) 0))
      (push "the task has no check command" problems))
    (unless (and (boundp 'yeah-bench-categories)
                 (member (plist-get task :category) yeah-bench-categories))
      (push (format "the category %S is not one of %s"
                    (plist-get task :category)
                    (if (boundp 'yeah-bench-categories)
                        (string-join yeah-bench-categories ", ")
                      "the categories of the manifest"))
            problems))
    (when (and (stringp directory) (> (length directory) 0))
      (let ((dir (yeah-bench--task-directory task)))
        (unless (file-directory-p dir)
          (push (format "the directory of the task does not exist: %s" dir)
                problems))
        (when (file-directory-p dir)
          (let ((task-file (expand-file-name "task.md" dir))
                (check-file (expand-file-name "check.sh" dir)))
            (unless (file-readable-p task-file)
              (push "task.md is missing" problems))
            (when (and (file-readable-p task-file)
                       (stringp prompt) (> (length prompt) 0))
              (unless (string-match
                       (regexp-quote prompt)
                       (with-temp-buffer
                         (insert-file-contents task-file)
                         (buffer-string)))
                (push "task.md does not carry the prompt of the manifest"
                      problems)))
            (unless (file-executable-p check-file)
              (push "check.sh is missing or is not executable" problems))
            (when (file-executable-p check-file)
              (when (yeah-bench--rubber-stamp-p check-file)
                (push "check.sh cannot fail; it is a rubber stamp" problems)))))))
    (nreverse problems)))

;;; The workspace of a task.

(defun yeah-bench--copy-tree (from to)
  "Copy every file under FROM into the directory TO."
  (dolist (file (directory-files-recursively from "" nil nil t))
    (let ((relative (file-relative-name file from)))
      (unless (or (string= relative "") (string= relative "."))
        (let ((target (expand-file-name relative to)))
          (make-directory (file-name-directory target) t)
          (copy-file file target t)
          (when (file-executable-p file)
            (set-file-modes target (file-modes file))))))))

(defun yeah-bench--workspace (task)
  "Return a fresh workspace for TASK, with the setup of the task copied in."
  (let* ((workspace (make-temp-file "yeah-bench-" t))
         (setup (expand-file-name "setup" (yeah-bench--task-directory task))))
    (when (file-directory-p setup)
      (yeah-bench--copy-tree setup workspace))
    workspace))

;;; The processes.

(defun yeah-bench--run (directory command &optional timeout stderr-buffer)
  "Run COMMAND in DIRECTORY and return (STATUS . OUTPUT).
STATUS is the exit code of the command, or 124 when it had to be stopped.
OUTPUT is what the command printed on its standard output and, unless
STDERR-BUFFER names a buffer, on its standard error too; with the buffer,
the error output goes to it and OUTPUT is the standard output alone."
  (let* ((buffer (generate-new-buffer " *yeah-bench-run*"))
         (deadline (+ (float-time) (or timeout yeah-bench--check-timeout)))
         ;; A process takes its working directory from `default-directory'.
         (process (let ((default-directory directory))
                    (make-process :name "yeah-bench-run"
                                  :buffer buffer
                                  :command command
                                  :connection-type 'pipe
                                  :stderr stderr-buffer
                                  ;; The default sentinel writes "Process
                                  ;; ... finished" into the buffer, and that
                                  ;; note is not the output of the command:
                                  ;; it reached the reason of a record and
                                  ;; the dirty flag of a header.
                                  :sentinel #'ignore
                                  :noquery t)))
         ;; The process of the standard error is a process of its own with
         ;; a sentinel of its own, and the default sentinel writes a note
         ;; into the buffer; it is silenced here, and waited for below.
         (errors-process (and stderr-buffer
                              (get-process "yeah-bench-run stderr"))))
    (when errors-process
      (set-process-sentinel errors-process #'ignore))
    (with-current-buffer buffer
      (while (and (process-live-p process) (< (float-time) deadline))
        (accept-process-output process 0.1))
      (when errors-process
        (while (and (process-live-p errors-process) (< (float-time) deadline))
          (accept-process-output errors-process 0.1)))
      (if (process-live-p process)
          (progn
            (kill-process process)
            (accept-process-output process 0.1)
            (cons 124 (buffer-string)))
        (cons (process-exit-status process) (buffer-string))))))

(defun yeah-bench--check-command (task)
  "Return the command that runs the check of TASK, as a list of words."
  (let* ((words (split-string (or (plist-get task :check) "")))
         (directory (yeah-bench--task-directory task)))
    (unless words
      (error "the task has no check command"))
    (cons (car words)
          (mapcar (lambda (word)
                    (if (string-prefix-p "./" word)
                        (expand-file-name word directory)
                      word))
                  (cdr words)))))

(defun yeah-bench--check (task workspace)
  "Run the check of TASK in WORKSPACE and return (STATUS . OUTPUT)."
  (yeah-bench--run workspace
                   (yeah-bench--check-command task)
                   yeah-bench--check-timeout))

(defun yeah-bench--prompt (task workspace)
  "Return the prompt of TASK for the workspace WORKSPACE."
  (replace-regexp-in-string "%workspace%" workspace
                            (or (plist-get task :prompt) "")
                            t t))

;;; The harnesses.

(defun yeah-bench--answerer (request)
  "Answer REQUEST with the rules of the benchmark: the tools of the task, no more."
  (let ((action (plist-get request :action)))
    (if (member action yeah-bench--yeah-tools)
        (list :effect :allow :reply :once)
      (list :effect :deny :reply :reject
            :reason (format "the benchmark does not allow %s" action)))))

(defun yeah-bench--yeah-system (workspace)
  "Return the system prompt of the Yeah harness for the workspace WORKSPACE."
  (format "You are an agent inside Emacs, working in the task workspace %s. You have the tools: %s. Act with the tools; do not describe what you are about to do. Give every file and every command the absolute path inside %s, and give the bash tool that directory as its `directory' argument. When the work is done and you have checked it, call the finish tool with a summary."
          workspace
          (string-join yeah-bench--yeah-tools ", ")
          workspace))

(defun yeah-bench--yeah-tool-objects ()
  "Return the gptel descriptions of the tools the benchmark permits.
The harness offers the model exactly the tools it may use: a model that is
offered a tool it may not use spends its turns on refusals, and the
measurement would then say more about the harness than about the agent."
  (require 'yeah-tools)
  ;; The registry registers the built-in tools when it is asked for their
  ;; names; the descriptions need them to be there.
  (yeah-tools-names)
  (mapcar #'yeah-gptel-tool-for yeah-bench--yeah-tools))

(defun yeah-bench--wait (turn)
  "Wait for TURN to finish and return the state it ended in."
  (let ((deadline (+ (float-time) yeah-bench--turn-timeout)))
    (while (and (not (yeah-turn-done turn)) (< (float-time) deadline))
      (accept-process-output nil 0.2))
    (yeah-turn-state turn)))

(defun yeah-bench--journal-records (path)
  "Return the records of the journal at PATH, as alists.
A journal that is not there is no records, and a line that is not a record
is skipped: a reader of a journal must not die on a journal that a run left
half written."
  (when (and (stringp path) (file-exists-p path))
    (with-temp-buffer
      (let ((coding-system-for-read 'utf-8-unix))
        (ignore-errors (insert-file-contents path)))
      (goto-char (point-min))
      (let (records)
        (while (not (eobp))
          (let* ((line (buffer-substring-no-properties
                        (line-beginning-position) (line-end-position)))
                 (record (and (not (string-empty-p (string-trim line)))
                               (ignore-errors
                                 (json-parse-string line :object-type 'alist)))))
            (when (consp record)
              (push record records)))
          (forward-line 1))
        (nreverse records)))))

(defun yeah-bench--journal-cost (path)
  "Return what the run whose journal is at PATH cost, as an alist.

The cost of a run is what it asked the model with and what it got
back, how many tools it called and how many requests it made.  The
journal holds the answer: every request of the run wrote a record of
the usage with the tokens of the request, and every call of a tool
wrote a record of the end of the call.  A journal that is not there is
no cost, and the reader does not die on a journal that a run left half
written -- the same rule as the reader of the records themselves.

The keys of the alist are `:input-tokens', `:output-tokens',
`:tool-calls' and `:model-requests'.  The wall-clock of the run is
not in the journal: the runner of the benchmark measures it, and it
adds the key `:wall-clock-seconds' to the cost it writes.

Two shapes of journal are read.  The journal of Yeah writes a record
of the usage per request and a record of the end of every call of a
tool.  An external harness that prints its own journal as JSON lines
-- pi does, with `--mode json' -- is read the same way: the end of a
message of the assistant is a request (the end of a turn repeats the
message and counts nothing), and the end of an execution of a tool is
a call."
  (let ((input 0)
        (output 0)
        (requests 0)
        (calls 0))
    (when (and (stringp path) (file-exists-p path))
      (dolist (record (yeah-bench--journal-records path))
        (cond
         ((yeah-bench--usage-record-p record)
          (setq requests (1+ requests)
                input (+ input (or (yeah-bench--usage-field record 'input) 0))
                output (+ output (or (yeah-bench--usage-field record 'output) 0))))
         ((yeah-bench--tool-end-record-p record)
          (setq calls (1+ calls))))))
    (list (cons :input-tokens input)
          (cons :output-tokens output)
          (cons :tool-calls calls)
          (cons :model-requests requests)
          (cons :result-share (yeah-bench--journal-result-share path)))))

(defun yeah-bench--usage-record-p (record)
  "Return non-nil when RECORD is the usage of one request to the model.
The journal of Yeah writes `usage'; an external harness that prints its
journal writes the end of a message of the assistant with its usage."
  (or (equal (alist-get 'type record) "usage")
      (and (equal (alist-get 'type record) "message_end")
           (equal (alist-get 'role (alist-get 'message record)) "assistant"))))

(defun yeah-bench--usage-field (record field)
  "Return the FIELD of the usage of RECORD, or nil when it is not there."
  (if (equal (alist-get 'type record) "usage")
      (alist-get field record)
    (alist-get field (alist-get 'usage (alist-get 'message record)))))

(defun yeah-bench--tool-end-record-p (record)
  "Return non-nil when RECORD is the end of a call of a tool."
  (member (alist-get 'type record) '("tool-end" "tool_execution_end")))

(defun yeah-bench--json-lines-p (text)
  "Return non-nil when every line of TEXT is a JSON object with a type.
A harness that prints its journal this way is read; a harness that
prints prose is kept as a transcript and nobody parses it."
  (and (stringp text)
       (let ((lines (split-string text "\n" t)))
         (and lines
              (cl-every
               (lambda (line)
                 (let ((object (ignore-errors
                                 (json-parse-string line :object-type 'alist))))
                   (and (consp object) (alist-get 'type object))))
               lines)))))

(defun yeah-bench--journal-result-share (path)
  "Return the share of the result of the tools that reached the model.

The share is the number of the characters of the results of the tools that
the model read, over the number of the characters of the results that the
journal holds.  A result that fits into the limit of the context is read
whole, and a longer one is read with its beginning and with its end: the
fold is what the model sees, and the journal keeps the whole result.

The numerator counts the text the model reads, and the marker of the fold
counts in it, so the number is an upper bound of the share of the result
itself.  Nil when the journal is not there: nothing was measured, and a
number would be a guess.  Nil too when the run returned no result of any
tool: a share of nothing is not a share."
  (when (and (stringp path) (file-exists-p path))
    (let ((full 0)
          (shown 0))
      (dolist (record (yeah-bench--journal-records path))
        (when (equal (alist-get 'type record) "tool-end")
          (let ((payload (alist-get 'payload record)))
            (when (stringp payload)
              (setq full (+ full (length payload))
                    shown (+ shown (length (yeah-context-fold payload))))))))
      (when (> full 0) (/ (float shown) full)))))

(defun yeah-bench--journal-provider-error (path)
  "Return the provider failure that the journal at PATH names, or nil.
Only the error records count: a tool output that quotes a provider message
is not a failure of the provider, and a run the provider stopped is a run
that was never measured."
  (cl-some
   (lambda (record)
     (when (equal (alist-get 'type record) "error")
       (yeah-bench--provider-error
        (format "%s" (alist-get 'payload record)))))
   (yeah-bench--journal-records path)))

(defun yeah-bench--journal-unfinished (path)
  "Return the shape of the run that did not finish, as the journal PATH names.
The journal of a run that did not finish says what the model did: it
answered with an empty message N times, or it described its next step N
times, and the run ended without an effect.  The pilot must show that shape
and not only a verdict, so that a reader of the results sees the cause of a
failed check.  Nil when the journal names no such run."
  (let ((record (cl-find-if
                 (lambda (candidate)
                   (equal (alist-get 'type candidate) "unfinished"))
                 (yeah-bench--journal-records path))))
    (when record
      (let ((payload (alist-get 'payload record)))
        (and (stringp payload)
             (> (length (string-trim payload)) 0)
             payload)))))

(defun yeah-bench--unfinished-clause (unfinished)
  "Return the clause that names the shape of the run that did not finish.
UNFINISHED is the shape the journal of the run names, or nil.  The clause is
empty when the run ended in its own way, and it says what the model did when
the run did not finish."
  (if (and (stringp unfinished) (> (length (string-trim unfinished)) 0))
      (format "the run did not finish: %s; " unfinished)
    ""))

(defun yeah-bench--yeah-harness (task workspace prompt session-root)
  "Give TASK to Yeah in WORKSPACE with PROMPT and return the outcome.
SESSION-ROOT is the directory that holds the journal of the run."
  (let ((key (getenv "YEAH_TEST_KEY")))
    (if (or (null key) (string-empty-p key))
        (list :outcome "skipped" :reason "no provider")
      (condition-case err
          (yeah-bench--yeah-turn task workspace prompt session-root)
        (error (list :outcome "not-available"
                     :reason (format "the Yeah harness could not run: %s"
                                     (error-message-string err))))))))

(defun yeah-bench--yeah-turn (task workspace prompt session-root)
  "Run one Yeah turn for TASK in WORKSPACE and return the outcome."
  (require 'gptel)
  (require 'gptel-openai)
  (require 'yeah-control)
  (require 'yeah-gptel)
  (require 'yeah-session)
  (require 'yeah-turn)
  (let* ((key (getenv "YEAH_TEST_KEY"))
         (host (or (getenv "YEAH_TEST_HOST") "api.z.ai"))
         (model (or (getenv "YEAH_TEST_MODEL") "glm-5.3-flash"))
         (endpoint (or (getenv "YEAH_TEST_ENDPOINT")
                       "/v1/chat/completions"))
         (backend (gptel-make-openai "yeah-bench"
                                     :host host
                                     :endpoint endpoint
                                     :key key
                                     :models (list (intern model))))
         (session (yeah-session-open (format "bench-%s" (plist-get task :id))
                                      session-root))
         (system (yeah-bench--yeah-system workspace))
         (control nil)
         (turn nil))
    (setq control
          (yeah-control-new
           session
           (lambda (request callback)
             (yeah-gptel-request request callback
                                 :backend backend
                                 :model (intern model)
                                 :system system
                                 :tools (yeah-bench--yeah-tool-objects)))
           #'yeah-bench--answerer
           nil 3))
    (yeah-control-ask control prompt)
    (setq turn (yeah-control-active-turn control))
    (unless turn
      (error "the run did not start"))
    (list :outcome "ran"
          :note (format "the turn ended in %s" (yeah-bench--wait turn))
          :journal (plist-get session :path)
          :provider-error (yeah-bench--journal-provider-error
                           (plist-get session :path))
          :unfinished (yeah-bench--journal-unfinished
                       (plist-get session :path)))))

(defun yeah-bench--external-template ()
  "Return the command template of the external harness, or nil."
  (let ((template (getenv "YEAH_BENCH_EXTERNAL_COMMAND")))
    (and (stringp template)
         (> (length (string-trim template)) 0)
         (string-trim template))))

(defun yeah-bench--external-name ()
  "Return the label of the external harness."
  (let ((name (getenv "YEAH_BENCH_EXTERNAL_NAME")))
    (if (and (stringp name) (> (length (string-trim name)) 0))
        (string-trim name)
      "external")))

(defun yeah-bench--external-binary (template)
  "Return the executable that TEMPLATE names, or nil when it is not installed."
  (let ((first (car (split-string template))))
    (and (stringp first)
         (if (string-match-p "[/\\\\]" first)
             (and (file-executable-p first) first)
           (executable-find first)))))

(defun yeah-bench--external-command (template workspace prompt)
  "Return the words of the external command for WORKSPACE and PROMPT."
  (let ((workspace-argument (shell-quote-argument workspace))
        (prompt-argument (shell-quote-argument prompt)))
    (mapcar (lambda (word)
              (replace-regexp-in-string
               "%prompt%" prompt-argument
               (replace-regexp-in-string "%workspace%" workspace-argument word t t)
               t t))
            (split-string template))))

(defun yeah-bench--compact-journal (text)
  "Return the JSON-lines journal TEXT without the events of the deltas.
A harness that streams writes a line per delta of a thought or of a word;
the whole of the text is in the event that ends the message, and the
deltas are what makes the journal a hundred times its size."
  (string-join
   (cl-remove-if
    (lambda (line)
      (string-match-p "\\`{\"type\":\"message_update\"" line))
    (split-string text "\n" t))
   "\n"))

(defun yeah-bench--write-transcript (session-root harness task output journal-p)
  "Write what a harness printed on OUTPUT under SESSION-ROOT; return the name.
The file is the standard output and the standard error of the harness as
it printed them, under the sessions of SESSION-ROOT, beside the journals
of Yeah.  When JOURNAL-P, the harness printed its own journal as JSON
lines: the events of the deltas are left out, an output longer than
`yeah-bench--transcript-limit' characters keeps whole lines from its end
and says so in a line of its own, and the name ends in jsonl -- the
runner reads it.  Otherwise the harness printed prose: the output is
kept as it is, its end when it is long, and the name ends in log; nobody
parses it.  The name is nil when the harness printed nothing."
  (when (and session-root (stringp output) (> (length output) 0))
    (let* ((sessions (expand-file-name "sessions" session-root))
           (lines (split-string (if journal-p
                                    (yeah-bench--compact-journal output)
                                  output)
                                "\n" t))
           (kept (if (and journal-p
                          (> (length (string-join lines "\n"))
                             yeah-bench--transcript-limit))
                     (progn
                       (while (and (cdr lines)
                                   (> (length (string-join lines "\n"))
                                      yeah-bench--transcript-limit))
                         (setq lines (cdr lines)))
                       (cons (json-encode
                              (list (cons "type" "runner_note")
                                    (cons "note"
                                          (format "the runner kept the last %d events of this journal"
                                                  (length lines)))))
                             lines))
                   lines))
           (name (format "%s--%s.%s" harness task
                         (if journal-p "jsonl" "log")))
           (text (if journal-p
                     (concat (string-join kept "\n") "\n")
                   (if (> (length output) yeah-bench--transcript-limit)
                       (concat (format "[the runner kept the last %d characters]\n"
                                       yeah-bench--transcript-limit)
                               (substring output
                                          (- (length output)
                                             yeah-bench--transcript-limit)))
                     output))))
      (make-directory sessions t)
      (with-temp-file (expand-file-name name sessions)
        (let ((coding-system-for-write 'utf-8))
          (insert text)))
      name)))

(defun yeah-bench--without-note (text)
  "Return TEXT without the note the sentinel of Emacs writes for a process.
The process of the standard error has a sentinel of its own, and the
default one writes `Process ... stderr finished' into the buffer; the
note is Emacs talking, not the command."
  (replace-regexp-in-string "^Process [^\n]* stderr \\(finished\\|exited[^\n]*\\)\\n?" "" text))

(defun yeah-bench--external-harness (task workspace prompt session-root)
  "Give TASK to the external harness in WORKSPACE with PROMPT.
Return the outcome of the harness; the journal or the transcript of the
harness is written under SESSION-ROOT."
  (let ((template (yeah-bench--external-template)))
    (if (null template)
        (list :outcome "not-available" :reason "no external harness is configured")
      (if (null (yeah-bench--external-binary template))
          (list :outcome "not-available"
                :reason (format "the external harness %s is not installed"
                                (car (split-string template))))
        (let* ((command (yeah-bench--external-command template workspace prompt))
               (errors (generate-new-buffer " *yeah-bench-run-stderr*"))
               ;; The harness gets the end of its standard input at once.  A
               ;; harness that reads it waits for the end of the pipe, and the
               ;; pipe of the runner never ends: the harness would wait for
               ;; the whole turn timeout and be counted as a failure that
               ;; the harness never had a chance to avoid.
               (result (yeah-bench--run workspace
                                         (list "sh" "-c"
                                               (format "%s < /dev/null"
                                                       (string-join command " ")))
                                         yeah-bench--turn-timeout errors))
               ;; The standard output is kept apart from the error output:
               ;; a harness that prints its journal on the standard output
               ;; prints its warnings on the error output, and a journal
               ;; with a warning in it is a transcript.
               (printed (cdr result))
               (warnings (unwind-protect
                             (yeah-bench--without-note
                              (with-current-buffer errors (buffer-string)))
                           (kill-buffer errors)))
               (output (if (string-empty-p warnings)
                           printed
                         (concat printed
                                 (if (or (string-empty-p printed)
                                         (string-suffix-p "\n" printed))
                                     "" "\n")
                                 warnings)))
               (tail (if (> (length output) 8000)
                         (substring output (- (length output) 8000))
                       output))
               (journal-p (yeah-bench--json-lines-p printed))
               ;; A harness that prints its own journal as JSON lines is
               ;; read like the journal of Yeah, and the file holds the
               ;; journal alone; one that prints prose is kept as a
               ;; transcript that nobody parses.
               (written (yeah-bench--write-transcript
                         session-root (yeah-bench--external-name)
                         (plist-get task :id)
                         (if journal-p printed output) journal-p)))
          (list :outcome "ran"
                :note (format "the external harness exited with %s" (car result))
                :journal (and journal-p
                               written
                               (expand-file-name
                                written (expand-file-name "sessions" session-root)))
                :transcript (and (null journal-p) written)
                :provider-error (yeah-bench--provider-error tail)))))))

;;; The measurement.

(defun yeah-bench--harnesses ()
  "Return the list of (NAME FUNCTION) harnesses that are configured."
  (let ((harnesses (list (list "yeah" #'yeah-bench--yeah-harness))))
    (when (yeah-bench--external-template)
      (push (list (yeah-bench--external-name) #'yeah-bench--external-harness)
            harnesses))
    (nreverse harnesses)))

(defun yeah-bench--excerpt (text)
  "Return a short one-line excerpt of TEXT for the reason of a measurement."
  (let* ((lines (split-string (or text "") "\n" t))
         (kept (cl-subseq lines (max 0 (- (length lines) 2))))
         (one (string-join kept " | ")))
    (if (> (length one) 160)
        (concat (substring one 0 157) "...")
      one)))

(defun yeah-bench--measure (name function task workspace prompt session-root)
  "Measure the harness NAME (FUNCTION) on TASK in WORKSPACE and return it."
  (let* ((started (float-time))
         (started-at (yeah-bench--instant))
         (outcome (condition-case err
                     (funcall function task workspace prompt session-root)
                   (error (list :outcome "not-available"
                                :reason (format "the harness could not run: %s"
                                                (error-message-string err))))))
         (elapsed (- (float-time) started))
         (kind (or (plist-get outcome :outcome) "not-available"))
         (reason (or (plist-get outcome :reason) (plist-get outcome :note) ""))
         (provider-error (plist-get outcome :provider-error))
         (unfinished (plist-get outcome :unfinished))
         (shape (yeah-bench--unfinished-clause unfinished)))
    (unless (member kind yeah-bench--outcomes)
      (error "the harness %s returned the unknown outcome %s" name kind))
    (cond
     ((equal kind "skipped")
      (list :task (plist-get task :id)
            :harness name
            :status "skipped"
            :check-exit nil
            :reason reason
            :started-at started-at
            :journal (plist-get outcome :journal)
            :transcript (plist-get outcome :transcript)))
     ((equal kind "not-available")
      (list :task (plist-get task :id)
            :harness name
            :status "not-available"
            :check-exit nil
            :reason reason
            :started-at started-at))
     (t
      (let* ((check-started (float-time))
             (result (yeah-bench--check task workspace))
             (check-seconds (- (float-time) check-started))
             (exit (car result))
             (status (cond ((memq exit '(126 127)) "not-available")
                           ((= 0 exit) "passed")
                           ((and (stringp provider-error)
                                 (> (length provider-error) 0))
                            "blocked")
                           (t "failed")))
             (why (cond
                   ((memq exit '(126 127))
                    (format "the check could not run (exit %s); is emacs on PATH or is EMACS set?"
                            exit))
                   ((= 0 exit)
                    (format "the check exited 0%s"
                            (if (> (length reason) 0) (format "; %s" reason) "")))
                   ((and (stringp provider-error)
                         (> (length provider-error) 0))
                    (format "%sthe provider failed, so the agent was not measured: %s; the check exited %s: %s"
                            shape provider-error exit (yeah-bench--excerpt (cdr result))))
                   (t (format "%sthe check exited %s: %s"
                              shape exit (yeah-bench--excerpt (cdr result)))))))
        (unless (member status yeah-bench--statuses)
          (error "the measurement has the unknown status %s" status))
        (list :task (plist-get task :id)
              :harness name
              :status status
              :check-exit exit
              :reason why
              :started-at started-at
              :check-seconds check-seconds
              :journal (plist-get outcome :journal)
              :transcript (plist-get outcome :transcript)
              :cost (cons (cons :wall-clock-seconds elapsed)
                           (yeah-bench--journal-cost (plist-get outcome :journal)))))))))

;;; The header of a run.

(defun yeah-bench--instant (&optional time)
  "Return TIME, or now, as an instant in UTC: 2026-12-25T13:40:05Z."
  (format-time-string "%Y-%m-%dT%H:%M:%SZ" (or time (current-time)) t))

(defun yeah-bench--git (argument)
  "Return the first line `git ARGUMENT' prints in the checkout, or nil.
The revision of a run is a fact of the tree the runner ran in; a checkout
that is not a repository answers nil, and the header says so by a null."
  (let* ((result (yeah-bench--run (yeah-bench--root)
                                  (cons "git" (split-string argument)) 10))
         (output (string-trim (cdr result))))
    (when (and (= 0 (car result)) (not (string-empty-p output)))
      (car (split-string output "\n")))))

(defun yeah-bench--version ()
  "Return the version the checkout carries in its VERSION file, or nil."
  (let ((file (expand-file-name "VERSION" (yeah-bench--root))))
    (when (file-readable-p file)
      (string-trim
       (with-temp-buffer (insert-file-contents file) (buffer-string))))))

(defun yeah-bench--set-id ()
  "Return the id of the task set the manifest declares, or nil."
  (load (expand-file-name "manifest.el"
                          (or yeah-bench--directory default-directory))
        nil t)
  (and (boundp 'yeah-bench-set-id)
       (stringp yeah-bench-set-id) yeah-bench-set-id))

(defun yeah-bench--harness-header (name)
  "Return what the harness NAME ran on, as an alist for the header.
The Yeah harness names its model, its host, its endpoint and the dialect
it speaks.  The external harness keeps its configuration to itself: the
runner records the first word of its command -- the model of the external
harness is the business of the person who configures it, and a command
template may carry a key the site must never show.  The harness prints
its own journal or it does not: the records of the run say which."
  (if (equal name "yeah")
      (list (cons "name" "yeah")
            (cons "model" (yeah-bench--validate-model))
            (cons "host" (or (getenv "YEAH_TEST_HOST") "api.z.ai"))
            (cons "endpoint"
                  (or (getenv "YEAH_TEST_ENDPOINT") "/v1/chat/completions"))
            (cons "dialect" "openai-chat")
            (cons "journal" "read"))
    (let ((template (yeah-bench--external-template)))
      (list (cons "name" name)
            (cons "model" nil)
            (cons "command" (and template (car (split-string template))))
            (cons "dialect" "the harness decides")
            (cons "journal" "its own, when it prints one as JSON lines")))))

(defun yeah-bench--run-header (run started tasks harnesses)
  "Return the header of the run RUN, as an alist.
STARTED is the instant the run began; TASKS and HARNESSES are what it
ran.  The header says what a reader of the numbers needs before comparing
them: which version of Yeah, at which revision, on which set, on which
model -- facts a summary cannot carry and a chart cannot draw without.
The note of the run comes from `YEAH_BENCH_NOTE'."
  (let ((note (getenv "YEAH_BENCH_NOTE"))
        (dirty (yeah-bench--git "status --porcelain")))
    (list (cons "run" run)
          (cons "started_at" started)
          (cons "finished_at" nil)
          (cons "yeah_version" (yeah-bench--version))
          (cons "yeah_commit" (yeah-bench--git "rev-parse HEAD"))
          (cons "yeah_dirty"
                (if (and dirty (not (string-empty-p dirty))) t json-false))
          (cons "emacs_version"
                (format "%s.%s" emacs-major-version emacs-minor-version))
          (cons "set" (yeah-bench--set-id))
          (cons "tasks" (length tasks))
          (cons "harnesses"
                (mapcar (lambda (harness)
                          (yeah-bench--harness-header (nth 0 harness)))
                        harnesses))
          (cons "note"
                (and (stringp note)
                     (not (string-empty-p (string-trim note)))
                     (string-trim note))))))

(defun yeah-bench--finish-header (header instant)
  "Return HEADER with `finished_at' set to INSTANT, the pair in its place.
A header that grew a second `finished_at' at its end would be a JSON
object with one name twice, and a reader would keep whichever it met
last."
  (mapcar (lambda (pair)
            (if (equal (car pair) "finished_at")
                (cons "finished_at" instant)
              pair))
          header))

(defun yeah-bench--write-header (run header &optional directory)
  "Write HEADER to `RUN.meta.json' under DIRECTORY; return the file.
DIRECTORY is the directory of the results unless a check names another.
The run writes its header before its first task and again after its last
one: a run that died on the way keeps a header that says it started and
never says it finished."
  (let ((file (expand-file-name (concat run ".meta.json")
                                (or directory
                                    (yeah-bench--results-directory)))))
    (make-directory (file-name-directory file) t)
    (with-temp-file file
      (let ((coding-system-for-write 'utf-8))
        (insert (json-encode header))
        (json-pretty-print-buffer)
        (insert "\n")))
    file))

;;; The results.

(defun yeah-bench--timestamp ()
  "Return the timestamp of the run, as the name of its result file."
  (format-time-string "%Y%m%dT%H%M%SZ" (current-time)))

(defun yeah-bench--result-file (timestamp)
  "Return the file that holds the results of the run TIMESTAMP."
  (expand-file-name (concat timestamp ".jsonl")
                     (yeah-bench--results-directory)))

(defun yeah-bench--write-result (file measurement)
  "Append MEASUREMENT to the result file FILE as one JSON line."
  (let* ((cost (plist-get measurement :cost))
         (line (json-encode
                (list (cons "task" (plist-get measurement :task))
                      (cons "harness" (plist-get measurement :harness))
                      (cons "status" (plist-get measurement :status))
                      (cons "check_exit" (plist-get measurement :check-exit))
                      (cons "reason" (plist-get measurement :reason))
                      (cons "input_tokens" (or (alist-get :input-tokens cost) 0))
                      (cons "output_tokens" (or (alist-get :output-tokens cost) 0))
                      (cons "tool_calls" (or (alist-get :tool-calls cost) 0))
                      (cons "model_requests" (or (alist-get :model-requests cost) 0))
                      (cons "result_share" (alist-get :result-share cost))
                      (cons "wall_clock_seconds" (or (alist-get :wall-clock-seconds cost) 0.0))
                      (cons "started_at" (plist-get measurement :started-at))
                      (cons "check_seconds" (plist-get measurement :check-seconds))
                      (cons "journal"
                            (let ((journal (plist-get measurement :journal)))
                              (and journal (file-name-nondirectory journal))))
                      (cons "transcript" (plist-get measurement :transcript))))))
    (make-directory (file-name-directory file) t)
    (with-temp-buffer
      (let ((coding-system-for-write 'utf-8))
        (insert line "\n")
        (write-region (point-min) (point-max) file 'append 'no-message)))
    measurement))

(defun yeah-bench--read-records (file)
  "Return the records of the result file FILE, as alists.
The keys of a record are the symbols of its fields."
  (with-temp-buffer
    (insert-file-contents file)
    (let (records)
      (goto-char (point-min))
      (while (not (eobp))
        (let ((line (buffer-substring-no-properties (line-beginning-position)
                                                   (line-end-position))))
          (unless (string-empty-p (string-trim line))
            (push (json-parse-string line :object-type 'alist) records)))
        (forward-line 1))
      (nreverse records))))

(defun yeah-bench--print-row (row widths)
  "Print ROW, padded to the column WIDTHS; the last column is not padded."
  (let ((cells nil)
        (rest row)
        (padded (butlast widths)))
    (while rest
      (let ((cell (car rest)))
        (push (if padded
                  (format (format "%%-%ds" (car padded)) cell)
                cell)
              cells))
      (setq rest (cdr rest)
            padded (cdr padded)))
    (princ (string-join (nreverse cells) "  "))
    (princ "\n")))

(defun yeah-bench--print-table (measurements)
  "Print the comparison table of MEASUREMENTS."
  (let* ((rows (mapcar (lambda (measurement)
                         (list (plist-get measurement :task)
                               (plist-get measurement :harness)
                               (plist-get measurement :status)
                               (if (plist-get measurement :check-exit)
                                   (number-to-string (plist-get measurement :check-exit))
                                 "-")
                               (plist-get measurement :reason)))
                       measurements))
         (headers (list "TASK" "HARNESS" "STATUS" "CHECK" "REASON"))
         (widths (mapcar (lambda (index)
                           (apply #'max
                                  (length (nth index headers))
                                  (mapcar (lambda (row) (length (nth index row)))
                                          rows)))
                         '(0 1 2 3 4))))
    (yeah-bench--print-row headers widths)
    (dolist (row rows)
      (yeah-bench--print-row row widths))))

;;; The honesty of the runner.

(defun yeah-bench--filter-problems (tasks)
  "Return the ways in which the filter of the measurement is not honest.
The filter must select exactly the tasks it was asked for, must refuse a name
the set does not hold, and must not drop a task when it is not asked to."
  (let* ((problems nil)
         (saved (getenv "YEAH_BENCH_TASKS"))
         (known (mapcar (lambda (task) (plist-get task :id)) tasks))
         (asked (cl-subseq known 0 (min 2 (length known)))))
    (unwind-protect
        (progn
          (setenv "YEAH_BENCH_TASKS" (string-join asked ","))
          (let ((selected (mapcar (lambda (task) (plist-get task :id))
                                   (yeah-bench--selected-tasks tasks))))
            (unless (equal selected asked)
              (push (format "the filter selected %s instead of the tasks it was asked for: %s"
                            (string-join selected ", ")
                            (string-join asked ", "))
                    problems)))
          (setenv "YEAH_BENCH_TASKS" "no-such-task-in-the-set")
          (unless (condition-case _err
                      (progn (yeah-bench--selected-tasks tasks) nil)
                    (error t))
            (push "the filter accepted a task that the set does not hold: a pilot that measured nothing would look like a pilot that measured everything"
                  problems))
          (setenv "YEAH_BENCH_TASKS" nil)
          (unless (= (length (yeah-bench--selected-tasks tasks)) (length tasks))
            (push "the filter dropped tasks when it was not asked to"
                  problems)))
      (setenv "YEAH_BENCH_TASKS" saved))))

(defun yeah-bench--honesty-records (tasks)
  "Give every task of TASKS to the Yeah harness without credentials.
Return the records the runner wrote.  The records go to a scratch results
directory under `temporary-file-directory', never to `bench/results'."
  (let* ((scratch (make-temp-file "yeah-bench-self-check-" t))
         (file (expand-file-name "results/honesty.jsonl" scratch))
         (key (getenv "YEAH_TEST_KEY")))
    (unwind-protect
        (progn
          ;; The harness must meet the no-provider branch, whatever the
          ;; environment of the machine holds.
          (setenv "YEAH_TEST_KEY" nil)
          (dolist (task tasks)
            (let* ((workspace (yeah-bench--workspace task))
                   (prompt (yeah-bench--prompt task workspace))
                   (measurement (yeah-bench--measure
                                 "yeah" #'yeah-bench--yeah-harness
                                 task workspace prompt scratch)))
              (ignore-errors (delete-directory workspace t))
              (yeah-bench--write-result file measurement)))
          (yeah-bench--read-records file))
      (when key
        (setenv "YEAH_TEST_KEY" key))
      (ignore-errors (delete-directory scratch t)))))

(defun yeah-bench--honesty-problems (tasks records)
  "Return the ways in which RECORDS are not honest for TASKS.
A harness that could not run is `skipped' or `not-available'; it is never
a `passed' and never a `failed'."
  (let ((problems nil)
        (skipped 0))
    (dolist (record records)
      (let ((task (alist-get 'task record))
            (status (alist-get 'status record))
            (reason (alist-get 'reason record)))
        (cond
         ((equal status "passed")
          (push (format "%s: the runner recorded a pass for a harness that did not run"
                        task)
                problems))
         ((equal status "failed")
          (push (format "%s: the runner recorded a failure of the agent for a harness that did not run"
                        task)
                problems))
         ((equal status "skipped")
          (setq skipped (1+ skipped))
          (unless (and (stringp reason) (string-match-p "no provider" reason))
            (push (format "%s: the runner skipped the task without naming the cause: %s"
                          task reason)
                  problems))
          (unless (stringp (alist-get 'started_at record))
            (push (format "%s: the record does not say when the task ran" task)
                  problems)))
         ((equal status "blocked")
          (push (format "%s: the runner recorded a provider failure for a harness that did not run"
                        task)
                problems))
         ((equal status "not-available")
          nil)
         (t
          (push (format "%s: the runner recorded the unknown status %s for a harness that did not run"
                        task status)
                problems)))))
    (dolist (task tasks)
      (let ((id (plist-get task :id)))
        (unless (seq-find (lambda (record)
                             (equal (alist-get 'task record) id))
                           records)
          (push (format "%s: the runner recorded nothing for the task" id)
                problems))))
    (when (and (> (length tasks) 0) (= 0 skipped))
      (push "the no-provider branch did not fire: no task was recorded as skipped with the reason \"no provider\""
            problems))
    (nreverse problems)))

;;; The two modes.

(defun yeah-bench--provider-problems (tasks)
  "Return the ways in which the runner counts a provider failure as a failure
of the agent.  A provider that fails is not an agent that fails: the run it
stopped was never measured, and the measurement of nothing must not be
recorded as a failure."
  (let ((problems nil)
        (task (car tasks)))
    (when task
      (let* ((root (make-temp-file "yeah-bench-provider-" t))
             (journal (expand-file-name "bench.jsonl" root)))
      (unwind-protect
          (progn
            (dolist (payload '("(:type \"overloaded_error\" :http_code \"529\")"
                              "Curl failed with exit code 28. See Curl manpage for details."
                              "(:type \"insufficient_balance_error\" :message \"insufficient balance (1008)\" :http_code \"402\")"))
                (with-temp-file journal
                  (insert (json-encode
                           (list (cons "type" "error")
                                 (cons "payload" payload)))
                          "\n"))
                (unless (stringp (yeah-bench--journal-provider-error journal))
                  (push (format "the journal of the failure %S was not read as a failure of the provider named by a marker"
                                payload)
                        problems)))
              (let* ((workspace (yeah-bench--workspace task))
                     (measurement (yeah-bench--measure
                                   "yeah"
                                   (lambda (_task _workspace _prompt _session-root)
                                     (list :outcome "ran"
                                           :note "the turn ended in failed"
                                           :provider-error "overloaded_error"))
                                   task workspace "a prompt" root)))
                (unless (equal (plist-get measurement :status) "blocked")
                  (push (format "the runner recorded %s for a run the provider stopped"
                                (plist-get measurement :status))
                        problems))
                (ignore-errors (delete-directory workspace t))))
          (ignore-errors (delete-directory root t)))))
    (nreverse problems)))
(defun yeah-bench--self-check ()
  "Validate the task set without a model; exit 0 when it holds, 1 when it does not."
  (let* ((tasks (yeah-bench--manifest))
         (problems nil))
    (when (null tasks)
      (princ "self-check: the task set is empty\n")
      (kill-emacs 1))
    (dolist (task tasks)
      (dolist (problem (yeah-bench--problems task))
        (push (format "%s: %s" (plist-get task :id) problem) problems)))
    (when problems
      (dolist (problem (nreverse problems))
        (princ (format "self-check: %s\n" problem)))
      (princ "self-check: the task set is malformed\n")
      (kill-emacs 1))
    (dolist (task tasks)
      (let* ((workspace (yeah-bench--workspace task))
             (result (yeah-bench--check task workspace)))
        (ignore-errors (delete-directory workspace t))
        (cond
         ((memq (car result) '(126 127))
          (princ (format "self-check: %s: the check could not run (exit %s); is emacs on PATH or is EMACS set?\n"
                         (plist-get task :id) (car result)))
          (kill-emacs 1))
         ((= 0 (car result))
          (princ (format "self-check: %s: the check passes on an untouched workspace; it is a rubber stamp\n"
                         (plist-get task :id)))
          (kill-emacs 1))
         (t
          (princ (format "self-check: %s: the check exits %s on an untouched workspace\n"
                         (plist-get task :id) (car result)))))))
    (let ((dishonest (yeah-bench--honesty-problems
                      tasks (yeah-bench--honesty-records tasks))))
      (when dishonest
        (dolist (problem dishonest)
          (princ (format "self-check: %s\n" problem)))
        (princ "self-check: the runner was not honest about a harness that could not run\n")
        (kill-emacs 1)))
    (let ((dishonest (yeah-bench--filter-problems tasks)))
      (when dishonest
        (dolist (problem dishonest)
          (princ (format "self-check: %s\n" problem)))
        (princ "self-check: the filter of the measurement was not honest\n")
        (kill-emacs 1)))
    (let ((dishonest (yeah-bench--provider-problems tasks)))
      (when dishonest
        (dolist (problem dishonest)
          (princ (format "self-check: %s\n" problem)))
        (princ "self-check: the runner counted a failure of the provider as a failure of the agent\n")
        (kill-emacs 1)))
    (princ (format "self-check: %s tasks, every check fails before the work\n"
                   (length tasks)))
    (princ (format "self-check: %s tasks, every harness that could not run is recorded as skipped: no provider\n"
                   (length tasks)))
    (princ (format "self-check: %s tasks, a run the provider stopped is recorded as blocked, not as a failure of the agent\n"
                   (length tasks)))
    (princ (format "self-check: %s tasks, the filter selects exactly the tasks it is asked for\n"
                   (length tasks)))
    (kill-emacs 0)))

(defun yeah-bench--run-bench ()
  "Measure every task with every configured harness.
Return a plist (:measurements LIST :file FILE)."
  (let* ((model (yeah-bench--validate-model))
         (tasks (yeah-bench--selected-tasks (yeah-bench--manifest)))
         (harnesses (yeah-bench--harnesses))
         (timestamp (yeah-bench--timestamp))
         (started (yeah-bench--instant))
         (header (yeah-bench--run-header timestamp started tasks harnesses))
         (file (yeah-bench--result-file timestamp))
         (session-root (expand-file-name timestamp (yeah-bench--results-directory)))
         (measurements nil))
    (princ (format "the Yeah harness runs on the model %s\n" model))
    (make-directory (yeah-bench--results-directory) t)
    ;; The header is written before the first task runs and written again
    ;; when the last one ended: a run that died on the way keeps a header
    ;; that says it started and never says it finished.
    (yeah-bench--write-header timestamp header)
    (dolist (task tasks)
      (dolist (harness harnesses)
        (let* ((name (nth 0 harness))
               (function (nth 1 harness))
               (workspace (yeah-bench--workspace task))
               (prompt (yeah-bench--prompt task workspace))
               (measurement nil))
          (setq measurement (yeah-bench--measure name function task workspace
                                                 prompt session-root))
          (ignore-errors (delete-directory workspace t))
          (push (yeah-bench--write-result file measurement) measurements))))
    (yeah-bench--write-header
     timestamp (yeah-bench--finish-header header (yeah-bench--instant)))
    (list :measurements (nreverse measurements) :file file)))

(defun yeah-bench--main ()
  "Run the benchmark as the command line asks; exit with the code of the mode."
  (let ((arguments (append command-line-args-left nil)))
    (cond
     ((member "--self-check" arguments)
      (yeah-bench--self-check))
     ((member "--run" arguments)
      (condition-case err
          (let* ((run (yeah-bench--run-bench))
                 (measurements (plist-get run :measurements)))
            (yeah-bench--print-table measurements)
            (princ (format "\nthe results are in %s\n" (plist-get run :file)))
            (kill-emacs 0))
        (error
         ;; The task set and the filter are the input of the measurement: an
         ;; unusable one is a blocked measurement, not a failed task.
         (princ (format "the measurement cannot run: %s\n"
                        (error-message-string err)))
         (kill-emacs 2))))
     (t
      (princ "usage: emacs -Q --batch -L lib -l bench/run-bench.el -- [--self-check|--run]\n")
      (kill-emacs 2)))))

(yeah-bench--remember-directory)

(when (or (member "--self-check" command-line-args-left)
          (member "--run" command-line-args-left))
  (yeah-bench--main))

;;; run-bench.el ends here

# Yeah — Emacs Agent Harness

**Yeah** is an agent harness written in Emacs Lisp. The agent runs *inside*
Emacs instead of beside it: the model is reached through
[gptel](https://github.com/karthink/gptel), every effect is a permissioned
Elisp function, and the history of a session is an append-only JSONL journal.

> **Status: v0.7.0 — a kernel, not a finished product.** The tools work, the
> wire speaks ACP and MCP, and a live model completes a coding task through
> the harness. What works and what is still open is written down in
> [`docs/STATUS.md`](docs/STATUS.md). The machine-checked truth is
> `spec.json`, read with `./scripts/dev map`.

## What v0.7.0 carries

The version is the self-development release: the loop of the harness
analyzing itself through its own journal became a working path, and the
live sessions of December 3–4 drove every piece of it.

- **The loop plans, reads, queries and finishes in plan mode.** The todo
  tools are run-local state and are allowed where the plan is made; a
  refusal names the mode, the allowed tools of looking and the finish
  tool; `journal-query` answers questions about the session journal by
  the fields of its schema; the guidance of the mode rides with the first
  prompt (waves 183–185).
- **The sensor deepens.** `grep` takes a file scope; the `tool-end` of a
  bash call carries `exit_code` and `duration_ms` as fields; a gone job
  says why; `xref-definitions` walks the kernel like a developer; a
  repeated refusal costs a word, not a budget; a declared `readOnlyHint`
  of an MCP tool travels as `read` (waves 183–185).
- **The model knows which session it lives in.** The guidance names the
  session and its journal; a path that is empty reads the journal of the
  running session; a service that was restarted resumes the session from
  its journal — the same id answers, the tools run where the session ran
  (waves 189–190).
- **The harness's hand finishes honestly.** A run that did the work,
  reported its result in words, and spent its nudges is completed with
  that report as its summary, and the finish record carries `assisted`;
  a run that never reported a result still fails (wave 190, the decision
  of the owner).
- **The words of the model meet the types of the schema.** A string that
  names a number enters a declared number as the number it names, and the
  exact call of `finish` rides with the first nudge that answers a report
  (wave 188).
  fifteen hundred of a search) are defcustoms: a user rebinds them, and
  every place that folds a result folds it the new way.
- **The canonical projection collapses permission pairs.** A permission
  pair that the rules decided without a person is one canonical record:
  the reader of the projection sees the decision, not the ceremony of the
  question nobody was asked.
- **The wire reports the model of every turn.** The usage-summary names
  the model of the run, and the usage records carry it on the wire.
- **The tool-end carries the structured fields.** The exit code, the
  duration and the error of every tool call travel as fields, not as
  prose (wave 172 and the H1 wave of the orchestrator integration).

## Why Emacs

Emacs is not an API surface; it is an environment people have invested
themselves in. Decades of community packages, a configuration sharpened for
years, workflows fitted to their hands. An agent that starts from nothing has
to rebuild all of that before it can help.

Yeah starts from it instead. The harness reaches what the environment already
holds:

- the live buffers of the person, including the unsaved ones;
- the documentation and the introspection of the system it lives in;
- the diagnostics of the LSP the person configured;
- the undo of Emacs, which is the undo of the editor itself.

The reasoning is in [`docs/VISION.md`](docs/VISION.md), in Russian in
[`docs/VISION.ru.md`](docs/VISION.ru.md).

## How it works

One turn: the model proposes a call, the registry and the policy decide, the
journal remembers.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="site/assets/diagrams/one-turn-dark.svg">
  <img alt="One turn of the agent loop: the model proposes a tool call, the registry checks the type, the name and the arguments, the policy decides whether the call may run, the person answers when the rules ask, the scheduler runs what may run, the journal keeps what happened, and the result goes back to the model." src="site/assets/diagrams/one-turn-light.svg" width="100%" style="width:100%;height:auto">
</picture>

Three commitments hold the kernel together:

- **Elisp is the kernel.** The run controller, the typed tool registry, the
  permission policy and the journal live in `lib/`. There is no second
  implementation of the agent in another language.
- **Every effect has a policy.** A call of the model passes the validation of
  its arguments and the last matching permission rule. A read that changes
  nothing is answered by the harness itself and says why; the answer
  `always` becomes a rule, so the same question is not asked twice. Plan and
  Build are profiles of one engine, not two engines.
- **The journal is the truth.** The context, the state of the interface, the
  approvals and the recovery are projections of append-only events.
  Compaction adds events; it does not erase history.

The normative description of the design is
[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

## Where it runs

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="site/assets/diagrams/placements-dark.svg">
  <img alt="Where Yeah runs: the attached placement shares the process of the person, the service Emacs is the primary placement and speaks ACP and MCP over stdio and over a local socket, the batch placement is one process and one task, and the bridge connects the service Emacs to the editing one." src="site/assets/diagrams/placements-light.svg" width="100%" style="width:100%;height:auto">
</picture>

| Placement | The process | What it is for |
|---|---|---|
| **Service** (the primary one) | a dedicated Emacs owns the harness; the editor reaches it through the explicitly approved emacsclient bridge; clients and orchestrators speak ACP or MCP | long turns that must not block the editing Emacs, which is single-threaded |
| **Attached** | the harness inside the person's own Emacs (`M-x yeah-attached`) | demos, development, light tasks, and the fallback when the service cannot start |
| **Batch** | one headless process, one task | scripted checks and measurements |

All three write the same events for the same task.

## Install

On Emacs 29.1 or newer with `package-vc`:

```elisp
(require 'package-vc)
(package-vc-install
 '(yeah :url "https://github.com/11111000000/yeah.git" :lisp-dir "lib"))
```

Or from a clean Emacs, with gptel installed from MELPA as well:

```sh
emacs -Q --batch -l install/yeah-bootstrap.el
```

Then point gptel at a backend and a model through your own Emacs mechanism,
run `M-x yeah-doctor`, and start with `M-x yeah`.

## Your own tools

The service Emacs is clean, and your extension point is the one file it
loads: `yeah-service-init-file`. A tool is a plain Elisp function
registered under a name and a declared input shape:

```elisp
;; ~/.config/yeah/service-init.el
;;; -*- lexical-binding: t; -*-
(require 'yeah-tools)

;; A read-only tool: nobody is asked about it.
(yeah-tools-register
 (list :name "note_read"
       :description "Read the note of the day. Say what the note says."
       :input (list (list :name "topic" :type 'string))
       :kind "read"
       :risk "read"
       :handler (lambda (topic)
                  (format "the note says: %s" topic))))

;; A world-changing tool: the permission system asks about it,
;; and a standing rule can allow it for the session.
(require 'yeah-perm)
(yeah-tools-register
 (list :name "note_write"
       :description "Overwrite the note of the day."
       :input (list (list :name "topic" :type 'string)
                    (list :name "text" :type 'string))
       :kind "edit"
       :risk "write"
       :resource "notes"
       :handler (lambda (topic text) (my-write-note topic text))))
(yeah-perm-rules-add
 (list :carrier 'session :action "tool" :resource "note_write"
       :effect 'allow))

(setq yeah-service-init-file "~/.config/yeah/service-init.el")
```

Every run of the service sees the tools this file registered, the model
calls them by name like any built-in tool, and the journal records the
call with its result. The question of the permission follows the
declared `:risk` and not the name of the tool: a tool that declares
`"read"` changes nothing and is not asked about, and a tool that
declares `"write"`, `"execute"`, `"destroy"` or nothing is asked
about — a standing rule can allow it, as the second example shows.
Registration is validated: a malformed spec, a
kind outside the protocol vocabulary, a risk outside the kernel
vocabulary, a bad resource or a timeout on a synchronous tool is
refused by name with `user-error`, at the moment the file is loaded and
not later, in the middle of a run. The full contract — the optional
`:concurrency', `:async', `:timeout' and `:output-limit' fields, and
what each of them promises — is the docstring of `yeah-tools-register`
(`C-h f yeah-tools-register`). `yeah-tools-unregister` removes a tool
by name. This is the API of the v0.7 kernel registry, and the road from
the init file to a recorded call is checked end to end by
`tests/checks/check-a-custom-tool-of-the-init-file-runs.el`.

## Status

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="site/assets/diagrams/check-levels-dark.svg">
  <img alt="The four levels of the verification of Yeah: unit tests of pure transitions, contract and canary checks with a control that can make them fail, integration tests of real round trips and restarts, and live tests against real providers — each level proves its own subject, and a green module is not a working product." src="site/assets/diagrams/check-levels-light.svg" width="100%" style="width:100%;height:auto">
</picture>

- **Verified in this checkout:** the unit tests pass, the canaries pass with
  their controls, and every module of `lib/` byte-compiles without warnings.
  `./scripts/dev gate` is the verdict of the project, and it answers `green`
  today: every claim of the specification holds, and the control of every one
  of them was shown to bite. The numbers, with the command that measured
  them, are in [`docs/STATUS.md`](docs/STATUS.md) §4.
- **Verified against a live provider:** a model completes the coding task,
  drives the interactive path (cancel, restart, resume, recovery of a pending
  input), and a delegated child repairs a Yeah canary.
- **Not verified:** a real editor against a live provider, the bridge in
  day-to-day use, and the parity with other harnesses — the last one is a
  measurement in progress and not a claim.

[`docs/STATUS.md`](docs/STATUS.md) holds the ledger: what works, what is
open, and the numbers with the command that measured them.

## Non-goals

Deliberately not built:

- a second kernel of the agent in another language;
- destructive compaction or a history of snapshots — the journal is
  append-only;
- unrestricted evaluation presented as safe: the evaluation of the project is
  experimental, off by default, and not a security boundary;
- the internals of gptel treated as architecture: the adapter is checked
  against the real contracts of gptel;
- telemetry, a lock-in to one provider, or a cloud-only operation;
- a parallel ecosystem of plugins that duplicates the registries.

## Documentation

| Document | What it holds |
|---|---|
| [`docs/VISION.md`](docs/VISION.md) | why the project exists, and what it refuses |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | the normative target: the decisions, the contracts, the security model, the non-goals |
| [`docs/STATUS.md`](docs/STATUS.md) | what works today, what is open, and the evidence |
| [`docs/PLAN.md`](docs/PLAN.md) | the stages, the gates, the open work and the decisions of the owner |
| [`docs/ENGINEERING.md`](docs/ENGINEERING.md) | how the project is built, tested and operated |
| [`docs/LIVE-EVIDENCE.md`](docs/LIVE-EVIDENCE.md) | the ledger of the runs against a real provider |
| [`docs/PASEO-INTEGRATION-PLAN.md`](docs/PASEO-INTEGRATION-PLAN.md) | the integration with the orchestrator Paseo |
| `spec.json`, `waves/` | the claims of the standing specification and the history of the work units |

The pictures of the architecture are drawn from `site/diagrams/`.

## Development

```sh
./scripts/dev help              # every subcommand
./scripts/dev byte-compile-all  # the kernel compiles without warnings
./scripts/dev ert tests/unit/*.el
./scripts/dev check tests/checks/*
./scripts/dev gate               # run the checks, bind the evidence, print the verdict
```

Emacs has to be on `PATH` (or in `EMACS`); the map and the gate also need a
`mathc` that can read the specification of the project. The checks against a
live provider need credentials in the environment and are not part of CI:
[`docs/ENGINEERING.md`](docs/ENGINEERING.md) §8.1 describes how to run them.

## Author

- **Petr Kosov** <p.b.kosov@yandex.ru>

## License

- **Apache-2.0** (see `LICENSE`, `NOTICE`)

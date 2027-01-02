# Yeah — Emacs Agent Harness

**Yeah** is an agent harness written in Emacs Lisp. The agent runs *inside*
Emacs instead of beside it: the model is reached through
[gptel](https://github.com/karthink/gptel), every effect is a permissioned
Elisp function, and the history of a session is an append-only JSONL journal.
`buffers > files` · `two emacses, one door` · `asks first` · `append-only` · `100% elisp` · `9.0% self-made`

> **Status: v0.25.0 — a kernel, not a finished product.** The tools work, the
> wire speaks ACP and MCP, and a live model completes a coding task through
> the harness. What works and what is still open is written down in
> [`docs/STATUS.md`](docs/STATUS.md). The machine-checked truth is
> `spec.json`, read with `./scripts/dev map`.

## What Yeah is — and is not

**Yeah is:** an agent harness whose kernel is Emacs Lisp — a typed tool
registry, a permission policy and an append-only journal, running in a
dedicated Emacs process. The model is reached through gptel, the tools are
plain Elisp functions, and live buffers — including unsaved text — are the
working surface, not files scraped from disk.

In one line: the model proposes, the kernel disposes, the human owns —
the full definition, term by term, is
[issue 2 of the journal](https://11111000000.github.io/yeah/journal/).

**Yeah is not:** a shell wrapper. Bash is one tool behind one grant, used
for external work no native tool covers — not the substrate every effect
goes through. It is not an evaluator: there is no general Elisp evaluation
in the harness context (architecture D4), and the experimental PTC path is
off by default and not a security boundary. And it is not a sandbox: the
honest boundary of the agent is the account it runs as — the map of what
is and is not protected is [`docs/AGENT-SAFETY.md`](docs/AGENT-SAFETY.md).

## The anti-FAQ

The questions a first reader actually asks, answered with the documents
that prove them.

- **Is this just a shell wrapper?** No. The model calls named tools with
  validated arguments through a permission policy; Bash is a separate
  workspace-shell grant ([ARCHITECTURE](docs/ARCHITECTURE.md) D9), not the
  path every effect takes.
- **Can the model evaluate Elisp in the harness context?** No. Evaluation
  is an explicit, separately permissioned option, not the default; the old
  PTC path is experimental, off by default, and not a security boundary
  (architecture D4, [PLAN](docs/PLAN.md) §13).
- **Does the agent live in my Emacs?** No. The service Emacs is a separate
  clean process (`-Q --batch`, wave 192) with its own init file; your
  editor reaches live buffers only through the bridge — a capability that
  is off by default and approved on purpose.
- **How do I add a tool?** `yeah-tools-register` in the service init file:
  the model calls it by name, the permission question follows the declared
  risk, and the journal records the call (wave 194, checked 2026-12-04).
  `C-h f yeah-tools-register` is the contract.
- **Is it a sandbox?** No. The shell guard is a list of forms, not a
  sandbox; the honest boundary of the agent is the account it runs as.
  What is and is not protected is written in
  [`docs/AGENT-SAFETY.md`](docs/AGENT-SAFETY.md).


## Why not just another harness?

The five differences that matter, each one measured:

1. **The agent reads live buffers, not files scraped from disk.**
   Unsaved text is context; an edit checks the modification tick and
   becomes one native undo step.
2. **It runs in its own Emacs.** A separate clean process (`-Q --batch`,
   wave 192); your editor never waits, and the bridge to its live buffers
   is off until you approve it.
3. **The model can only call registered tools.** Named tools, validated
   arguments, a permission policy per effect — Bash is one grant, not the
   substrate (D9).
4. **The journal is append-only JSONL.** Context, approvals and cost are
   projections of events; compaction adds, it never erases.
5. **Yeah develops Yeah.** 10 of 111 waves were made through the kernel
   itself — 9.0%, measured 2026-12-16, after wave i126
   (`sh scripts/fixed-point-share`), not claimed.

A difference that is not measured is a slogan. The field study of how
the community reacts to all this is
[The Yeah Journal of Unread Documentation](https://11111000000.github.io/yeah/journal/) —
issue 1 has `n = 30`, zero opened READMEs and one reviewer who wrote the
specification without noticing.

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

On the Emacs application for Android -- no git, no tar, no curl: download
[install/yeah-android-fetch.el](install/yeah-android-fetch.el) into a
directory the application reads, load it with `M-x load-file`, and run
`M-x yeah-android-fetch`.  The analysis of the attached run:
[docs/ANDROID-ATTACHED-RUN.md](docs/ANDROID-ATTACHED-RUN.md).

Or take [Yeah Mobile](https://11111000000.github.io/yeah/mobile/): one APK
that carries the whole stack — a Unix machine at the bottom (busybox, git,
ssh, scp, ssh-keygen, curl with TLS), a Lisp machine on top of it (Emacs
31.1), and the agent inside.  The agent updates over the air; the key and
the sessions survive updates.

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
```

The variable that names this file is read by the Emacs of the person,
not by the service: set it in your own init file, before any service
exists.  A file that is loaded only when the variable already names it
cannot name itself -- the setq does not belong inside
`service-init.el`, or the service never learns the file is there:

```elisp
;; in your init.el, not in service-init.el
(setq yeah-service-init-file "~/.config/yeah/service-init.el")
```

And the service Emacs is clean: it starts with `-Q`, and the only
directory on its load path is the `lib` of Yeah.  A service init file
that configures gptel puts gptel on its own load path first -- a plain
`(require 'gptel)` kills the service before its socket exists, and the
client answers that there is no service while the reason sits in the
buffer ` *yeah service default*`:

```elisp
(add-to-list 'load-path "~/.emacs.d/elpa/gptel-<version>")
(require 'gptel)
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

## What v0.25.0 carries

- **The permissions of the person are a thing they can see.**  The
  approval question asks one line and unfolds the paperwork behind
  `d' (i230, i232); the ledger of the standing grants shows what the
  person gave and takes it back by one tap, and the answer `a' for
  Bash covers the next call of the tool — the key of a grant is the
  thing the action acts on, not the text of the command (i231, i241:
  the repair the phone needed).
- **Two roads of evaluation.**  Emacs Lisp runs in the living Emacs
  behind one explicit, revocable grant (i233) and in a child Emacs
  that is always there (i234): the print cuts while it prints, the
  last value is the answer, and the job ledger forgets.
- **The type of Yeah is Fira.**  Every surface reads in Fira Code and
  Fira Sans and the site ships the same pair (i237–i239); the prose of
  a message reads as prose (i236), the mode line is composed like a
  NANO line (i242) and carries the icon of its kind (i246).
- **The walk of the screens.**  Every interactive command of the
  kernel opens its surface or refuses by user-error, with no timer,
  process or minibuffer left behind, and the walk names every
  interactive command of lib/ (i243) — three screens it caught are
  repaired here.
- **The hygiene the release audit found.**  The docstrings of lib pass
  checkdoc again and a control is a command without a prose tail
  (i244); the composer repair exists once (i239); the station checks
  its temporary directory before its children run (i240).
- **The phone road.**  The approval raise road is absorbed into the
  kernel (i220), the tap walks the road of RET (i221), the attached
  approval survives a loaded gate (i215), and the type steps down in a
  small frame (i235).
- **The benchmark page draws what the runner wrote (i245, i248–i250).**

Releases 0.8.0 and 0.9.0 shipped as the `VERSION` file alone, so this
version carries their work in the README too and makes every copy of
the number agree: the package now names its floor honestly.

- **The service survives a dead sibling.** A socket whose service died
  is swept before the next start, a refused connection reads as "not
  ready" and waits, a reopened service continues its transcript instead
  of multiplying journals and windows, and a service without a model
  says so and names `yeah-service-init-file` as the road to one (waves
  191–193).
- **The start of Yeah is whole (0.10.2).** A service that cannot start
  falls back to the attached placement instead of dying on the time of a
  journal: the sort of the sessions compared Emacs time values with `=`
  and `>` — the pair `(1796466506701291292 . 1000000000)` of the report
  of 2026-12-07 — and its tie-break asked `car` of a file name; the times
  answer to `time-equal-p' and `time-less-p' now, and the Updated column
  of the session list renders the time it is given (wave i19).  This
  README names where `yeah-service-init-file` is set — in the init of the
  person, for a service init file cannot name itself — and what a service
  init that configures gptel must carry: the load path of gptel, because
  the service Emacs is clean and a plain `(require 'gptel)' kills it
  before its socket exists.  And the install of the attached placement
  removes the stale byte-code of the last install before anything loads
  from the copy: `load-prefer-newer' is nil by default, a fresh `.el` was
  losing to a stale `.elc`, and the machine kept serving the kernel of
  the day before.
- **The extension API is real.** A tool registered by
  `yeah-tools-register` in the init file of a clean service runs: the
  model calls it by name, the result returns, the journal records the
  call, and the permission question follows the declared risk, not the
  built-in names (wave 194).
- **Skills are declarative and read-only.** A session discovers
  agentskills.io-compatible folders, the model sees only a compact
  catalog until it activates a skill, and references and assets are read
  as files; bundled scripts are not executed, and the optional
  `allowed-tools` field is advisory only.
- **The interface opens as a chat.** The conversation sits on top, the
  bookkeeping of a run folds into quiet lines, no record renders as a
  raw plist, and a fresh session opens with the composer.
- **The recovery release (0.8.0).** A request of the model has a bound
  of its own (240 s, re-armed by provider activity); the bounded retry
  waits before it asks again (wave i15); a run the provider silenced
  counts as a failure of the agent (wave i13, the decision of the
  owner); a run whose backend is spent continues on the model of
  another backend, with the fallback written into the journal (wave
  i14).
- **The continuation is bounded and visible (0.10.1).** The leg that
  carries the results of the tools back to the model was the one leg
  without a bound: a tool-call answer settled the request, and the
  eight stalled turns of 2026-12-05 hung on it.  Now the answer settles
  nothing, the bound re-arms when a result is delivered, and the
  continuation writes its own `request-started` record (wave i17).
- **The parity wave (i14).** A session reads `AGENTS.md` of the
  workspace into its system prompt, the answer streams to the client as
  it is written, the window of the model is a defcustom (48000
  characters), and the benchmark grew from ten tasks to twenty-one.
- **The measurement release (0.9.0).** Every wave from i12 on names its
  maker, and `scripts/fixed-point-share` counts the share of the waves
  made through Yeah: 10 of 111 marked waves, 9.0% (2026-12-16,
  after wave i126, `sh scripts/fixed-point-share`) — the first wave made through the kernel
  (wave i20, a live session that edited, verified and finished) grew into
  a road of live sessions that carry their own waves, and the journals of
  the sessions are the evidence.
- **The loop reads itself (i21).** The review of the live session of
  2026-12-08 tells the truth about the first self-development attempt:
  the turn that started the method never learned its green verdict and
  polled a frozen log until the owner interrupted it.  The reading is
  `docs/archive/SESSION-REVIEW-2026-12-08.md`, and the three traps of the loop
  are written into the trap log of `ELISP_BEST_PRACTICES.md`
  (§11.24–11.26): a liveness check that matches its own command line, a
  log that is watched instead of a process that is waited for, and a
  process detached from the run that needs its answer.
- **A run is waited for, not watched (i22).** The tool `job-wait`
  closes the gap the loop fell into: a session that hands a long
  command over is answered by the settlement of the job — the state,
  the exit code and the output of the run reach the model through the
  tool — or by the expiry of its own bound, which names the handle of
  the still-running job, and the prompts of both paths name the tool
  before the first refusal (wave i22).
- **The reasoning travels whole (i23).** The bound of a reasoning
  record is its own, separate from the bound of a failure reason, and
  the operator sets it (8192 characters by default); a check on a real
  server proves the thought reaches the client whole — the wait first,
  then the reasoning with its head and its end and no marker of a cut
  (wave i23).
- **The second wave made through Yeah (i24–i29).** A live session ran
  the method of the repository and waited for its verdict with
  `job-wait` instead of watching a frozen log (wave i24) — and the
  road that run used is fenced now: the model is told a quiet command
  may still be working, the runners of the method hold a lock of the
  root, the anchors of the diagrams name the definitions instead of
  the lines that drift with every edit, a standing check requires
  every control of the specification to reach its subject, and the
  record of the reasoning is corrected — gptel delivers the reasoning
  per round of the stream, not as one assembled block (waves
  i25–i29).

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
| [`docs/AGENT-SAFETY.md`](docs/AGENT-SAFETY.md) | the map of what is and is not protected: risks, grants and the honest boundary |
| [`docs/SITE-STYLE.md`](docs/SITE-STYLE.md) | the voice of the site and of the journal — binding for every page and paper |
| [`docs/ENGINEERING.md`](docs/ENGINEERING.md) | how the project is built, tested and operated |
| [`docs/EXTENSIONS.md`](docs/EXTENSIONS.md) | the public extension contract v1, its trust boundary and the minimal external example |
| [`docs/LIVE-EVIDENCE.md`](docs/LIVE-EVIDENCE.md) | the ledger of the runs against a real provider |
| [`docs/archive/PASEO-INTEGRATION-PLAN.md`](docs/archive/PASEO-INTEGRATION-PLAN.md) | the integration with the orchestrator Paseo |
| [`docs/DECENTRALIZED-DEVELOPMENT.md`](docs/DECENTRALIZED-DEVELOPMENT.md) | the map of the decentralized development: both repos, the three contours, what is fact and what is target |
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

## Contributors

- **Igor Bykov** [@igrbkv](https://github.com/igrbkv) — testing, bug reports,
  patches
- **Roman Anysimov** [@BAIKALROMAN](https://github.com/BAIKALROMAN) —
  patches (buttons)

  (the full list lives in [`CONTRIBUTORS.md`](CONTRIBUTORS.md))

## License

- **Apache-2.0** (see `LICENSE`, `NOTICE`)

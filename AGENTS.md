# AGENTS.md — the entry point to this repository

> **Yeah** means **Yeah, Emacs Agent Harness**: a recursive acronym, the
> **Y** is the Y-combinator. The harness itself is Emacs Lisp; Emacs is
> not merely a client to an external agent. The model is reached through
> gptel, effects go through the tool registry and permission system, and
> session history is append-only JSONL.
>
> The long-term Y metaphor means bounded recursive delegation, runtime
> self-inspection and a fixed point where Yeah can develop and verify
> Yeah. These are goals, not assertions about today's prototype.
>
> This repository is governed by **math-coding**, format version 8:
> `spec.json` holds the standing specification (`schema_version: 8`) and
> the claims, `waves/*.json` holds the historical work units, and
> evidence comes from checks bound by `mathc run`. Version 4 is frozen
> and archived at `waves/spec-v4.json`; its evidence is not current.
> `docs/PLAN.md` defines the current target sequence; do not mistake an
> old wave number or a green module row for a working end-to-end
> feature.

This entry point carries the rules and the pointers. The state of the
project lives in `docs/STATUS.md` (what works today, with the numbers and
the commands that measured them), the open work in `docs/PLAN.md`, the
live runs in `docs/LIVE-EVIDENCE.md`; the full narrative of warnings
that this file carried until 2026-12-03 lives in git history (AGENTS.md
at 9445f4d and earlier).

## The two rules that are not negotiable

- **A check that cannot fail is a comment.**
- **Unknown is not pass.**

Every check has a limit (`YEAH_CHECK_TIMEOUT`). A check that reached its
limit, did not run or lost its control answers `3`. Exit codes: `0` pass,
`1` fail, `2` blocked or input error, `3` unknown. A CLI or version
mismatch of the tooling is blocked, not a successful check.

## Runs, waits and processes

- **A run is waited for, not watched.** No runner polls a log to find out
  whether a run is alive, and no runner holds a command that sleeps. The
  wait binds the agent at the shell as it binds the runner: a gate or a
  long check runs in the foreground with a patient yield, never through
  `nohup … &` plus `sleep N; tail <log>` — a run that is backgrounded is
  a run nobody owns. Measured 2026-12-29
  (`docs/archive/SESSION-REVIEW-2026-12-29.md` §8).
- **A long build is a job, not a watch.** The mobile APK build and its
  kin run as background work that reports completion (a schedule, a
  finish subscription), and the agent does not stand beside the log for
  an hour. Minutes are waited for in the foreground; hours are a job.
- **An ad-hoc command is a run the agent owns end to end.** It carries a
  `timeout` bound, and the turn that was aborted sweeps its survivors
  before the next heavy command: an aborted turn does not kill its
  children (ELISP §11.26), so `pgrep -f` the script and temp-dir names
  and kill the survivors by PID. Kill by PID, not by a pattern that
  matches the killing command: `pkill -f name` also matches the shell
  whose argv carries the name, so it kills the caller and leaves the
  target's child (ELISP §11.24). Patch code by exact string anchors,
  never a nested-quantifier regex over a whole file (ELISP §11.39).
- One implementation of the tree of processes: `scripts/lib/tree.sh`. A
  second copy of the stop of a tree is a second behaviour of the stop.
- A server goes away with the owner that started it — so a server that
  a check started goes away with the check: the life of the server is
  the socket of the life (`lib/yeah-life.el`), the owner passes it
  through `YEAH_LIFE_SOCKET`, and the file of the socket of a dead owner
  is swept by the next owner that starts a service.
- **Numbers in a report of a run come from the fields of `journal-query`**,
  each with the command that measured it and the date; a number without
  them is a memory, and a memory is not evidence (wave i48).

## The road of an unattended task

- Two roads hand a task to the agent without a person. The service
  road is `scripts/agent-task.el` over the socket of the running
  service; the batch road is `scripts/live-task-launch <task-file>
  <session> <branch>`, which makes its own worktree and runs
  `scripts/live-task-driver.el`. Both hold until the chain of
  micro-runs settles, and both answer `0` when the run answered, `1`
  when it did not, `2` when the wire or the arguments failed, `3`
  when the deadline passed.
- A client that walks away after the first turn cancels the next
  micro-run. The hand-rolled drivers of 2026-12-31 walked away 33
  times: 33 of 33 continuations died with their process, three
  journals were marked `session-orphaned`, and the work moved only
  when the orchestrator pushed it again. A driver of one's own is a
  second behaviour of the road -- hold the chain, or do not start
  the task.

## The road of a change

### In a worktree

- **The main checkout never leaves `main`.**
  `/home/az/Projects/yeah` is one working tree shared by every agent
  and by the schedule of the orchestrator: a branch that moves under a
  running process kills the process mid-read (four demonstration runs
  of 2026-12-20 died exactly so, and two waves landed as parallel
  branches of the same morning). Branch work happens in
  `git worktree add` -- for example
  `git worktree add ~/.paseo/worktrees/<slug> -b feat/<name> main` --
  and never in `git checkout` or `git switch` of this checkout.
  `main` merges, pushes and the installation run here, because this
  checkout stays on `main` forever.
- A fresh worktree inherits the tree and not the evidence of the method
  (`.math/` is not tracked) and its first gate pays for a full run:
  seed it with `./scripts/dev worktree-seed` before the first gate
  (measured 2026-12-29: `docs/archive/SESSION-REVIEW-2026-12-29.md` §8).
- Follow the stage order in `docs/PLAN.md`; do not start ACP, placements
  or sub-agents ahead of their prerequisites.
- Before creating a wave file, call `./scripts/dev wave-next` and take
  the number it names; the wave carries `"allocated_by": "wave-next"`
  and a number equal to its file name. A number picked by hand is a
  collision with a parallel agent waiting to happen (the collision of
  2026-12-13 saw wave-i105 twice).
- A pull request is a wave: a diff that changes `lib/`, `tests/`,
  `scripts/`, `plugin/`, `bench/` or `spec.json` without a new
  `waves/wave-i*.json` fails `scripts/pr-contract`, and an attestation
  that rides with the diff is a claim, never proof — the station
  re-executes the checks (`docs/CONTRIBUTING.md`).
- The constitution is a protected path: `spec.json`, `AGENTS.md`,
  `SECURITY.md`, `.github/`, `docs/CONTRIBUTING.md`,
  `docs/PR-VERIFICATION.md`, `docs/MOBILE-CONTRIBUTION-ARCHITECTURE.md`
  and `docs/SECURITY-CHECKLIST.md` change only under the
  `owner-reviewed` label.
- A mobile contribution pushes only to the user's fork, at the user's
  tap, through the `pr_create` permissioned tool
  (`docs/MOBILE-CONTRIBUTION-ARCHITECTURE.md`); a push of `origin/main`
  stays authorized only by a merge into `main`, as below. Read
  `AGENTS-MOBILE.md` before any change that could touch the phone.

### The loop inside the branch

The loop runs the short things only — `./scripts/dev parens`, the one
affected unit file, the byte-compilation, one check, one claim, one
short command — and waits for nothing by polling. The full `mathc run`,
the full unit suite and the long builds belong to the release ritual
(the decision of the owner of 2026-12-24; «Releases»), and the weekly
full gate keeps an idle tree from drifting.

### Before the merge

- `./scripts/dev gate-fast` runs once per branch, at merge readiness
  (measured 2026-12-29: `docs/archive/SESSION-REVIEW-2026-12-29.md` §8),
  and answers green;
  `./scripts/dev map` runs so the verdict of the tree is on the record.
  A red verdict of the gate stops the merge; the unknown of the map
  between full runs is accepted. A gate that answers 3 (the lock, the
  limit) reports its reason and is not silently restarted. When the map
  is stale after the week's work, the merge gate pays for the backlog
  with a raised limit: `./scripts/dev gate-fast --limit 900`.
- A merge whose fast gate is red only because of the environment merges
  with that fact named: the red is proven to live outside the tree, with
  the measurement in the merge message. The release gate is where the
  tree is proven.
- Update the documentation whenever behavior changes; update `AGENTS.md`
  if the documented workflow itself changes.

### The merge into main

A merge into `main` is the authorization for the push that follows it
and for the installation of the merged code, and for nothing else: a
push of anything else, and any other change of the machine, is asked for
as before. The three steps below are the whole of it; the agent reports
the revision it pushed and the revision it installed. The reasons are
`docs/ENGINEERING.md` §12.

```sh
# 1. the push of the merge
git push origin main

# 2. the installed copy of the core follows the merge. The find is not
#    decoration: load-prefer-newer is nil by default, so a stale .elc
#    beats a fresh .el (ELISP §11.2).
INSTALL="$HOME/.emacs.d/elpa/yeah"
git -C "$INSTALL" remote set-url origin https://github.com/11111000000/yeah.git
git -C "$INSTALL" fetch /home/az/Projects/yeah main
git -C "$INSTALL" checkout -B master FETCH_HEAD
find "$INSTALL/lib" -name '*.elc' -delete
(cd "$INSTALL" && ./scripts/dev byte-compile-all)
emacs -Q --batch --eval "(progn (require 'loaddefs) (loaddefs-generate \"$INSTALL/lib\" \"$INSTALL/lib/yeah-autoloads.el\"))"

# 3. the core of the orchestrator (yeah-acp-serve) starts again with the
#    merged code. The stop refuses to kill a service whose live turn
#    would die with it (exit 3: settle the turn first, then run the stop
#    again); the plugin also raises a dead service on its own since
#    wave i43.
scripts/service-stop
```

The core of the route of Paseo runs from the checkout of the repository
(`YEAH_ACP_LIB`); the copy in `~/.emacs.d/elpa/yeah` is the installation
of the attached placement.

## The kernel

The full conventions are `ELISP_BEST_PRACTICES.md` (§11 is the trap log)
and `docs/ENGINEERING.md` §3–§4. The ones every edit touches:

- `lib/` is Elisp only. No C, Rust or shell scripts inside the kernel.
  One feature per file: `(require 'yeah-acp)` loads `lib/yeah-acp.el`.
  The plugin of Paseo is TypeScript in `plugin/yeah-provider/`, outside
  `lib/`.
- Public symbols use `yeah-`; internal helpers use `yeah--` or the
  module's established internal prefix.
- Domain errors are `user-error` or structured tool errors, not false
  success.
- Use `let` for request-local dynamic configuration of special
  variables; use `setq` only for intended global/session mutation
  (ELISP §11.1).
- Subprocesses use `make-process`, never blocking `shell-command` in
  tools. Interactive execution never waits by spinning the event loop.
- Run context, permissions and sessions must not leak through new global
  mutable state.
- No telemetry, secret logging, global default keybindings or global
  gptel mutation.
- Development-only Nix/mathc/research clones never become runtime
  dependencies (`docs/ENGINEERING.md` §1).

## What to read, and when

| When | Read |
|---|---|
| Arriving for the first time | `README.md` — the introduction and the explicit limitations of the product |
| Before planning work | `docs/PLAN.md` §17–§18 — the open work and the open waves; §13 — the decisions only the owner makes |
| Before claiming that something works | `docs/STATUS.md` — the live numbers, each with the command that measured it and the date |
| Before a change of the kernel | `docs/ARCHITECTURE.md` — the normative target; `ELISP_BEST_PRACTICES.md`; `docs/ENGINEERING.md` |
| Before a change that can touch the phone | `AGENTS-MOBILE.md` |
| Before a contribution | `docs/CONTRIBUTING.md` — the wave as the unit, the pre-flight, the negative procedures |
| Before a page of the site or the journal | `docs/SITE-STYLE.md` — the voice, binding for every page; `docs/SITE-DESIGN.md` — the frame |

Every session review, incident report, gap analysis and quality plan is
**a reading of a past tree** — it describes the kernel as it stood on
the date in its title — and lives in `docs/archive/`; a new one is
written there directly, not in `docs/`. Before treating a defect it
names as open work, check the current `docs/STATUS.md` and
`./scripts/dev map` (the «Repaired on…» marks of `docs/PLAN.md` §17 say
what later waves closed) and never copy a defect from an old reading
into a new plan without that check. Where the plan documents of the
past went is `docs/PLAN.md` §3;
the order of the work on the integration with Paseo is
`docs/archive/plan-history.md` §19.

If two sources contradict each other, report the contradiction in the
open work item. Never resolve it by silently making documentation more
optimistic.

## Releases

### The release of a tag

A release is a merge with a name, and it is one procedure, not an
investigation: the tree is clean, `gate-fast` answers green and the map
is on the record; the version advances the one source (`VERSION`,
wave i77); `./scripts/dev release <version> "<subject: waves and
theme>"` bumps the source everywhere, verifies the check of the one
source, commits `chore(release): vX.Y.Z` and creates the annotated tag
(`--dry-run` prints the plan); `git push origin main vX.Y.Z` delivers
the merge and the name together, and the push of the tag is asked for
by the release request. The long checks — the full `mathc run`, the
full unit suite, the long builds — run here, once, right before the tag
(the decision of the owner of 2026-12-24). The command never pushes and never runs
the gate; the caller owns both. The message of the tag is the release
note: the subject names the waves and the theme, the body carries their
bullets -- the shape of `v0.11.0` is the convention. The steps and their
reasons are `docs/ENGINEERING.md` §13.

### The changelog

`CHANGELOG.md` changes in the release commit, not after it: a section
per version, newest first, ISO dates, one bullet per user-visible
change. The tag message and the release notes quote the section; a fact
is said once at the source and copied verbatim. The mobile builds keep
their own `CHANGELOG.md` in yeah-mobile, and the `*mobile*` page quotes
it.

### The release of a mobile build

The builds of Yeah Mobile are released in the
[yeah-mobile](https://github.com/11111000000/yeah-mobile) repository
(`scripts/publish-release.sh vX.Y`; the procedure is the entry point of
that repository, `yeah-mobile/AGENTS.md`). When a release is published
there, the same release lands on the `*mobile*` page of the site: the
version in the header line, in the hero and in the button; the button
pointing at the release asset (`releases/download/vX.Y/…`, never `raw/`
— GitHub counts a release asset and never counts a raw file); the
sha256 of the artifact; a line in the journal of builds. The change of
the page passes the usual merge gate.

## The gate

One run of the method at a time (wave i26): the runners hold the run
lock of the root while the method copies the tree, so a gate that starts
beside another waits its turn (`YEAH_LOCK_WAIT`) and answers 3 when the
lock is not given in time. A run that outlived its runner, and the
copies it made (`mathc-v5-<pid>-<n>` in the temporary directory), are
swept by the next runner of the same root (wave i40) and left alone
while the run is alive.

| Runner | What it owns |
|---|---|
| `scripts/gate` | the run of the method: it starts a run that was killed again and writes the map when the run ends |
| `scripts/live-pilot` | the tree of the run: the group of the run, its children, the limit of the time |
| `scripts/dev-timeout` | one check: the limit of the check, and the answer 3 (unknown) when the limit is reached |
| `scripts/lib/tree.sh` | the one implementation of the tree of processes |

| Variable | Meaning | Default |
|---|---|---|
| `YEAH_CHECK_TIMEOUT` | the limit of one check, in seconds | 120 |
| `YEAH_GATE_TIMEOUT` | the limit of one attempt of the gate, in seconds | 1800 |
| `YEAH_GATE_ATTEMPTS` | how many times a killed run is started again | 3 |
| `YEAH_LOCK_WAIT` | how long a runner waits for the run lock, in seconds | 1800 |
| `YEAH_LIFE_SOCKET` | the socket of the life of the owner | — |

The full gate is a weekly ritual: the schedule of the orchestrator
starts it once a week in this checkout, it runs again before every
release (owner decision of 2026-12-24), and its red or unknown verdict
stops work until it is settled. Do not run the full gate per merge: on
this host it costs 15--25 minutes. The cadence of the gates is fixed by
the owner (2026-12-03, revised on 2026-12-09).

## The method

Start with the map when the compatible method binary is available:
`./scripts/dev map`.

A claim has a scope, requirement, falsifier, register and **control**.
The control breaks the subject and must make the check fail by a real
assertion, not merely by making the test unreadable or crashing Emacs.
A claim whose control has not bitten is not established. Every feature
needs an observable end-to-end check appropriate to its layer. The
assertion observes the consequence, not the object's identity: a
cancelled timer keeps its `eq` identity and reveals nothing, so an
identity-only check passes on the broken subject (2026-12-29, the
scroll-hints settle timer -- the check asks `memq` of the timer list,
not `eq` of the slot).

A placeholder that returns success is also a failed implementation.
Public scenarios must be tested end to end, not inferred from the
presence of a function or module.

## The commands

```sh
nix develop                 # the pinned toolchain: Emacs 31.1 with xwidgets
                            # (emacs30 is the compatibility stand), mathc, node 22
nix run .#map               # the same map, with the pinned tools
./scripts/dev help                  # the list of subcommands
./scripts/dev parens                # the paren inner loop: check-parens over lib/*.el
./scripts/dev byte-compile-all      # kernel compiles clean, with no warnings
./scripts/dev ert tests/unit/*.el   # unit tests
./scripts/dev check tests/checks/*  # canaries bound to claims
./scripts/dev map                   # claims, states and uncovered surface
./scripts/dev run                   # execute checks and bind evidence
./scripts/dev gate                  # run, then map; exit code is the verdict
# Opt-in real model call; credentials come from the environment:
emacs -Q --batch -L /path/to/gptel -L lib -l tests/live/live-model-call.el
```

`scripts/dev` needs Emacs on `PATH` (or `EMACS`). Method commands also
need a compatible math-coding binary on `PATH` or in `MATHC`. The gptel
is not part of this repository: the path of it is named by the command
(`/path/to/gptel` above is the installed package, for example
`~/.emacs.d/elpa/gptel-20261104.2111`). Every live model run of a test
goes on the cheap GLM model (`glm-5.3-flash`); the provider removed by
the owner's decision of 2026-12-08 (`docs/PLAN.md` §13) stays removed,
and a large model is not a test target unless the owner names it for
that run.

<!-- math-coding:begin -->
## math-coding in this project

Yeah is an Emacs Lisp agent harness: the harness runs in a dedicated Emacs process (the service placement); the model goes through gptel, every tool goes through the registry and the permission system, the session log stays append-only, and the editor reaches it through the bridge or an ACP/MCP client

92 claim(s).

```sh
mathc run --changed # daily
mathc run # full gate
```

Verbs: mathc help mathc init mathc goal mathc environment mathc copy-excludes mathc add mathc run mathc map mathc next mathc context mathc waive mathc record mathc install mathc doctor mathc compact mathc adopt mathc import-adr mathc import-junit mathc authorize mathc approve mathc re-evaluate mathc review-source mathc review-decision mathc migrate mathc mcp mathc archive mathc bundle mathc amend mathc dormant mathc activate
<!-- math-coding:end -->

# AGENTS.md — the entry point to this repository

> **Yeah** means **Yeah, Emacs Agent Harness**: a recursive acronym, the
> **Y** is the Y-combinator. The harness itself is
> Emacs Lisp; Emacs is not merely a client to an external agent. The model is
> reached through gptel, effects go through the tool registry and permission
> system, and session history is append-only JSONL.
>
> The long-term Y metaphor means bounded recursive delegation, runtime
> self-inspection and a fixed point where Yeah can develop and verify Yeah.
> These are goals, not assertions about today's prototype.
>
> This repository is governed by **math-coding**, format version 8:
> `spec.json` holds the standing specification (`schema_version: 8`) and the
> claims, `waves/*.json` holds the historical work units, and evidence comes
> from checks bound by `mathc run`.  Version 4 is frozen and archived at
> `waves/spec-v4.json`; its evidence is not current.
> `docs/PLAN.md` defines the current target sequence; do not mistake an old
> wave number or a green module row for a working end-to-end feature.

This entry point carries the rules and the pointers.  The state of the
project, the open work and the live evidence live in the documents below;
the full narrative of warnings that this file carried until 2026-12-03
lives in git history (AGENTS.md at 9445f4d and earlier) and its live
content lives in `docs/STATUS.md`, `docs/PLAN.md` and
`docs/LIVE-EVIDENCE.md`.

## Read first, in this order

1. `README.md` — the introduction and the explicit limitations of the
   product, for a reader who arrives for the first time.
2. `AGENTS-MOBILE.md` — the mobile road.  Yeah has a second
   repository (yeah-mobile, the Android build), and every change that
   can touch the phone lands there or rides the sync into it.  Read
   it before any change that could touch the phone.
3. `docs/STATUS.md` — the state of the project: what works today, what is
   open, and the numbers with the command that measured them.  Every number
   of that file carries a date and a command; a number without them is a
   memory, and a memory is not evidence.
4. `docs/ARCHITECTURE.md` — the normative target: purpose, ten decisions,
   contracts, security, placements and non-goals.
5. `docs/PLAN.md` — the live plan: the baseline, the stage map, the release
   gates, the owner decisions (§13), the open work (§17) and the open waves
   (§18). The closed stage details and the wave history live in
   `docs/archive/plan-history.md` (the split of 2026-12-03, wave 182).
6. `docs/ENGINEERING.md` — binding dependency, infrastructure, library,
   process, security, testing and packaging practices.
7. `spec.json` — the standing machine-checked specification.
8. `waves/*.json` — existing math-coding units, with intent, check, promise
   and objection.
9. `ELISP_BEST_PRACTICES.md` — kernel Elisp conventions; §11 is the trap log.
10. `lib/yeah-*.el` — the implementation, one feature per file.
11. `docs/SITE-STYLE.md` — the voice of the site and of the journal
    (`site/journal/`): the style of a humorous article in a scientific
    journal — ironic, deadpan, binding for every page and every paper.
    `docs/SITE-DESIGN.md` owns the frame; `docs/SITE-STYLE.md` owns
    the prose.
12. `docs/archive/PASEO-INTEGRATION-PLAN.md` — archived on 2026-12-21: the
   order of the work lives in `docs/archive/plan-history.md` §19, and the
   open gaps of the ACP surface are distilled in `docs/PLAN.md` §17.1; the
   plugin of Paseo lives in `plugin/yeah-provider/` (TypeScript, outside
   `lib/`, which stays Elisp only).
13. `docs/archive/plan-history.md` §19 — the order of the work on the
    integration: the waves, the four points outside the plan of the owner,
    and the decisions that only the owner may make (moved out of
    `docs/PLAN.md` by the split of 2026-12-03).
14. `docs/archive/ARCHITECTURE-CATCHUP-PLAN.md` — archived on 2026-12-21:
    the tracks A–E are landed, and the verdict of the tree is
    `./scripts/dev map`.
15. `docs/CONTRIBUTING.md` — the contract of a contribution: the wave as
    the unit, the attestation as a claim the station re-executes, the
    protected paths and the negative procedures.

If two sources contradict each other, report the contradiction in the open
work item. Never resolve it by silently making documentation more optimistic.

If two sources contradict each other, report the contradiction in the open
work item.  Never resolve it by silently making documentation more
optimistic.

## Working rules

- **The main checkout never leaves `main`.**
  `/home/az/Projects/yeah` is one working tree shared by every agent
  and by the schedule of the orchestrator: a branch that moves under a
  running process kills the process mid-read (four demonstration runs
  of 2026-12-20 died exactly so, and two waves landed as parallel
  branches of the same morning).  Branch work happens in
  `git worktree add` -- for example
  `git worktree add ~/.paseo/worktrees/<slug> -b feat/<name> main` --
  and never in `git checkout` or `git switch` of this checkout.
  `main` merges, pushes and the installation run here, because this
  checkout stays on `main` forever.
- Follow the stage order in `docs/PLAN.md`; do not start ACP, placements or
  sub-agents ahead of their prerequisites.
- Before creating `waves/wave-iN.json`, call `./scripts/dev wave-next` and
  take the number it names; the wave carries `"allocated_by": "wave-next"`
  and a number equal to its file name.  A number picked by hand is a
  collision with a parallel agent waiting to happen (the collision of
  2026-12-13 saw wave-i105 twice).
- Every new claim needs a control shown to bite. Every feature needs an
  observable end-to-end check appropriate to its layer.
- A pull request is a wave: a diff that changes `lib/`, `tests/`,
  `scripts/`, `plugin/`, `bench/` or `spec.json` without a new
  `waves/wave-iNNN.json` fails `scripts/pr-contract`, and an
  attestation that rides with the diff is a claim, never proof — the
  station re-executes the checks.
- The constitution is a protected path: `spec.json`, `AGENTS.md`,
  `SECURITY.md`, `.github/`, `docs/CONTRIBUTING.md`,
  `docs/PR-VERIFICATION.md`, `docs/MOBILE-CONTRIBUTION-ARCHITECTURE.md`
  and `docs/SECURITY-CHECKLIST.md` change only under the
  `owner-reviewed` label.
- A mobile contribution pushes only to the user's fork, at the user's
  tap, through the `pr_create` permissioned tool
  (`docs/MOBILE-CONTRIBUTION-ARCHITECTURE.md`); a push of `origin/main`
  stays authorized only by a merge into `main`, as below.
- `lib/` is Elisp only. No C, Rust or shell scripts inside the kernel.
- One feature per file; `(require 'yeah-acp)` loads `lib/yeah-acp.el`.
- Public symbols use `yeah-`; internal helpers use `yeah--` or the module's
  established internal prefix.
- Domain errors are `user-error` or structured tool errors, not false success.
- Use `let` for request-local dynamic configuration of special variables;
  use `setq` only for intended global/session mutation. See ELISP §11.1.
- Subprocesses use `make-process`, never blocking `shell-command` in tools.
- Interactive execution never waits by spinning the event loop.
- One implementation of the tree of processes: `scripts/lib/tree.sh`.  A second
  copy of the stop of a tree is a second behaviour of the stop.
- The run of the method is waited for, not watched: no log is polled to find out
  whether a run is alive, and no runner holds a command that sleeps.
- The wait binds the agent at the shell as it binds the runner: a gate or a
  long check runs in the foreground with a patient yield, never through
  `nohup … &` plus `sleep N; tail <log>` — a run that is backgrounded is a
  run nobody owns.  Measured 2026-12-29: 45 sleep-poll calls burned 129
  minutes in two days — 80 of them beside gates, 46 beside the Android
  build (the timelines of Paseo and `.math/v7/runs.jsonl`).
- `gate-fast` runs once per branch, at merge readiness; the loop inside the
  branch is `parens`, the one affected unit file and the byte-compilation —
  seconds, not the method.  A gate that answers 3 (the lock, the limit)
  reports its reason and is not silently restarted.  Measured 2026-12-29:
  branches paid 2–5 gate-fast runs each, and a fresh worktree paid a full
  87/87 run (525 s) because the evidence of `.math/` does not travel with
  `git worktree add`.
- A long build is a job, not a watch: the mobile APK build and its kin run
  as background work that reports completion (a schedule, a finish
  subscription), and the agent does not stand beside the log for an hour.
- An ad-hoc command is a run the agent owns end to end: it carries a
  `timeout` bound, and the turn that was aborted sweeps its survivors
  before the next heavy command.  An aborted turn does not kill its
  children -- the exec shell dies and the python or emacs under it is
  adopted by init and keeps burning a core (ELISP §11.26).  After an
  abort, `pgrep -f` the script and temp-dir names and kill the survivors
  by PID.  Kill by PID, not by a pattern that matches the killing
  command: `pkill -f ctrl-bite` also matches the shell whose argv carries
  `ctrl-bite`, so it kills the caller and leaves the target's child
  (ELISP §11.24).  Patch code by exact string anchors, never a
  nested-quantifier regex over a whole file: that is an unbounded run
  wearing a one-liner's clothes (ELISP §11.39).  Measured 2026-12-29:
  such a regex in a control-proof script burned 97 % of one core for
  ~58 minutes beside the v0.71 build, and the aborted turn left it an
  orphan.
- A server goes away with the owner that started it: the life of the server is
  the socket of the life (`lib/yeah-life.el`), and the owner passes it through
  `YEAH_LIFE_SOCKET`.
- Every check has a limit (`YEAH_CHECK_TIMEOUT`), and a check that reached the
  limit answers 3 — unknown, never pass.
- Run context, permissions and sessions must not leak through new global
  mutable state.
- No telemetry, secret logging, global default keybindings or global gptel
  mutation.
- Numbers in a report of a run come from the fields of `journal-query`, each
  with the command that measured it and the date; a number without them is a
  memory, and a memory is not evidence (wave i48).
- Development-only Nix/mathc/research clones never become runtime dependencies.
- A merge into `main` is the authorization for the push that follows it and
  for the installation of the merged code: the agent pushes that merge to
  `origin/main`, updates the installed copy of the core, regenerates its
  autoloads and lets the core of the orchestrator start again, so that the
  next run of the agent is a run of the code that was just merged.  The
  authorization covers that push and that installation and nothing else: a
  push of anything else, and any other change of the machine, is asked for
  as before.  The steps are in "The merge into main" below and in
  `docs/ENGINEERING.md`.
- **The merge gate is `gate-fast` and the map.**  Before the merge into
  `main`, `./scripts/dev gate-fast` runs and answers green, and
  `./scripts/dev map` runs so the verdict of the tree is on the record; a
  red verdict of the gate stops the merge, and the unknown of the map
  between full runs is accepted (unknown is not pass, and the weekly full
  run recomputes it).  The full gate is a weekly ritual: the schedule of
  the orchestrator starts it once a week in this checkout, it runs again
  before every release (owner decision of 2026-12-24), and its red or
  unknown verdict stops work until it is settled.  When the map is stale
  after the week's work, the merge gate pays for the backlog with a raised
limit: `./scripts/dev gate-fast --limit 900`.

**The long checks run before a release (owner decision of
2026-12-24).**  Coding avoids long runs of anything: the full
`mathc run`, the full unit suite, the long builds and every other run
that holds minutes belong to the release ritual and run once, on the
tree that is about to be tagged, right before the tag.  The coding loop
runs the short things only: `parens`, one unit file, one check, one
claim, one short command — and waits for nothing by polling.  A merge
whose fast gate is red only because of the environment (the red is
proven to live outside the tree, with the measurement in the merge
message) merges with that fact named; the release gate is where the
tree is proven.  The weekly full gate stays the ritual that keeps an
idle tree from drifting.

The detailed rationale and additional rules are in `docs/ENGINEERING.md` and
`ELISP_BEST_PRACTICES.md`. Update documentation whenever behavior changes;
update `AGENTS.md` if the documented workflow itself changes.

### The merge into main

The merge into `main` is the authorization for the push that follows it and
for the installation of the merged code.  The three steps below are the
whole of it; the agent reports the revision it pushed and the revision it
installed.

```sh
# 1. the push of the merge
git push origin main

# 2. the installed copy of the core follows the merge
INSTALL="$HOME/.emacs.d/elpa/yeah"
git -C "$INSTALL" remote set-url origin https://github.com/11111000000/yeah.git
git -C "$INSTALL" fetch /home/az/Projects/yeah main
git -C "$INSTALL" checkout -B master FETCH_HEAD
find "$INSTALL/lib" -name '*.elc' -delete
(cd "$INSTALL" && ./scripts/dev byte-compile-all)
emacs -Q --batch --eval "(progn (require 'loaddefs) (loaddefs-generate \"$INSTALL/lib\" \"$INSTALL/lib/yeah-autoloads.el\"))"

# 3. the core of the orchestrator starts again with the merged code:
#    the stop refuses to kill a service whose live turn would die with
#    it (exit 3: settle the turn first, then run the stop again), and
#    the plugin also raises a dead service on its own since wave i43
scripts/service-stop
```

The core of the route of Paseo runs from the checkout of the repository
(`YEAH_ACP_LIB`), so it reads the merged code when it starts; the copy in
`~/.emacs.d/elpa/yeah` is the installation of the attached placement, and
the Emacs that loads it reads the merged code when it starts.

The `find` and the byte-compilation inside step 2 are not decoration: the
checkout updates the sources but leaves the `.elc` of the last install in
place, `load-prefer-newer` is nil by default, and a fresh `.el` loses to
a stale `.elc` -- the copy keeps serving the kernel of the day before and
says so only in a warning that reads like a note.  The install removes
the old byte-code and compiles the fresh sources clean before the
autoloads are written again.  Measured on 2026-12-07: without the
removal the copy answered a defect the merge had already fixed, and with
the removal the compile of the same sources is clean and the copy finds
the newest session the merge taught it to find.



### The release of a tag

A release is a merge with a name, and it is one procedure, not an
investigation: the tree is clean, `gate-fast` answers green and the map
is on the record; the version advances the one source (`VERSION`,
wave i77); `./scripts/dev release <version> "<subject: waves and
theme>"` bumps the source everywhere, verifies the check of the one
source, commits `chore(release): vX.Y.Z` and creates the annotated tag
(`--dry-run` prints the plan); `git push origin main vX.Y.Z` delivers
the merge and the name together, and the push of the tag is asked for
by the release request.  The message of the tag is the release note:
the subject names the waves and the theme, the body carries their
bullets -- the shape of `v0.11.0` is the convention.  The command
never pushes and never runs the gate; the caller owns both.  The
detailed steps and their reasons are `docs/ENGINEERING.md` §13.

### The release of a mobile build

The builds of Yeah Mobile are released in the
[yeah-mobile](https://github.com/11111000000/yeah-mobile) repository,
and the `*mobile*` page of the site carries the current one.  When a
release is published there (`scripts/publish-release.sh vX.Y`; the
procedure is the entry point of that repository, `yeah-mobile/AGENTS.md`),
the same release lands on the page: the version in the header line, in
the hero and in the button, the button pointing at the release asset
(`releases/download/vX.Y/…`, never `raw/` — GitHub counts a release
asset and never counts a raw file), the sha256 of the artifact and a
line in the journal of builds.  The change of the page passes the
usual merge gate.

### The changelog

`CHANGELOG.md` changes in the release commit, not after it: a section
per version, newest first, ISO dates, one bullet per user-visible
change.  The tag message and the release notes quote the section; a
fact is said once at the source and copied verbatim.  The mobile
builds keep their own `CHANGELOG.md` in yeah-mobile, and the
`*mobile*` page quotes it.

The gate is one foreground runner.  `./scripts/dev gate` is `scripts/gate`; the
gate waits for the run of the method instead of watching it.  No runner in this
repository polls a log to find out whether a run is alive, and no runner holds a
command that sleeps.

One run of the method at a time (wave i26): the runners hold the run lock of
the root while the method copies the tree, so a changed gate that starts
beside a full gate waits its turn instead of colliding the copies -- the red
map of 2026-12-03 and the race of 2026-12-08 were both two runs sharing one
root, and the lock is an open file description, so a killed run releases it
with its descriptors.

A method run that outlived its runner is swept by the next runner of the
same root (wave i40): the sweep finds the method runs of the root that
have no live runner for a parent (`live-pilot', `scripts/dev run',
`scripts/gate') and stops them with the one stop of `scripts/lib/tree.sh'
-- a run started by hand belongs to nobody, and a run that belongs to
nobody is swept.  The
wait for the lock is bounded (`YEAH_LOCK_WAIT', the limit of the gate when
the gate names one): a runner that arrived second answers 3 (unknown) when
the lock is not given in time, and unknown is not pass.

The cadence of the gates is fixed by the owner (2026-12-03, revised on
2026-12-09): **a merge answers `./scripts/dev gate-fast` (the claims the
change touched) plus the unit tests and the byte-compilation, and runs
`./scripts/dev map` for the record; the full gate runs once a week** on the
schedule of the orchestrator, which starts it in this checkout while the
run lock keeps it beside development work, and the map verdict may stay
unknown between full runs -- unknown is not pass, and the weekly full run
is what recomputes the map of the whole specification.  Do not run the full
gate per merge: on this host it costs 15--25 minutes, and a day of
twenty-five merges would spend hours waiting for it.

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
| `YEAH_LIFE_SOCKET` | the socket of the life of the owner | — |

The life of a server is a socket, not a poll: `lib/yeah-life.el` describes it,
the server watches it, and the file of the socket of a dead owner is swept by
the next owner that starts a service.  An owner passes its socket of life
through `YEAH_LIFE_SOCKET`, so a server that a check started goes away with the
check.

The copies of a run of the method (`mathc-v5-<pid>-<n>` in the temporary
directory) belong to the run that made them: they are swept when that run is
gone and left alone while it is alive.

## The method

Start with the map when the compatible method binary is available:

```sh
./scripts/dev map
```

A claim has a scope, requirement, falsifier, register and **control**. The
control breaks the subject and must make the check fail by a real assertion,
not merely by making the test unreadable or crashing Emacs. A claim whose
control has not bitten is not established.
The assertion observes the consequence, not the object's identity: a
cancelled timer keeps its `eq` identity and reveals nothing, so an
identity-only check passes on the broken subject (2026-12-29, the
scroll-hints settle timer -- the check asks `memq` of the timer list, not
`eq` of the slot).

Two rules are not negotiable:

- **A check that cannot fail is a comment.**
- **Unknown is not pass.**

A placeholder that returns success is also a failed implementation. Public
scenarios must be tested end to end, not inferred from the presence of a


Start with the map when the compatible method binary is available:

```sh
./scripts/dev map
```

A claim has a scope, requirement, falsifier, register and **control**. The
control breaks the subject and must make the check fail by a real assertion,
not merely by making the test unreadable or crashing Emacs. A claim whose
control has not bitten is not established.

Two rules are not negotiable:

- **A check that cannot fail is a comment.**
- **Unknown is not pass.**

A placeholder that returns success is also a failed implementation. Public
scenarios must be tested end to end, not inferred from the presence of a
function or module.

## The commands

```sh
nix develop                 # the pinned toolchain: Emacs 30.2, mathc, node 22
nix run .#map               # the same map, with the pinned tools
./scripts/dev help                  # the list of subcommands
./scripts/dev byte-compile-all      # kernel compiles clean, with no warnings
./scripts/dev parens                # the paren inner loop: check-parens over lib/*.el
./scripts/dev ert tests/unit/*.el   # unit tests
./scripts/dev check tests/checks/*  # canaries bound to claims
./scripts/dev map                   # claims, states and uncovered surface
./scripts/dev run                   # execute checks and bind evidence
./scripts/dev gate                  # run, then map; exit code is the verdict
# Opt-in real model call; credentials come from the environment:
emacs -Q --batch -L /path/to/gptel -L lib -l tests/live/live-model-call.el
```

The gptel is not part of this repository: the path of it is named by the
command (`/path/to/gptel` above is the installed package, for example
`~/.emacs.d/elpa/gptel-20261104.2111`), and the live run asks a real model
on the cheap GLM model (`glm-5.3-flash`).

Every live model run of a test goes on the cheap GLM model
(`glm-5.3-flash`); the provider removed by the owner's decision of
2026-12-08 (`docs/PLAN.md` §13) stays removed, and a large model is not a
test target unless the owner names it for that run.

`scripts/dev` needs Emacs on `PATH` (or `EMACS`).  Method commands also need a
compatible math-coding binary on `PATH` or in `MATHC`.  A CLI/version mismatch
is blocked tooling, not a successful check.  Exit codes are: `0` pass, `1`
fail, `2` blocked/input error and `3` unknown.  Unknown is never pass.


<!-- math-coding:begin -->
## math-coding in this project

Yeah is an Emacs Lisp agent harness: the harness runs in a dedicated Emacs process (the service placement); the model goes through gptel, every tool goes through the registry and the permission system, the session log stays append-only, and the editor reaches it through the bridge or an ACP/MCP client

79 claim(s).

```sh
mathc run --changed # daily
mathc run # full gate
```

Verbs: mathc help mathc init mathc goal mathc environment mathc add mathc run mathc map mathc next mathc context mathc waive mathc record mathc install mathc doctor mathc compact mathc adopt mathc import-adr mathc import-junit mathc authorize mathc approve mathc re-evaluate mathc review-source mathc review-decision mathc migrate mathc mcp mathc archive mathc bundle mathc amend mathc dormant mathc activate
<!-- math-coding:end -->

## Where the state and the history live

- `docs/STATUS.md` — the live numbers with the commands that measured them.
- `docs/PLAN.md` §17 — the open work and the decisions only the owner makes;
  §18 — the plan of the open waves. The closed wave history (the old §16,
  both parts) lives in `docs/archive/plan-history.md`.
- `docs/LIVE-EVIDENCE.md` — the live runs, with commands, dates and outcomes.
- `docs/archive/GAPS-2026-11.md`, `docs/archive/IMPROVEMENTS-2026-12-03.md` —
  archived on 2026-12-21: readings of past trees; what is still open is
  distilled in `docs/PLAN.md` §17.
- `docs/archive/SESSION-REVIEW-2026-12-03.md` — archived on 2026-12-21
  (with the older session reviews): the review of the live session
  «Проанализируй Этот проект»: the same task died of context overflow on
  2026-11-30 and completed on 2026-12-03 on the code of the waves 151–157.
- Every session review, incident report, gap analysis and quality plan is
  **a reading of a past tree** and lives in `docs/archive/` — a new one
  is written there directly, not in `docs/`. It describes the kernel as
  it stood on the date in its title, not the current version. The
  defects it names may have been repaired by later waves (the archived
  ledger `docs/archive/plan-2026-12-21.md` §17.1 carries the
  «Repaired on…» marks) or replaced by new ones; before treating any of
  them as open work, check the current `docs/STATUS.md` and
  `./scripts/dev map`, and never copy a defect from an old reading into a
  new plan without that check.
- `ELISP_BEST_PRACTICES.md` §11 — the trap log of the kernel.
- The warnings narrative of the previous entry point lives in git history at
  `AGENTS.md` of 9445f4d and earlier; the waves live in `waves/*.json` and
  the closed history in `docs/archive/plan-history.md`.

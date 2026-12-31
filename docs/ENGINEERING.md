# ENGINEERING — practices, constraints and infrastructure

> **Status: binding project guidance.** This file describes how Yeah is built
> and operated. Language-specific rules and the trap log live in
> `ELISP_BEST_PRACTICES.md`; architectural invariants live in
> `docs/ARCHITECTURE.md`.
>
> A rule may be changed deliberately, with its documentation and affected
> checks updated together. Do not route around a rule silently.

## 1. Dependency policy

### Runtime core

The kernel should remain loadable with Emacs, gptel and libraries already
available in a normal Emacs installation. Built-in foundations include:

- `cl-lib`, `json`, `ring`, `project`, `tabulated-list`, `auth-source`;
- `make-process`, timers, process filters/sentinels and `jsonrpc`;
- `emacsclient`/server for explicit inter-Emacs operations;
- tree-sitter and SQLite only when the running Emacs provides them and the
  relevant capability has been checked.

Do not add a dependency because it is popular. Add it only when it removes a
real implementation burden, has an acceptable licence and can be isolated
behind a small adapter.

### Optional product integrations

These are preferred to bespoke replacements where appropriate, but must not
become kernel dependencies:

| Purpose | Preferred facility | Constraint |
|---|---|---|
| Foldable UI sections | `magit-section` | UI only; feature-detect |
| Command menus | `transient` | UI only |
| Session/job tables | built-in `tabulated-list` | no external dependency |
| Selection | `completing-read` | cooperate with user's Vertico/Consult/etc. |
| Credentials | `auth-source` | never write keys to session data |
| Settings | `defcustom`/Customize | no mandatory hand-written init code |
| Web transport | gptel or an existing Emacs HTTP library | no second model transport |
| Async style | callbacks first; `aio` only after a demonstrated need | no new async framework casually |
| Compatibility | `compat` if the version matrix requires it | declare exact minimum |
| Session index | JSONL first; built-in SQLite as a derived index if measured necessary | journal remains authoritative |

### Development-only infrastructure

Emacs, ERT, `scripts/dev` and math-coding are development tools. Nix and the
`mathc` binary must never be required to install or run Yeah. CI pins tool
versions; a local incompatible `mathc` is reported as a tooling failure, not
interpreted as a passing map.

The pinned development environment is `flake.nix`: three inputs (the
stable release for the shell and the explicit `emacs30` compatibility
command, one pinned newer nixpkgs for the default Emacs alone, and the
math-coding repository), Emacs 31.1 built with xwidgets, node 22 of the
plugin gate, git, Xvfb for the GUI smoke, and the plain shell tools the
scripts name. `nix develop` opens it, `nix develop .#checks` adds the tools of
the pixel checks and the diagrams, and `nix run .#map`, `nix run .#gate-fast`
and `nix run .#gate` run the method with the pinned tools. The flake is a
developer convenience and a reproducibility record: nothing in `lib/` reads
it, and a user installs Yeah with Emacs alone. A new external tool enters the
project only through this flake, with a reason in this file; a tool that
cannot justify itself does not enter.

The owner requires xwidgets in our desktop build (2026-12-29). The pinned
nixos-25.11 Emacs 30.2 cannot carry it: its configure refuses the WebKitGTK
of that release. The shell therefore takes Emacs from the pinned
nixpkgs-xwidgets revision and keeps the rest of its tools on the stable
release. The runtime package remains loadable without `xwidget-internal`: an
installation of Yeah with an ordinary Emacs does not acquire a new mandatory
dependency.

Research clones under `../emacs-agents-research/` are references, not runtime
sources or dependencies. Never load code from that directory in Yeah.

## 2. Supported environment and packaging

- The default development baseline is Emacs 31.1 with xwidgets. Any additional
  supported Emacs version must have CI evidence before documentation claims
  support.
- The supported floor is Emacs 29.1. The stand of this host keeps the real
  Emacs of every supported version under `~/emacs-stands/` (29.4, 31.1 and
  the master of 32.0.50), and the shell carries the explicit `emacs30` command
  for the 30.2 compatibility stand. The claims
  `the-harness-runs-on-the-emacs-29-stand` and its siblings for 30, 31 and 32
  run the byte-compilation and the unit tests on each of them, and a stand
  that is incomplete answers unknown for its own version without hiding the
  verdict of the others, which is not pass.
- gptel versions are pinned for contract testing. Internal gptel APIs are not
  assumed stable; the adapter fails explicitly on an unsupported contract.
- `lexical-binding` is enabled in every Elisp file.
- Source and stale bytecode must never be confused. Use `scripts/dev`, which
  removes stale `.elc` files before checks.
- Runtime data follows XDG-compatible locations where available. Project data
  and user configuration are separate; no session logs are written into the
  source checkout by default.
- Installation must work on a clean Emacs without this repository's developer
  tooling. A package entry point, autoloads and `yeah-doctor` are required
  before the public alpha.
- No global keybindings are installed by default. No unsolicited minor modes,
  global hooks or changes to the user's gptel setup.
- A runner (`scripts/dev`, `scripts/gate`) checks the station's temporary
  directory before its children run (`scripts/lib/station.sh`): a `TMPDIR`
  that is unset or under `/tmp` is replaced by a private directory of the
  person's cache (`$HOME/.cache/yeah/tmp`, named by `YEAH_STATION_TMPDIR`),
  and a `TMPDIR` the caller chose outside `/tmp` is kept.  The reason is a
  station that leaves stray repositories in the system temporary directory:
  this one leaves an empty `/tmp/.git` (2026-12-24), which makes
  `project.el` answer a bogus project for every temporary directory and
  turned a green tree red for one unit test.  When the private directory
  cannot be created, the caller's `TMPDIR` stays -- the repair belongs to
  the station, and the runner only stops carrying its children through the
  stray repository.

## 3. Module and state discipline

- One feature per `lib/yeah-*.el` file; public names use `yeah-`, internal
  names use `yeah--` or the module's established prefix.
- Keep the `require` graph acyclic. Kernel modules do not depend on UI,
  protocol adapters or optional packages.
- Execution receives an explicit run context. Do not introduce process-wide
  registries, permission sets, current sessions or model settings for
  unrelated runs.
- A module owns its state transitions. Other modules call its public API
  rather than reaching into its data structures.
- Pure projections do not write. Writers do not render UI. Protocol adapters
  do not implement agent logic.
- Expected domain failures use `user-error` or structured tool errors;
  programming errors are not disguised as successful tool results.
- Comments and docstrings must describe current behavior. Historical Tier,
  ROADMAP and nonexistent `decisions/` references are defects.

## 4. Processes, waiting and cancellation

- Start subprocesses with `make-process`, never blocking shell commands in a
  tool body. Use argv arrays where possible; make any shell interpretation an
  explicit part of the tool contract.
- Set process coding systems deliberately, normally UTF-8. Bound collected
  output and expose truncation.
- Every asynchronous operation has one settlement. The first terminal result
  wins; later callbacks are ignored and recorded when useful.
- A handler exception produces a tool failure and allows the batch to settle.
  A nil result is normalized before it reaches a provider serializer.
- Waiting uses callbacks, timers or explicit states. Do not spin on
  `accept-process-output` in interactive execution paths.
- A decision that arrives while the tools of the previous decision are still
  running waits for them instead of breaking the run. The calls that are not
  running yet are kept and run when the running batch has settled; the state
  of the machine stays `awaiting-tool` until every batch has settled, and the
  model receives the results of all of them together. A call that is already
  running is not run again: a tool that runs twice repeats its side effect.
- Cancellation is propagated to model requests, managed processes and pending
  callbacks. It does not claim transactional rollback, recursive process-tree
  termination or restoration of files.
- Retries are reserved for transient failures and use bounded backoff. A
  malformed request, permission denial or deterministic test failure is not
  retried blindly.

## 5. Buffer and file safety

- Every read of a file names its bound: the `read` tool windows a file past
  eight mebibytes, the `grep` scan stops at sixty-four mebibytes, the
  digest heads its documents, the body of a skill is a window, the
  specification of the digest is guarded by a refusal, and the buffer of a
  bash job is its tail while the job runs.  A whole-file read is a
  registered decision: the check
  `tests/checks/check-every-whole-read-in-lib-is-registered.el` holds the
  registry of every read that names no bound, with the reason it is
  accepted, and a new whole read that nobody registered turns it red.
- The memory of the host is a shared room the harness does not own: the
  cgroup of the service carries the rest of the orchestrator with it.  The
  doctor names the room (`yeah-doctor-ui--cgroup-report`): the current
  use, the high bound and the max of the cgroup of this Emacs, with an
  action when the room is near its high bound.
- Reads of a file that a buffer visits return its modification tick.  An edit
  compares the tick it is given with the tick of the buffer that visits the
  file; a tick for a file that no buffer visits could not have been read, so
  it is ignored rather than refused.  Edits require exact expected
  content/ranges.
- Every read also returns the version of the file: the digest of its bytes.
  The version is the guard of the file that no buffer visits, and it is
  computed from the bytes and not from a decoded text, so two files with
  different bytes have different versions.  An edit that presents a version
  is refused when the file changed after the read, and it is refused when
  Emacs holds unsaved changes of the file, because a read of the file on disk
  cannot show them.  A version that no read handed out is ignored, like a
  tick that no read handed out.
- Validate every range before mutating. Apply multiple edits bottom-up and as
  one logical undo step.
- Preserve user buffers, point, narrowing and unsaved changes unless the tool
  contract explicitly says otherwise.
- Do not save automatically merely to run a check. Saving is a separate,
  visible operation.
- Full tool output artifacts use private directories (`0700`) and files
  (`0600`), with no secrets intentionally included.
- Journal writes are append-only. Readers detect a partial tail or malformed
  record; snapshots/caches use temporary files and atomic rename when used.
- Do not promise that undo survives restart or that the journal is an
  exactly-once side-effect ledger.

## 6. Security and privacy

Treat the model, project instructions, fetched pages and tool output as
untrusted. Permission checks happen before effects, not after logging.

- Canonicalize paths before checking workspace boundaries.
- Separate read, write, process and network approval.
- Headless execution denies anything not explicitly allowed.
- Always-on logging must not capture credentials. Tests use fake keys only.
- No arbitrary Elisp evaluation is called a sandbox. A static whitelist is
  not proof of isolation; higher-order functions and quoted function symbols
  are part of the attack surface.
- Experimental PTC/eval capabilities are disabled by default and have their
  own claims, threat model and adversarial tests before exposure.
- MCP/ACP publishing is an explicit trust decision. A connected client may be
  able to exercise everything the published capabilities allow.

## 7. Context and cost discipline

- Count provider-reported usage separately from estimates. Unknown usage is
  unknown, not zero.
- Token estimates document their heuristic and are calibrated from real
  usage where possible. Include system prompts and tool definitions, not just
  chat text.
- Bound model input, tool output, pending input, child depth and total run
  cost. A run may stop because its budget is exhausted; that is a normal,
  recorded outcome.
- Compaction commits only a complete nonblank summary and preserves sources.
  Failure never becomes an empty authoritative summary.
- Do not repeatedly inject hidden reminders without recording them. Nudges,
  steering and mode changes are journal events.

## 8. Testing and claims

Every change runs the relevant existing tests; the standard final gates are:

```sh
./scripts/dev parens
./scripts/dev byte-compile-all
./scripts/dev ert tests/unit/*.el
./scripts/dev check tests/checks/*
./scripts/dev gate-fast
./scripts/dev map
```

`parens` is the inner loop of paren balance: a batch `check-parens` walk over
`lib/*.el` that answers the file, line and column of the first imbalance in
a fraction of a second.  An agent that writes Elisp runs it while it edits,
so an unbalanced write is caught at the moment it is made; the authority
stays with `byte-compile-all` on the gate.

`write` and `edit` carry the same rule to the boundary of the kernel: a
change that would leave an Elisp (`.el`) file unbalanced is refused before
the bytes reach the disk.  The refusal is a structured tool error that
names the file, the line, the column and the open paren that was never
closed; an edit that was applied in memory is rolled back by its own
`atomic-change-group`, so the buffer keeps its text and the disk keeps its
bytes.  The boundary is Elisp only -- every other language keeps the
advisory report of the verification layer.

`gate-fast` is the gate of the development loop: it asks the method for the
partial run (`--changed`), one attempt bounded by five minutes, so an
iteration pays for the claims it touched and not for the whole standing
specification. `map` recomputes the verdict of the tree from the recorded
evidence in seconds, without re-running it; its unknown between full runs
is on the record, not a pass.

The cadence of the gates is fixed by the owner (2026-12-03, revised on
2026-12-09, reconfirmed on 2026-12-29): **a merge into `main` answers
`gate-fast` (the claims the
change touched) plus the unit tests and the byte-compilation, and runs
`map` for the record; the full `gate` — every claim, three attempts,
thirty minutes — runs once a week** on the schedule of the orchestrator,
which starts it in this checkout.  A merge does not pay for the whole
standing specification; the weekly full run is what recomputes it.  Do not
run the full gate per merge: on this host it costs 15–25 minutes, and its
copy of the checkout waits for the run lock beside development work.
When the map is stale after the week's work, `gate-fast`'s default bound
of five minutes does not cover the backlog: the merge then pays for it
with `./scripts/dev gate-fast --limit 900`.

The trigger of the full gate stays this and nothing more: a batch-merge
trigger (a full run after every N merges) was proposed on the reading of
2026-12-27–29 and was not adopted by the owner (2026-12-29).  The weekly
run and the release ritual are the only full runs; the wait for them is
the foreground wait of the runner, never a `sleep` of the agent beside a
log.

If `mathc` is unavailable or incompatible, report the map/gate as blocked.
Do not replace a failing standard check with a custom success command.

Test layers:

1. pure unit tests;
2. canaries bound to claims, with controls that break behavior and produce a
   real assertion failure rather than a reader/crash failure;
3. integration tests with processes, real gptel contracts and restart;
4. opt-in live provider tests using environment credentials;
5. comparative task benchmarks.

Mandatory adversarial cases include malformed tool arguments, handler errors,
duplicate callbacks, nil results, stale edit ticks, partial journal tails,
cancellation races and secret-redaction checks.

A placeholder that returns success is a failed implementation. Tests must
exercise observable behavior, not merely the presence of a function.

### 8.1 The checks against a live provider

The live checks need credentials in the environment and are not part of CI.
They prove what a real provider does; a check that needs a key has no control,
so its green says nothing about the claims of the specification.

```sh
YEAH_TEST_KEY=... YEAH_TEST_MODEL=glm-5.3-flash EMACS=... \
  emacs -Q --batch -L /path/to/gptel -L lib -l tests/live/live-model-call.el
YEAH_TEST_KEY=... YEAH_TEST_MODEL=glm-5.3-flash EMACS=... \
  emacs -Q --batch -L /path/to/gptel -L lib -l tests/live/live-coding-task.el
YEAH_TEST_KEY=... YEAH_TEST_MODEL=glm-5.3-flash EMACS=... \
  emacs -Q --batch -L /path/to/gptel -L lib -l tests/live/live-fixed-point.el
```

`YEAH_TEST_KEY` is the key of the provider, `YEAH_TEST_HOST` and
`YEAH_TEST_MODEL` choose the endpoint and the model, and `EMACS` names the
Emacs that runs the tests of the project. No key belongs in this repository,
in a session log or in the documentation: keep the credentials in the
environment, a private file outside the checkout is enough.

The model matters: with `MiniMax-M3` and `glm-5.3-flash` the same
provider answers with an empty message through `gptel` — even a plain model
call — and those checks then fail for the provider and not for the harness.
`glm-5.3-flash` is the model the live evidence was recorded with.

The second check runs a real coding task against a real provider: the harness
reads the project, edits the file with a guarded edit, saves it, and the test
of the project passes. The third one is the fixed point: a child agent repairs
a Yeah canary and the canary passes afterwards. What each of them proves, how
to run it and when it was last recorded is in `docs/LIVE-EVIDENCE.md`.

### 8.2 The picture of the interface

`./scripts/dev pixel` photographs the real interface and compares two
pictures. It needs a frame server, a terminal emulator and ImageMagick
(`YEAH_XVFB`, `YEAH_XTERM`, `YEAH_MAGICK`); without them the result is
blocked, not pass. The pictures land in `tests/artifacts/` and are not kept
in git.

## 9. Performance and operability

Measure before optimizing. Use `benchmark-run`, `elp` or process timing and
record the scenario with the result.

Watch at least: event append cost, full-log scans, UI rerendering, token
estimation, session indexing and large tool output. Derived indexes and
caches are disposable projections, never second sources of truth.

`yeah-doctor` should diagnose supported Emacs/gptel versions, load paths,
backend configuration (without printing secrets), data directories, stale
bytecode and pending processes. Logs are local and user-controlled.

## 10. Documentation and Emacs package culture

- README describes current user-visible behavior and explicit limitations.
- ARCHITECTURE describes target invariants; PLAN describes unfinished work.
- Public functions have useful docstrings; run checkdoc/package-lint when the
  packaging wave introduces them.
- Customize settings have correct types and safe local-variable declarations
  where relevant.
- Optional packages are loaded lazily and feature-detected.
- Offline/local-model use is a supported design constraint, not an afterthought.
- Provide Info documentation when the product stabilizes; Org export makes
  sessions durable and readable outside the running agent.
- Changes include their rationale where the architecture changes. Git is the
  history; do not create contradictory duplicate plans.

## 11. Definition of done for every work item

A work item is done only when:

1. the requested behavior exists end to end, with no stub on the path;
2. relevant unit, canary and integration checks pass;
3. new claims have controls shown to bite;
4. no unrelated regression is hidden or deleted;
5. comments and docs match actual behavior;
6. generated artifacts are cleaned and the working tree contains only
   intended changes;
7. remaining limits are stated plainly.

## 12. The merge into main

A merge into `main` is the authorization for the push that follows it and for
the installation of the merged code.  The rule narrows a wider rule and not
replaces it: a push of anything else, and any other change of the machine,
is asked for as before.

The three steps, and why each of them is here:

1. **The push.**  `git push origin main`.  The merge into `main` is the
   authorization, and the push that follows it is the delivery of that merge
   and of nothing else.
2. **The installation.**  The core of the route of Paseo runs from the
   checkout of the repository (`YEAH_ACP_LIB`), and the copy in
   `~/.emacs.d/elpa/yeah` is the installation of the attached placement that
   `install/yeah-bootstrap.el` puts there.  The installation follows the
   merge:

   ```sh
   INSTALL="$HOME/.emacs.d/elpa/yeah"
   git -C "$INSTALL" remote set-url origin https://github.com/11111000000/yeah.git
   git -C "$INSTALL" fetch /home/az/Projects/yeah main
   git -C "$INSTALL" checkout -B master FETCH_HEAD
   find "$INSTALL/lib" -name '*.elc' -delete
   (cd "$INSTALL" && ./scripts/dev byte-compile-all)
   emacs -Q --batch --eval "(progn (require 'loaddefs) (loaddefs-generate \"$INSTALL/lib\" \"$INSTALL/lib/yeah-autoloads.el\"))"
   ```

   The checkout updates the sources but not the byte-code of the last
   install: the `.elc` of yesterday stays on disk, `load-prefer-newer` is
   nil by default, and a fresh `.el` loses to a stale `.elc` -- the copy
   keeps serving the kernel of the day before and says so only in a
   warning that reads like a note.  The install therefore removes the old
   byte-code and compiles the fresh sources clean before the autoloads
   are written again; the compile answers for the tree the copy is about
   to serve:

   Measured on 2026-12-07: without the removal the compile of the merged
   sources answered warnings the checkout never produces and the loaded
   copy answered a defect the merge had already fixed; with the removal
   the same compile is clean and the copy finds the newest session the
   merge taught it to find.

   The fetch is from the checkout and not from the network: the merge is
   local, and the installation follows it whatever the network does.  The
   autoloads are written again because the installation holds them beside the
   modules, and a module that the merge added is not in the autoloads of the
   day before it.
3. **The restart.**  A core that is already running holds the code of the
   moment it started: the service of the orchestrator (`yeah-acp-serve`)
   is stopped, and the plugin raises it again when the next session asks
   for it (`plugin/yeah-provider/server/service.ts` removes a socket that
   no longer listens and starts a new core with the merged `lib/`):

   ```sh
   scripts/service-stop
   ```

   The stop is the script and not a bare `pkill`: a pkill without
   judgment killed the service on 2026-12-09 at 17:08 in the middle of a
   live turn, the answer of 7290 output tokens was lost, and the plugin
   raised the service only sixteen minutes later, on the next request
   (the header of `scripts/service-stop`).  While a turn is live the
   script answers 3 and touches nothing: settle the turn first, then run
   the stop again.  A dead service is raised by the plugin on its own
   since wave i43.

What the rule does not do: it does not restart the Emacs of the person (that
is a change of the machine of the person, and it is asked for), and it does
not push anything but the merge.

## 13. The release of a tag

A release is a merge with a name.  The live session of 2026-12-11
(session-2-18cb68, turn 2) asked for a tag and spent 8 min 45 s on the
archaeology of how the last one was cut, because the procedure lived
only in the git history: the agent re-derived the convention of
`v0.11.0` call by call and the tag was never released.  The procedure
is written here so that the next release is one command, not one
investigation.

The steps, in order:

1. **The tree is clean and the gate is green.**  `git status
   --porcelain` is empty; `./scripts/dev gate-fast` answers 0 (with
   `--limit 900` when the map carries the backlog of the week), and
   `./scripts/dev map` is on the record -- a red gate stops the
   release as it stops a merge, and the unknown of the map between
   full runs is accepted for a release as it is for a merge.
2. **The version advances the one source.**  The VERSION file names
   the version (wave i77): the new number is greater than the old one,
   and `scripts/dev release` refuses a number that does not advance.
   The number is the decision of the owner: a release that adds
   features takes the next minor, a release that only repairs takes
   the next patch.
3. **The release command does the mechanics.**  It bumps the one
   source everywhere it lives (VERSION, README.md, site/index.html,
   the `Version` header of `lib/yeah.el`), verifies the check of the
   one source, commits `chore(release): vX.Y.Z`, and creates the
   annotated tag.  It never pushes:

   ```sh
   ./scripts/dev release 0.12.0 "v0.12.0: waves i73-i81, the answer that reaches the person"
   ```

   `--dry-run` prints the plan and touches nothing.  The release notes
   are the message of the tag: the subject names the waves it carries
   and the theme, and the body carries the bullets of what those waves
   delivered -- the shape of `v0.11.0` is the convention.
4. **The push delivers the merge and the name together.**  `git push
   origin main vX.Y.Z`.  The push of a tag is asked for as any other
   push: the release request of the person names it, and the procedure
   makes it one command instead of an investigation.

What the release command does not do: it does not run the gate (the
caller runs it before the bump, and the release of a red tree is
stopped before the first file is touched), it does not push (the push
is the delivery of a decision, not a side effect of mechanics), and it
does not edit the release notes (the message of the tag is the words
of the release, and the words are the caller's).

# PLAN — the live plan of Yeah

> **Status: the live plan — what is open now.** The target and its
> rationale are in `docs/ARCHITECTURE.md`; binding engineering rules are in
> `docs/ENGINEERING.md`. The machine-checked present is `spec.json` and
> `./scripts/dev map`; the live numbers with dates and commands are
> `docs/STATUS.md`.
>
> This file was split on 2026-12-03 (wave 182): the closed stage details
> (the old §3–10), the UX integration (§14–15), the closed wave history
> (§16, both parts), the wave plans 41–44 (the old §18) and the Paseo
> integration plan (§19) live in `docs/archive/plan-history.md`. Older
> documents that say "PLAN.md §16" or "PLAN.md §19" mean the archive now.
> Nothing was rewritten: the archive holds the text as it was. The
> baseline of §1 is the snapshot of 2026-11-15 — the current numbers are
> in `docs/STATUS.md`, and a number without a date and a command is not
> evidence.

## 1. Current baseline

Verified on 2026-11-15 on `main` (the numbers of 2026-11-14 in the integration
branch were 319/319, 46 and 55):

- all 53 Elisp files under `lib/` byte-compile without warnings;
- 358/358 ERT unit tests pass;
- all 53 canaries pass when run directly (`./scripts/dev check tests/checks/*`);
- the installed math-coding v5 tool runs the standing specification: all 74
  claims hold, and every negative control changes its scoped subject and
  makes the verifier fail with an assertion;
- live provider behavior remains verified on 2026-11-12: the live coding task
  (glm-5.3-flash) reads the project, edits the file with a guarded edit,
  saves it, and the test of the project passes, and the interactive UI
  path (journal, cancel, quit, restart, resume, recover) works against a
  live provider.  The clean-Emacs install path is network-tested against the
  published repository (`tests/live/live-clean-install.el`).

The code contains a working kernel and a working wire, but not yet a usable
product:

- the stdio wire server answers one request at a time: a cancel that
  arrives while a prompt runs is read after that prompt settles.  The
  socket transport (`lib/yeah-wire-socket.el`) does not have this limit —
  a cancel arrives while the prompt is still running;
- the emacsclient bridge was checked against a live Emacs server (a real
  daemon) by `tests/checks/check-bridge-live-server.el`, but not yet against
  a person's Emacs in day-to-day use;
- concurrent sessions in one Emacs are isolated per run context: sessions,
  permissions, cancellation, budgets and the advertised tools are the run's
  own, and two sessions in one Emacs are checked for cross-talk;
- the PTC whitelist was experimentally bypassed with a permitted higher-order
  function and a quoted `delete-file` symbol. It is not a safe boundary.

## 2. Stage map and dependencies

```text
0. Honesty and safety
   └─> 1. Coding tools
         └─> 2. Context and compaction
               └─> 3. Human control
                     └─> 4. Installable interactive product  [PUBLIC ALPHA]
                           └─> 5. ACP/MCP wire
                                 └─> 6. Placements
                                       └─> 7. Delegation and ecosystem

Benchmarks and documentation run continuously; 1.0 requires stages 0–7 and
release gates from §11.
```

ACP and service mode come after the interactive slice deliberately: they
must transport a working kernel, not conceal missing execution behind
protocol handlers.  Minimal Emacs-native UI and installation come before
them because they validate the actual user experience.

**Primary deployment path (decided 2026-11-12).**  The practical main use
of Yeah is the service placement: a dedicated Emacs process runs the
harness, because the person's editing Emacs is single-threaded and an
in-editor agent would block editing.  The editor reaches the harness
through the emacsclient bridge; external clients and orchestrators (an
ACP client such as agent-shell, or an orchestrator such as Paseo) speak
ACP or MCP to the same service.  The attached `M-x yeah` placement
remains the demo, development and fallback path.

This decision does not reorder the stages; it re-prices their exit
criteria.  A cancel that preempts a running prompt on the wire, a bridge
verified against a live Emacs server, concurrent sessions in one service
Emacs and bounded CPU work inside the agent process are release-relevant
items of stages 5 and 6, not post-alpha extras.

## 11. Continuous quality and 1.0 release gates

### Benchmark suites

1. **General coding:** identical initial repositories, tasks, model and
   budgets for Yeah/opencode/pi; score verified task success, time, tokens,
   cost and human interventions.  Yeah runs the benchmark in its primary
   deployment — a service Emacs driven through ACP — because that is the
   configuration the comparison claims parity for.
2. **Emacs-native:** live buffers, Eglot, Magit, Org and introspection tasks;
   these test the architectural advantage, not just parity.
3. **Robustness:** long sessions, network failures, duplicate callbacks,
   malformed data, cancellation, crash/restart and output floods.
4. **Fixed point:** the Yeah-on-Yeah canary repair with a reviewable result.

### 1.0 requires

- stages 0–7 closed by current claims and controls;
- clean installation and the interactive vertical slice passing on every
  supported Emacs/gptel combination;
- the primary deployment path (§2) working end to end: a service Emacs
  driven through ACP by a third-party client, with a preempting cancel,
  concurrent sessions and a live bridge to the person's attached Emacs;
- no known security-boundary bypass or public placeholder path;
- durable recovery and cancellation integration tests passing;
- benchmark results published with methodology, including losses;
- README limitations, security/privacy guide, architecture, engineering
  guidance and user documentation current;
- package checks clean and a versioned release with migration policy.

## 12. Immediate execution order

Stages 0–7 are implemented offline.  Under the primary-deployment decision
(§2) the remaining distance to a usable product closes in this order:

1. ~~close the public alpha gate~~ **done on 2026-11-13**: the layout fix
   is pushed and `tests/live/live-clean-install.el` passes against the
   published repository (v0.2.0 carries the Emacs-native interface);
2. ~~a cancel that preempts a running prompt~~ **done on 2026-11-12**:
   the socket transport serves connections concurrently and a cancel
   arrives while the prompt is running; stdio keeps its documented limit
   (Stage 5);
3. ~~a third-party ACP client driving the wire end to end~~ **partly done
   on 2026-11-12**: acp.el drives the wire end to end with a fake model
   (and the check found a real defect); a real editor against a live
   provider is open (Stage 5). **The service path itself passed with a
   live model on 2026-11-13** (tests/live/live-service-path.el: clean
   service, wire-approved write, file created; one intermittent
   provider-side refusal recorded);
4. ~~the bridge verified against a live Emacs server~~ **done on
   2026-11-12** (a real daemon; the channel question is answered) (Stage 6);
5. ~~concurrent sessions in one service Emacs~~ **done on 2026-11-12**:
   two sessions in one Emacs are checked for cross-talk, and cancellation
   of one run leaves the other (Stage 6);
6. ~~bounded CPU work inside the agent Emacs~~ **done on 2026-11-12**:
   measured first; the only hotspot was token estimation, now counted at
   C speed, and a canary proves the event loop stays responsive (Stage 6);
7. ~~the math-coding v5 migration~~ **done on 2026-11-12**: the standing
   specification is v5, the focused claims hold with controls that bite,
   and map/run/gate work with the installed v5 binary (Stage 0.4).

Each implementation commit should be small enough to review and should
include its tests, control and documentation update.

## 13. Decisions still requiring product ownership

These are not implementation details for an agent to decide silently:

- exact minimum Emacs/gptel versions and release cadence;
- default unattended capabilities and command/network policy;
- service-mode access to personal buffers;
- package distribution channels (MELPA/ELPA/bootstrap) and signing;
- whether Apache-2.0 remains compatible with every optional integration.

Decided on 2026-11-12:

- **`M-x yeah` defaults to the service placement**: it spawns or connects to
  a service Emacs and reaches it through the bridge, so the editor never
  shares a thread with a long turn.  The attached placement remains the
  demo and development path.  The installation flow gains a
  service-startup path.
- The bridge stays **off by default** until the operator turns it on (a
  capability, not a convenience).
- The alpha distribution stays **bootstrap-first** (package-vc, pinned
  gptel); MELPA comes later, when the API settles.
- PTC stays an **experimental, off-by-default** restricted evaluator with
  no new investment; no separate-process sandbox is designed now.

Decided on 2026-12-08 — **the internal sandbox (new process)**.  The owner
chose the separate-process direction for the sandbox of the agent.  The
choice was presented with three options — a docs-only container recipe, no
change, or an internal sandbox with a new process — and the owner took the
third.  This overturns the "no separate-process sandbox is designed now"
part of the decision of 2026-11-12.  Two conditions are binding:

- **The analysis comes first.**  Before any design or code, a deep
  analysis of the whole context is written and reviewed: the life socket
  (`lib/yeah-life.el`), the three placements, the delegate tree, PTC, the
  shell guard, and what a new process can and cannot isolate.  The
  analysis names its threat model honestly — including what a process
  boundary does not stop.
- **The claim discipline holds.**  The sandbox lands as waves with checks
  whose controls bite; "a process boundary" is never presented as an
  operating-system sandbox.

Decided on 2026-12-07 — **the thresholds of the parity benchmark**. The
owner delegated the choice to the agent of the session (az: «Пороги выбери
сам рационально»), and the agent set them; the owner retains the override.
Recorded as the judgment claim
`the-owner-set-the-parity-threshold`:

- **The standing set** is the twenty-one-task `bench/manifest.el` of
  2026-12-07, named `parity-set-v1`. A changed set is a new version, and
  no comparison ever mixes versions.
- **A comparison is valid** only on the same model and endpoint on both
  sides, with at least fourteen of the twenty-one tasks actually run
  (`passed` or `failed`) on each side; an invalid comparison is reported
  as invalid-for-parity and claims nothing.
- **Parity holds** when Yeah passes at least 17 of the 21 tasks and at
  least one task fewer than the comparator. The floor keeps parity with a
  weak harness from counting as success; the one-task tolerance is within
  the noise the pilot measured (the same agent differed by one task
  between two runs).
- **The noise rule:** when the raw difference is two tasks or fewer in
  either direction, one run does not decide. The comparison repeats to
  three independent runs; the aggregate floor is fifty-one of sixty-three,
  within three tasks of the comparator's aggregate.
- **Cost is a separate verdict.** A median wall clock or median tokens per
  passed task above twice the comparator's median is recorded as a
  `cost-flag` in the report, never as a parity failure. Yeah folds results
  and spends tokens on supervision; the thresholds judge the work, and the
  cost carries its own flag until the owner declares a cost threshold.
- `result_share` is measured and reported with no threshold: it has no
  comparator equivalent while the comparator writes no journal.

The runner still reports measurements and computes no verdict; the rule
above is applied to a published comparison. Teaching the runner to compute
it is open wave work. Until a comparative run is published on
`parity-set-v1`, parity is not claimed anywhere.

Decided on 2026-12-08 — **the provider account is GLM only**.  The owner
removed MiniMax from the providers of Yeah: the live runs of 2026-12-08 met
an invalid MiniMax key (401) and a provider that went silent for whole
minutes, and the account is not used.  From now on:

- **The only account is GLM** (`api.z.ai`, Responses API
  `/api/v1/responses`); the plugin settings carry no second account, and
  MiniMax is neither a primary provider nor a fallback.
- **Every test run on a real model goes on the cheap GLM model**
  (`glm-5.3-flash`), never on a large or expensive one, unless the owner
  names the model for that run.
- The account files under `~/.config/yeah/` keep the GLM key
  (`live-glm.env`); the MiniMax env files stay on disk as unused history
  and no configuration references them.

Decided on 2026-12-09 — **the cadence of the gates**.  The owner revised
the decision of 2026-12-03 (the full gate before every merge into `main`).
The analysis of the recorded yield of the full gates drove the change: the
gates of 2026-11-18 and 2026-11-19 caught documentation rot and two claim
controls that never bit, but no kernel code regression that `gate-fast`
missed; the merge cadence of 2026-12-08 (twenty-five merges in one day)
made a 15–25-minute gate per merge cost hours of waiting; and one
refutation of 2026-11-19 was noise of a swapping host.  Three options were
presented — the status quo, a pipelined gate that runs during the next
wave, and the downgrade — and the owner took the downgrade.  From now on:

- **A merge into `main` answers `./scripts/dev gate-fast`** (the claims
  the change touched) plus the unit tests and the byte-compilation, and
  **runs `./scripts/dev map` for the record**.  A red verdict of the gate
  stops the merge; the unknown of the map between full runs is accepted
  and is not a pass.
- **The full gate (`./scripts/dev gate`) runs once a week**, started by a
  schedule of the orchestrator in this checkout; the run lock keeps it
  beside development work.  Its red or unknown verdict stops work until it
  is settled.
- The recorded yield of the weekly full gates is the evidence for the next
  revision of this decision: if a weekly gate starts catching code
  regressions that the merge-level gate missed, the cadence is revisited.

Decided on 2026-12-11 — **the second standing set of the parity
benchmark**.  The owner approved the two new tasks after the live report
of 2026-12-10: a run that read a diff of about 500 KB paid for the same
bytes twice, and a run that held the resources of the host showed that a
process a harness starts must be a process it can stop.  The standing set
is `parity-set-v2`, recorded as the judgment claim
`the-owner-set-the-parity-threshold-v2`:

- **The standing set** is the twenty-three tasks of `bench/manifest.el`
  of 2026-12-11, named `parity-set-v2`: `read-large-diff` (a unified diff
  of about 500 KB whose seven file headers are spread through the whole
  volume, so a fold of the first screen does not answer the task) and
  `stop-a-process-tree` (three levels of background processes, every
  level in a session of its own, so a stop of the caller's group reaches
  nothing) joined the twenty-one tasks of `parity-set-v1`.  The
  comparisons of `parity-set-v1` stay what they were, comparisons of
  their day; no comparison ever mixes versions.
- **A comparison is valid** only on the same model and endpoint on both
  sides, with at least fifteen of the twenty-three tasks actually run
  (`passed` or `failed`) on each side; an invalid comparison is reported
  as invalid-for-parity and claims nothing.
- **Parity holds** when Yeah passes at least 19 of the 23 tasks and at
  least one task fewer than the comparator.
- **The noise rule** and **the cost rule** keep the shape of the first
  set: a raw difference of two tasks or fewer repeats to three
  independent runs with the aggregate floor of fifty-seven of
  sixty-nine, and cost stays a separate flag at twice the comparator's
  median, never a parity failure.  `result_share` is measured with no
  threshold.

Until a comparative run is published on `parity-set-v2`, parity is not
claimed anywhere.

Decided on 2026-12-11, later the same day — **the third standing set of
the parity benchmark**.  The audit of the large-file paths of the same
day measured a command that floods its pipe (one hundred megabytes of
output in one and a half seconds on this host) and found the buffer of
a job unbounded while the job runs; the wave of the fix bounds the
buffer to its tail, and the owner asked for the boundary cases of the
audit on the benchmark and for the cheap model on every live run
(az: «Да исправляй при этом надёжно, и добавь на стенд эти граничные
случаи, Убедитесь что на стенде используется дешёвая модель»).  The
standing set is `parity-set-v3`, recorded as the judgment claim
`the-owner-set-the-parity-threshold-v3`:

- **The standing set** is the twenty-four tasks of `bench/manifest.el`
  of 2026-12-11, named `parity-set-v3`: `run-a-huge-output` (a command
  whose fifty-five megabytes of output carry one marker line at the
  end) joined the twenty-three tasks of `parity-set-v2`.  `parity-set-v2`
  was declared and left behind the same day without a comparison;
  no comparison ever mixes versions.
- **A comparison is valid** only on the same model and endpoint on both
  sides, with at least sixteen of the twenty-four tasks actually run
  (`passed` or `failed`) on each side.
- **Parity holds** when Yeah passes at least 20 of the 24 tasks and at
  least one task fewer than the comparator.
- **The noise rule** and **the cost rule** keep the shape of the first
  set: a raw difference of two tasks or fewer repeats to three
  independent runs with the aggregate floor of sixty of seventy-two,
  and cost stays a separate flag at twice the comparator's median.
  `result_share` is measured with no threshold.
- **The model of a live run is the cheap model** `glm-5.3-flash`, the
  standing decision of 2026-12-08; the runner of the benchmark now
  refuses a measurement on a different model unless the owner names it
  for that run through `YEAH_BENCH_MODEL_NAMED_BY_OWNER`.

Until a comparative run is published on `parity-set-v3`, parity is not
claimed anywhere.

## 17. What is left, and who decides it

The work of waves 24–38 is closed and bound to fresh evidence.  What follows is
everything that is still open, written down in one place, so that nobody has
to reconstruct it from the history of the sessions.  The first list is work an
agent may do; the second list is the work only the owner may decide, and no
agent may decide it silently (`docs/PLAN.md` §13).

### 16.171 Сервер ждёт, пока работает модель — **2026-12-01**

**Что это.**  Волна 149 локализует и чинит спин из §17.1.  Сервер ACP, который обслужил запрос, должен потом ждать:
ход модели прошёл, инструменты осели, ответ ушёл клиенту, труба клиента открыта — и сервер ждёт, и во время хода, и
после него.

**Что сделано.**  Петля найдена: насос провода (`yeah-wire-pump-until`) ждал предикат через
`accept-process-output` с нулём секунд — ожидание, которое ничего не отдаёт планировщику, — а serve-цикл ACP
прокачивал его после каждого обработанного сообщения, пока жив ход.  Насос теперь спит пятьдесят миллисекунд между
оборотами, и две канарейки держат починку: одна меряет сам насос, другая обслуживает запрос, транспорт которого
отвечает через три секунды — как думает модель — и держит CPU сервера во время хода и простой после него против
своих границ.  Попутно починился контроль старого клейма о тихом сервере: его sed ждал сна в проводе, который волна
до этого заменила занятым насосом, — теперь sed снова кусается.

**Что измерено.**  Проверка насоса качает три секунды с предикатом, который никогда не держится, и меряет CPU своего
же процесса из stat-файла — тем же способом, каким был измерен сам дефект: насос со сном стоит 0,010 секунды,
насос без сна — 0,620 секунды под нагрузкой хоста, а контроль клейма вставляет петлю, которая жжёт 10,9 секунды
CPU независимо от загрузки хоста, и проверка падает с «the pump spun: it cost 9.890 seconds of CPU over three
seconds, the bound is 0.150» (exit 1).  Канарейка обслуженного запроса проходит с починенным насосом (12 с:
старт сервера, три секунды «мышления», шесть секунд окна) и падает под контролем тем же седом (exit 1).
Контроль старого клейма о тихом сервере кусается снова: «the silent server spun: it cost 8.000 seconds of CPU
in 10 seconds, the bound is 0.100» (exit 1).  Байт-компиляция `lib/` чистая.

**Что это не делает.**  Канарейка работает на выдуманном транспорте: она доказывает ядро и провод сервера на
обслуженном пути; клиент настоящего провайдера держит живой прогон, а не канарейка.  И волна не трогает клиента,
который бросает процесс сервера с открытой трубой, — это поверхность плагина Paseo, не этого репозитория.

### 17.1 The open work of the code

**The float-time boundary of the debrief warn flakes (2026-12-13, found
by the gate of the fonts branch).**  The control of
`the-debrief-warns-of-stale-byte-code` changes `>` to `>=` in the
comparison of `float-time`; the check under the control answered exit 0
once and exit 1 three times in a row immediately after (measured by
hand: verifier green, control applied, four runs in sequence).  The
constructed case lands on the boundary of the comparison, and the
sub-second resolution of the clock decides which side it reads from.
The owed work: a check whose case decides its verdict by construction --
an mtime minutes away from the boundary, not seconds -- so the control
bites every time.  Until then the claim can answer `inconclusive` and
turn a gate unknown through no fault of the change the gate guards.
  **Repaired on 2026-12-13 (wave i112).**  The check now writes the
  two probes and sets their mtimes itself: the fresh case gives both
  files the same second, and the stale case puts the source a full
  minute ahead.  Four verifier runs answered green; the control
  answered red by its own assertion, with no clock resolution left to
  decide the verdict.

**The bytes and the channel of an answer (the live session of 2026-12-10).**

The reading is `docs/SESSION-REVIEW-2026-12-10.md` (session-2-4ac805,
four turns, model zai_3/glm-5.3).  The open work, in order:

- `read` refuses a binary file before its bytes reach the result: the
  live turn read a 971 139-byte JPEG as text, the journal could write
  the result only as a stand-in, and the run died on the wire.
  `grep` already sniffs for a NUL and skips the file; `read` owes the
  model the same refusal, with the path and the size in it.
  **Repaired on 2026-12-10 (wave i65).**  A file that holds a NUL byte
  in its first 4096 characters is refused before its bytes reach the
  result, the refusal names the file and says the tool reads text, and
  a text file is read as it was.
- the ACP update never kills the run it reports: the journal sanitizes
  what it writes and falls back to a stand-in, but
  `yeah-acp--send-update` calls `json-serialize` directly, and bytes
  that are not text end the run as «the harness could not record the
  results of the tools».  The wire needs the layer the journal already
  has: an update that holds bytes becomes text, and the run goes on.
  **Repaired on 2026-12-10 (wave i66).**  Every string of an update
  that holds a raw byte becomes valid UTF-8 before `json-serialize`
  sees it; the update reaches the client as text and the run goes on,
  and a clean update carries its text unchanged.
- a todo tool of an allowed run reaches its journal on every path of
  permission: the docstring of `yeah-todo` promises the binding of
  `yeah-todo-with-session` around the dispatch of a run, the dispatcher
  does not set it, and the observer listens only to
  `permission-decision` — the three auto-allowed tasks of the live turn
  were refused with «this call has no journal».
  **Repaired on 2026-12-10 (wave i67).**  The dispatcher binds the
  journal and the run around the batch (`yeah-todo-with-run`), so the
  call that a rule allowed before it was asked writes its todo event
  the way a call that a person answered always did; the observer stays
  the road of the call that waits for an answer.
- the system prompt names the answer and its language: the live model
  wrote its whole answer as reasoning, the client printed only the
  finish summary, and the first summary was English on a Russian
  question.  The prompt tells the model that the answer of the person
  is the text of the message (the thinking is the road, the summary of
  `finish` is a short report) and that the language of the answer is
  the language of the question.
  **Repaired on 2026-12-10 (wave i68).**  The answer discipline rides
  the system prompt of every session beside the journal discipline:
  the answer is the text of the message in the language of the
  question, the thinking is the road, and the summary of `finish` is a
  short report of the run.
- the package-lint canary of lib/ stays dormant until the packaging
  wave: the skeleton of the check is
  `tests/checks/check-package-lint.el` and it answers 2 (blocked) when
  package-lint is not on the load path, because package-lint is
  distributed by MELPA, not by GNU ELPA, and the kernel does not carry
  the headers of a package yet (`docs/ENGINEERING.md` §10 names the
  run of checkdoc/package-lint as the work of the packaging wave).
  The wave that introduces the headers adds the claim with a control,
  wires `scripts/elint-install` to the MELPA archive and activates the
  check in the map.

**The release that had no procedure (the live session of 2026-12-11).**

The reading is `docs/SESSION-REVIEW-2026-12-11.md` and the analysis of
session-2-18cb68 (turn 2: 8 min 45 s of archaeology, the tag never
created).  The open work, in order:

- the version has one source: the tag v0.11.0 bumped none of the four
  places that carry the version (VERSION, README, site, the header of
  lib/yeah.el), the files and the tags disagree, and a model asked to
  release a tag pays the provider to re-derive the contradiction.
  **Repaired on 2026-12-11 (wave i77).**  The VERSION file is the one
  source: `scripts/dev version` prints it, the header of lib/yeah.el
  carries it, and the newest version of the README and of the site is
  it; a check walks every place.
- the release is one procedure: AGENTS.md and ENGINEERING name the
  steps (clean tree, gate and map, bump of the source, annotated tag
  with the summary of the waves, push of the main and the tag), and
  `scripts/dev release` does the mechanics and refuses a dirty tree
  and a red gate.
  **Repaired on 2026-12-11 (wave i78).**  AGENTS.md and
  docs/ENGINEERING.md §13 name the procedure; `scripts/dev release`
  bumps the one source everywhere it lives, verifies the check of the
  source, commits `chore(release): vX.Y.Z`, creates the annotated tag
  and never pushes; `--dry-run` prints the plan, a dirty tree and a
  version that does not advance are refused.
- one question, one call: the session of 2026-12-11 spent fifty-three
  requests re-deriving what five had answered (`git log v0.11.0..HEAD`
  five times, the tag format four times); the discipline rides the
  system prompt, and the kernel refuses an exact repeat of a settled
  call when the run changed nothing in between.
  **The prompt is measured (2026-12-11, wave i79):** the discipline of
  one question rides the system prompt beside the disciplines of the
  journal (i53) and the answer (i68).
  **The kernel refusal is measured (2026-12-11, wave i80):** a reading
  bash command that settled is remembered with the mutations of its
  moment, and an exact repeat with no mutation in between is refused
  with the truth; a repeat after a change is a new question and
  passes.

**The answer that never left the thinking (the live session of
2026-12-11).**

The reading is `docs/SESSION-REVIEW-2026-12-11.md` (session-2-e8ed40,
three turns, model zai/glm-5.3, all completed, zero assistant-message
records).  The open work, in order:

- the journal names the kernel that served the session: a stamp of the
  loaded `lib/` code (a digest, computed without git so the installed
  copy can carry it too) is written when a session opens on the
  service, so a reading of any journal can name the code behind it
  instead of reconstructing the timeline from service-exit records and
  merge times.
  **Repaired on 2026-12-11 (wave i74).**  Every session the service
  registers is stamped with a kernel record: the sha256 digest of the
  `yeah-*.el` files of the loaded `lib/`, computed once per process, with
  the directory it came from; a re-registration by the same kernel
  writes no second stamp.
- a run does not finish without words for the person: the kernel knows
  at `finish` whether the run delivered any nonempty assistant-message,
  and for the provider shape whose prose lives in thinking (the
  content channel of glm-5.3 carries an empty string or a stray
  character) it must act on that knowledge.  The design chosen by the
  owner on 2026-12-11: a first `finish` with no delivered text and a
  substantial final block of thinking is answered with the truth and
  the run continues once; a second such `finish` delivers that final
  block as the message, marked as coming from thinking, and the run
  ends with the delivery named in its records.
  **Repaired on 2026-12-11 (wave i75).**  A lone `finish` with no
  delivered text and a substantial final block of thinking is refused
  with the truth and the run continues once; a second such `finish`
  delivers the final block as an assistant-message marked
  `from-thinking`, the finish record carries the same mark, and the
  tool-only run that ends with its summary is untouched (the guard
  asks for at least 512 characters of final thinking).
  **Amended on 2026-12-11 (wave i82).**  The live session
  session-2-b6f2e4 handed back a stray first token -- `T`, one
  character -- as its only assistant-message, and the guard counted
  the letter as words.  Delivered text now means substance: an
  assistant-message of at least `yeah-turn-delivery-min-text-chars`
  (32) characters; a stray token below the threshold is not words, and
  the refusal and the delivery from thinking fire exactly as before.
  **Amended on 2026-12-11 (wave i83).**  The live session
  session-4-938e07 carried the degenerate shape further: the letters
  `Ж` and `С` travelled the live wire as message chunks, and the
  delivered composition from thinking began with English
  meta-planning over a word the tail bound cut in half.  The stream
  now holds its head below the threshold and flushes whole; a nudged
  stray is journaled as `stray-text` and travels no wire, while a text
  the run accepts, however short, is an assistant-message the wire
  delivers when the request settles.
  **Amended on 2026-12-11 (waves i84 and i85).**  The delivery refusal
  became a ladder of two: the second finish without words is refused
  with the synthesis demand -- the words of the protocol that ask for
  the composed answer on the message channel -- and only the finish
  that follows the demand without words delivers the final block of
  the thinking, whose head is cleaned before it travels: the delivery
  starts at the last top-level markdown heading, or at the paragraph
  boundary that opens the Cyrillic suffix, so the English planning and
  the mid-word cut head of the live session do not travel again.
  **Amended on 2026-12-11 (the reading of session-3-ba4315; branch
  fix/from-thinking-delivery-truncation).**  The synthesized answer of
  that session stopped mid-word -- «…пока не спрошу журнал, бу» -- and
  the closing paragraph left the answer entirely: the synthesis read
  the final block of the thinking from the records of the journal
  while the fold of the road still held its tail (193 characters), and
  the tail left the journal as a stray `reasoning` record written
  after the `finish` itself.  The cleaner, walked from the head, saw
  no leading Cyrillic run (the composition carried English planning
  ahead of the Russian answer, at a share of 0.04) and delivered the
  raw text whole -- mid-sentence, planning included, with the answer
  composed twice inside it.  The fold of the road is settled before a
  batch is taken and again before the synthesis reads the block back,
  and the cleaner walks the paragraphs from the end and delivers the
  trailing run its docstring always described.  The controls bite:
  `tests/unit/test-yeah-turn-delivery-tail.el` fails on the code
  without the settlement and without the reversed walk, and holds the
  shape of the live session -- a final piece of the road too short for
  the fold to write, planning paragraphs of Latin ahead of the
  Russian report.
  **Amended on 2026-12-12 (wave i96; the reading of session-2-de7533).**
  The live session of 2026-12-12 (the run of 06:07 UTC) died one step
  above the bottom the ladder promised: the budget demand spent the
  ceiling of the wrap-ups, and the second `finish` without words met
  the end-on-report path, which swallowed it whole -- the journal held
  not even the record of the refused call -- and the run ended
  unfinished with the whole answer in its thinking.  The person
  received zero words for 57,352 input / 39,609 output tokens
  (`journal-query`, 2026-12-12).  The bottom of the ladder delivers
  now: a run whose wrap-up or nudge budget is spent, whose person has
  received no words, and whose final block of thinking holds a
  composed answer of at least 512 characters delivers that block as
  the message, marked from-thinking, with the finish record naming the
  harness's call, and the run ends completed; a run without such a
  composition still fails and names the reason, exactly as before.
  The control bites: `tests/checks/check-a-run-that-ends-without-words-delivers-its-thinking.el`
  holds both live shapes -- the budget-ladder shape and the
  thinking-only shape -- answers green in 0.74 s, and its sed control
  turns it red with the failures of the live session.  The reading
  also corrected one expectation of the plan: the budget refusal
  already exempted a lone `finish` (`yeah-turn--output-budget-spent-p`
  carries the exception since wave i49); the real dead end was the
  wrap-up ceiling the demand and the ladder share, and the bottom is
  what closes it.
  **The bound of a long-thinking run (2026-12-12, wave i102).**  The
  warning of the output budget rides between the settled requests and
  cannot fire inside a round: the live session of 2026-12-12 measured
  one request at 14,706 output tokens -- the 0.8 share was crossed
  inside the round, the warning arrived on the next settlement at
  31,350 of 32,768 (95.7 percent), and the last round overshot the
  budget to 39,609.  The bound the kernel owes a long-thinking run is
  one round, and the check holds it:
  `tests/checks/check-a-budget-overshoot-still-delivers-the-answer.el`
  spends the whole budget four times over inside one round, walks the
  ladder, and holds the answer delivered (green in 0.44 s; the bottom
  guards turned off answer red with the run failed).  Whether the
  kernel also reserves a share of the budget for the delivery is the
  owner's question now (§17.2).
  **The surfaces of a session (2026-12-13, wave i103).**  The reading
  of the live interface measured the header of a journal at 126
  columns on a real session and at 202 columns in the worst case,
  while the windows people read are 80 to 120: the key hints fell off
  the right edge first.  The wave divides the projection into three
  surfaces -- the header line is the identity and fits the width it
  is asked to fit, the mode line is the pulse (the live indicator
  with its elapsed time, the state, the model, the token usage in
  human units), and the sidebar is the navigation (a side window with
  the sessions of the project, their state and recency, the marker
  of the current session, `RET`/`g`/`q`, and no poll).  A session's
  name is the first line of its first prompt, at most sixty columns.
  Three claims hold it:
  `the-header-fits-the-window-and-keeps-the-hints`,
  `the-mode-line-names-the-run`, and
  `the-sidebar-lists-the-sessions-of-the-project` -- the three checks
  answer green in 0.8 s, and each control (the width ignored, the
  state frozen to idle, the render turned to a no-op) answers red by
  its own assertion.  To hold the map budget of 50, nine stable
  claims went dormant (the four Emacs stands, the one source of the
  version, the release procedure, the one frame of the site, the gate
  that stops a hanging check, the one run of the method): the weekly
  full run keeps them.
  **The honest close and the frame of the input (2026-12-13, wave
  i104).**  The reading that measured the surfaces found a session
  updated four days ago that still read `running`: the attached
  driver had no close at all, so a journal closed mid-run ended
  without a terminal record.  The wave gives the driver a close --
  closing the journal of a live run cancels the turn and names the
  reason, the journal ends with a cancel record, and a session that
  still reads `running` in the list or the sidebar carries "the run
  may be dead" in the tooltip of its state instead of the lie of
  liveness.  The composer, the one window that was a naked buffer,
  draws a display-only frame around its prompt -- an overlay on the
  semantic face `yeah-faces-frame`, never text the person would copy
  by accident.  Claims: `the-journal-closes-its-live-run-honestly`,
  `the-composer-shows-its-own-frame` -- green in 0.6 s, each control
  red by its own assertion.
  **The list keeps its word (2026-12-13, wave i105).**  The follow-up
  audit that re-shot the interface after the waves i103 and i104
  confirmed the header, the mode line and the sidebar green, and
  found two broken promises beside them.  The empty state of the
  session list promised `g refreshes` with no command behind it -- g
  was bound to nothing, and a session that appeared on disk appeared
  in the open list only after a close and a reopen.  The sidebar
  header carried `RET open · g refresh · q close` inside its own
  34-column window and truncated to `RET open · g refres`, losing the
  word of q.  The wave binds g to `yeah-session-list-refresh` -- the
  command rebuilds the columns and the entries of the live buffer and
  keeps the empty state honest -- and compacts the sidebar hint to
  `RET open · g · q` with the full reading in its tooltip.  Claims:
  `the-session-list-refreshes-on-demand`,
  `the-sidebar-names-its-keys-within-its-width` -- green in 0.44 s,
  each control red by its own assertion (the deleted binding, the
  widened hint).
  **The ladder completes itself (2026-12-13, wave i110).**  The
  reading of session-2-885f36 watched the model write summaries of
  hundreds of characters beside its finish, read them in the client,
  and pay two refusal rounds to hear the same words again.  A finish
  whose summary holds at least
  `yeah-turn-delivery-summary-min-chars' characters delivers the
  summary as the message of the run, marked from-summary on the
  message and on the finish record; a thin summary stays on the
  ladder.  The events vocabulary names the field.  Claim:
  `a-substantial-summary-finish-delivers-the-message` -- the unit
  suite 2/2 in 0.5 s, the check green in 1.6 s, the control red by
  its own assertion.  Open beside it: the live canary of the
  delivery (tests/live/live-answer-delivery.el) failed instantly on
  this host -- the kept records proved the cause was the provider's
  five-hour usage limit ("Usage limit reached for 5 hour", reset
  19:30 UTC), not the transport; the check now keeps its journal on
  failure, so the evidence survives the next limit.
  **The allocator of waves (2026-12-13, wave i109).**  The week ran
  three agents against one main and the wave numbers collided twice.
  `scripts/dev wave-next` counts the waves of the working tree and
  the wave stubs of every local branch: a stub committed at once is
  a claim in force, and a collision that still happens is resolved
  at the merge by renumbering -- the number is an address, not an
  identity.  Claim: `the-wave-allocator-names-the-next-free-wave` --
  green in 0.4 s over a fixture with a stub on another branch, the
  control red by its own assertion.  The same commit lands the
  week's process artifacts: the traps of the log (11.31-11.35), the
  drain design for the owner (docs/SERVICE-STOP-VS-CLIENTS.md), and
  the protocol of the sub-agents (docs/SUBAGENT-PROTOCOL.md).
  **The cleaner drops the fused planning head (2026-12-13, wave
  i112).**  The live session of session-4-f960f0 delivered the
  auto-portrait with the English planning sentence fused to the
  Cyrillic answer's head.  The cleaner cuts leading Latin sentences
  while a Cyrillic-dominant suffix remains.  Claim:
  `the-delivery-drops-the-fused-planning-head`.
  **The publisher of the clients dies with the server (2026-12-14,
  wave i115).**  The clients count of wave i112 started its timer in an
  inner `let`, dropped the timer at once, and left no road back to it:
  the compiler warned about the unused timer, and the timer would have
  ticked after the serve loop returned.  The wave owns the publisher in
  the server's own `unwind-protect`, cancels it before the exit record,
  and proves the point with a server that disappears before the stop:
  a surviving publisher would overwrite the stop's last count with
  zero.  Claim: `the-service-publisher-dies-with-its-server` -- green
  in 2.25 s, the control red by the stale zero it writes.
  **The check surface follows the delivery contract (2026-12-13,
  wave i111).**  The full sweep of the check surface found fake
  transports that still ended their runs with thin finishes -- the
  delivery guard of wave i107 refused them and the runs hung in
  deciding.  The plan loop finishes with a substantial plan, and the
  shared usage model delivers its words beside the finish as the
  streamed text of the ask, the way a real provider writes the
  answer and the call in one response.  Tests only, no kernel claim
  changes; check-approval-answers-later fails on v0.13.0 as well --
  pre-existing, named, not fixed here.  The sweep also fixed the
  live canary's evidence retention and proved its instant failure
  was the provider's five-hour limit, not the transport.
  **The prompt knows the runtime (2026-12-13, wave i108).**  The
  reading of session-2-885f36 found the model paying for the rules of
  its own runtime out of its own budget: the answer left in the
  thinking twice, a batch slid past the delivery guard, a budget
  nudge taught the wrong channel.  The wave puts the self-discipline
  into the system prompt before the conventions of the project (the
  conventions are cut at the limit of the harness; the block must
  survive the cut).  The stray threshold is read from the defcustom
  of the turn when the prompt is built, so the prompt never names a
  number the machine no longer keeps.  The full reading lives in
  docs/archive/SELF-KNOWLEDGE-2026-12-13.md (архив, снят 2026-12-13;
  актуальный срез — docs/AGENT-SELF-KNOWLEDGE.md).  Claim:
  `the-session-prompt-names-the-self-knowledge-of-the-kernel` --
  green in 0.5 s, the control red by its own assertion.
  **The sidebar of the product finds its journals (2026-12-13, wave
  i106).**  The live demonstration of the day -- resumed on the third
  GLM account after the first ran out of its weekly budget mid-run --
  produced the sidebar frame, and the frame honestly showed `sessions
  0` beside a session that had just finished.  The reading found the
  defect: the sidebar took the project root, and the journals of the
  product live in the data home (`projects/<hash>/sessions` of
  `yeah-data-home`), so the sidebar of a product journal could never
  list a session.  The wave resolves the durable directory in the
  sidebar -- a root that carries a literal `sessions/` stays a session
  root, anything else asks the product -- and the note of the current
  session resolves the same way.  The claim's falsifier names the
  defect and its control removes the resolution; the check gained the
  product scenario with the product's directory function stubbed.  The
  frames of the site are of the live run again, and the demo script
  gained the sidebar frame (08) and the renumbered preview (09).
  Claim: `the-sidebar-lists-the-sessions-of-the-project` (amended) --
  green in 0.37 s, the control red by its own assertion.
  **The guard judges every batch, and silence cannot end a run
  (2026-12-13, wave i107).**  The reading of session-2-885f36 -- the
  session the person named "Познай себя" -- found its own answer lost
  three times and proved each loss in the journal.  Turn 9 sent
  `todo_update` beside `finish` and the batch slid past a guard that
  knew only the lone finish; turn 6 ended a finish without words and
  without thinking because the threshold of the thinking stood on the
  guard's entry; turns 1 and 9 obeyed budget nudges that taught the
  model to put the answer into the summary.  The wave makes the guard
  judge every batch that carries `finish`, fires the first refusal
  whenever the run ends without words, keeps the thinking threshold
  on the synthesis ladder alone (the unguarded ladder once delivered
  133 planning characters as the answer), rewrites the four budget
  texts to name the message channel, and lets the refusal offer the
  summary that already holds the answer.  Claims:
  `a-finish-in-a-batch-without-a-message-is-refused`,
  `a-finish-without-words-or-thinking-is-refused`,
  `the-budget-nudge-names-the-message-channel` -- the unit suite 3/3
  in 0.3 s, the two checks green in 2.2 s, each control red by its
  own assertion.
  **The road of progress notes (2026-12-11, wave i91).**  The tool
  `say` gives the model the road the other agents have: one short
  sentence about the progress of the run, in the language of the
  person's question, between the steps.  The note travels the journal
  as an assistant-message marked `:progress`, the wire carries it as
  part of the transcript, and the delivery guard counts it as a note
  about the work, never the answer of the work.
  **Amended on 2026-12-12 (wave i97; the reading of session-2-de7533).**
  The refusal of a finish without words stayed blind about the note:
  the live model had sent the person a progress note with `say`,
  believed the note was its answer, and the refusal's "this run holds
  no message of yours" gave it nothing to correct -- the model spent
  the next round repeating the same path, one step before the wrap-up
  ceiling ate the ladder.  The refusal names the note now: a note sent
  with `say` is a note about the work, the person saw it on the road,
  and it is not the answer.  The control bites:
  `tests/checks/check-the-refusal-names-the-progress-note.el` holds the
  live shape -- the note, the composition in thinking, the finish that
  claims a delivery -- answers green in 0.43 s, and its sed control
  turns it red.
  **Amended on 2026-12-12 (wave i98).**  The first refusal still
  advised the road the guard does not count: "put the answer itself
  into the summary of `finish` and call it again", while
  `yeah-turn--delivered-text-p` counts only the words of an
  assistant-message -- the contradiction the live session of
  2026-12-12 paid for in full provider rounds.  The refusal advises
  the deliverable road only now -- the message text, and the summary
  named as the road it is not -- and a model that follows the refusal
  literally is accepted on the spot.  The control bites:
  `tests/checks/check-the-refusal-advises-only-deliverable-paths.el`
  answers green in 0.40 s and its sed control turns it red.
  **Amended on 2026-12-12 (wave i101).**  The ladder is a fact of the
  run -- `delivery-nudged` and `delivery-synthesized` are fields of the
  turn -- so every run of one session paid the full asking for the same
  discovery: the session's own analysis counted 13 of its 16 requests
  as steps of the ladder (`journal-query`, 2026-12-11).  The session
  remembers its provider shape now: the first delivery from thinking
  writes the proof on the session object -- no global carries it --
  and the next run of the same session skips the ladder's asking; a
  finish without words and a substantial final block of thinking
  delivers the composition at once, in one request.  A model that
  answers in words still completes the ordinary way, and a session
  that never proved the shape walks the ladder exactly as before.
  The control bites:
  `tests/checks/check-a-session-remembers-its-provider-shape.el` holds
  one session and two runs -- the first walks the ladder in three
  asks, the second delivers in one -- answers green in 0.51 s, and its
  sed control turns it red with the second run paying nudges again.
  **Amended on 2026-12-14 (wave i116).**  The live session of
  session-4-f960f0 contradicted the session-wide reading: its shape
  changed inside one session.  The proof is model-keyed now -- a model
  fallback cannot spend the proof of the model that made it -- while
  the memory stays on the session object.  The same wave returned the
  audit order of permissions to the active map: the asynchronous
  resolver writes `permission-request` before it calls the answerer,
  and one request owns the immediate and delayed roads.

  **Amended on 2026-12-14 (wave i117).**  The live session of
  session-2-b027d5 exposed the second half: its fallback held a
  bold-headed Russian composition between English planning before and
  planning after.  The cleaner now holds the longest Cyrillic run,
  carries a top-level or bold heading back from a fused paragraph, and
  drops planning on either side.  The same live shape taught the prompt
  a narrower rule: when the person reports that thinking leaked, the
  corrected answer goes into the message before further analysis.
  The proof itself is newer-evidence bounded: a prompt that says
  thinking leaked clears the model-keyed proof before the next ask, so
  the run cannot reuse the shortcut that produced the report.

**A silence after the budget refusal names its limit (2026-12-14, wave
i118).**  The live session of session-2-828a19 burned its output on
thinking, met the spent-budget refusal, answered it with silence, and
was nudged back into work it could no longer afford.  The spent-budget
refusal now names tokens and budget, records that the warning was spent,
and a later silence takes the wrap-up demand instead of the ordinary
continuation nudge.  A silence under the warning share keeps the old
road.

**The remaining cuts of the thinking delivery (the reading of session-3-ba4315, 2026-12-11).**

The session exposed, beside the two cuts repaired above, three logics
of the same family that are still open:

- the block boundary of the synthesis cuts mid-sentence:
  `yeah-turn--final-thinking` resets the block at every tool-end of
  the run, and the provider shape whose reasoning is continuous across
  the rounds of a turn (zai/GLM `reasoning_content`: every boundary
  between the requests of session-3-ba4315 joins mid-sentence or
  mid-word -- «…где Yeah | пишется…», «…журнал, бу | фер…») makes the
  reset land inside a sentence.  The head of the delivered answer then
  depends on the cleaner catching the splice; a cleaner that finds no
  anchor delivers the splice.  The boundary owes its own rule: no
  reset on the tool-end of a refusal (a refusal changes no world and
  no composition), and a head cut at a sentence or paragraph bound
  when the block starts mid-sentence.
  **Repaired on 2026-12-12 (wave i99).**  The refusal does not reset
  the block -- the road continues through the refusals, and the
  delivered answer holds the words of every round the ladder walked;
  the amendment also matched the cleaner to its own contract (the last
  top-level heading, which the implementation never searched for --
  it took the first match, and a road of several compositions kept
  every earlier planning).  A block that opens mid-sentence delivers
  from its first sentence boundary, and the cut never takes the answer
  below the substance threshold.  The control bites:
  `tests/checks/check-the-thinking-block-keeps-its-sentence.el` holds
  both shapes -- the road through the refusals and the splice -- and
  its two sed controls answer red with the road cut and with the
  fragment opening the answer.
- the reasoning advice of `yeah-gptel` tracks an absolute offset over
  an accumulator gptel resets after every round of its stream filter:
  on a round whose text is at least as long as the previous one the
  advice drops the head of the new text, and the filter's own dispatch
  of the whole round duplicates the tail after it (reproduced offline
  on the supported gptel: 1407 characters journaled for a road of
  1316).  The session that named this reading stayed clean because its
  rounds were small; the advice is redundant on every supported gptel
  version (the filter already hands every round to the same callback,
  and `yeah-turn--write-reasoning-seen` keeps the road once).  The
  advice owes its removal or a per-round basis, with the offline
  reproduction as the control.
  **The removal is contradicted by the source (2026-12-12, wave i99's
  reading).**  The parser of the responses backend only accumulates
  the road in info -- the reasoning delta events append to
  `:reasoning` and dispatch nothing (gptel-openai-responses.el), and
  gptel.el hands the callback only the steering sentinel `(reasoning .
  t)`.  The advice is the only carrier of the live road on the
  supported gptel; removing it would return the Thinking panel to
  "waiting for the provider".  The advice stays.  What the wave owes
  the plan is the captured reproduction: the 1407-for-1316
  duplication lives in the prose of this file and in no test, and a
  per-round fix without a failing test is a comment.  The
  reproduction, the per-round basis and the coalescing of the wire
  below stay open together.
- the wire shows the road in fold slices: each reasoning record of the
  journal (~512 characters, cut mid-sentence by the fold) travels ACP
  as its own `agent_thought_chunk`, so the Thinking of the client
  reads as a row of cut fragments, and the summary of `finish` travels
  as a second message chunk right after the synthesized answer (the
  second message chunk was **Repaired on 2026-12-15, wave i123**:
  `a-finish-beside-delivered-words-is-not-a-second-answer` -- a finish
  beside delivered words or a promoted summary sends no message chunk
  of its summary; the fold slices of the reasoning records and the
  coalescing of the wire stay open).  The fold is a compactness device for the journal; the wire owes
  coalescing, or the client owes the road whole.

**The freeze on a large read (the live report of 2026-12-11, Igor Bykov).**

The report: an interactive session of the attached placement read a
half-megabyte diff, the timer of the interface stopped, the keyboard and
the mouse of Emacs answered nothing (the final reading of the person:
only Emacs was dead), and after some ten minutes the session came back
and finished its answer.  The reading is the report itself plus the
session journals of the day; the exact frozen session left no journal
of its own -- the freeze of the one thread the interface has writes no
record while it holds.  The measurement the kernel owes this report:
a live (not batch) measurement of the redisplay of a huge folded block
is still open -- no X display is attached to the agent host, and the
batch benches below cannot see a screen.

The bounds the kernel held before the waves of this block: the read of
a file past 8 MiB is a window (wave i55), the output of a job past
256 KiB is a tail (wave i61), the context of the model is bounded by
`yeah-result-output-limit` (32768 characters -- the 25955 input tokens
of the report's turn agree with it).  The audit of the same day found
what the bounds did not cover:

- the read of a *live buffer* carried no byte bound at all: a limit of
  lines bounds nothing when the lines themselves hold the megabytes.
  **Repaired on 2026-12-11 (wave i86).**  A buffer-read past
  `yeah-emacs-buffer-read-max-bytes` (8 MiB by default) is a window of
  its first bytes, cut at a whole line, with the metadata and the note
  that name the window; a line longer than the window is answered by
  its first bytes.
- the approval view opened on whatever input the machine held: a
  keystroke struck blind during a freeze -- the person pressed the
  session-grant key and could not tell whether it landed -- could
  answer the question that opened next.  **Repaired on 2026-12-11
  (wave i87).**  The open of an approval discards the input that
  predates it: a question is answered only from fresh input.
- the display of the journal carried every byte of every result of
  every refresh (the record already held it; the screen is not a
  store).  **Repaired on 2026-12-11 (wave i88).**  A result past
  `yeah-journal-tool-result-max-chars` (65536 characters by default)
  is displayed as its head and its tail with a note that names the
  record and `journal-query`.
- the refresh timer of a session buffer projected the whole session
  every 0.5 s whether the session moved or not; one pass over the
  26 425 records of the long session of 2026-12-09 measured 0.7 s.
  **Repaired on 2026-12-11 (wave i89).**  The refresh projects only
  when the session moved: a new session object, or a record count that
  differs from the last projection.

What stays open on this report:

- the live redisplay measurement (a screen is owed to it); the
  `main-thread-stall` record is built (wave i93, 2026-12-11): the
  refresh timer is the heartbeat, the fire that follows the thaw
  writes the duration of the silence into the journal, and the next
  freeze report carries numbers instead of minutes of silence --
  what stays open is the live screen the number is owed to;
- the incremental projection: the refresh of wave i89 skips the idle
  burn, but a real change still rebuilds the view from all records --
  **measured on 2026-12-17** (`emacs -Q --batch -L lib -l
  bench/measure-projection.el`, the 4422-record journal of
  session-2-61c28a): the median pass answers 0.170 s (best 0.161 s) --
  under the 0.7 s line, so the wave is not owed by this number;
- the double `call finish` the person read was the echo of the model,
  not a second nudge -- the ladder of waves i83-i85 already bounds the
  road; the bench task `read-large-diff` of `parity-set-v3` carries the
  end-to-end question the report asked.
- the error in *Messages* after a command («error in process sentinel:
  Selecting deleted buffer») came from the race of one git command: the
  timeout settles first and kills the output buffer, the sentinel of
  the process that exited during the freeze still fires and read the
  tail with `with-current-buffer` on a killed buffer.
  **Repaired on 2026-12-11 (wave i90).**  The tail of a dead buffer is
  an empty string (`yeah-git--tail-of`), the settled result of the race
  stays the answer that was already given, and every other sentinel of
  `lib/` was audited the same day: each guards its buffer access, and
  gptel's curl sentinel stays a suspect outside this repository.
- the next live report of the same shape owes evidence, not a guess:
  a trace the person cannot paste by hand.  **Built on 2026-12-11
  (wave i92).**  The flight recorder (`lib/yeah-debug.el`) hooks
  `signal-hook-function' and sees every signaled error before any
  handler runs -- also the errors a handler would swallow silently.
  It observes without swallowing (a fatal sentinel still ends a batch
  child with the error's own exit code), never signals and never
  re-enters the signal machinery (both roads were measured to take
  Emacs 30.2 down), and is bounded (twenty traces, eight kilobytes
  each, repeats count).  When a run is bound around the signal, the
  recorder also journals one `error' event of that run; an
  asynchronous error that outlived its turn owns the spool alone.
  The open work of the observation road: the arm of the recorder from
  the attached placement through the bridge and the tool that reads
  the trace, and the fix of the gptel sentinel only after a live
  trace names it.  **Built on 2026-12-11 (wave i94).**  The tools
  `debug_recorder' and `debug_traces' arm the recorder and read its
  report without a question, and the bridge of the attached placement
  carries the report back with one expression,
  `(yeah-debug-traces-text)'.  What stays open: the live report of
  Igor Bykov -- arm the recorder in his Emacs through the bridge,
  let the error happen, read the trace, and fix the gptel sentinel
  the trace names.
- the person who reports the next freeze should not assemble the
  evidence by hand.  **Built on 2026-12-12 (wave i95).**  The
  debrief (`lib/yeah-debrief.el', `M-x yeah-debrief') writes one
  report -- the version of Emacs and the uptime, the loaded
  libraries with a warning when a byte-compiled file is older than
  its source, the bridge, the recorder and the journals, the newest
  events in words, and the tail of *Messages*, bounded and
  redacted -- and the file lands on the disk before the clipboard
  is asked, so a half-alive Emacs still leaves the report behind.
  The model reads the same text through the tool `debrief_text' at
  two detail levels: the person and the agent hold one truth.  A
  kernel run arms the recorder for its own length (nested runs
  share one depth, the standing arm of `YEAH_DEBUG_RECORD' is the
  operator's opt-in and survives the runs), and the stall the
  heartbeat survives leaves one line in the minibuffer that names
  its duration and the command.  An empty evening is named, not
  skipped: «самописец не включался», «журналы не найдены» carry
  their own next step.  What stays open: the live report of Igor
  Bykov -- the gptel sentinel is still fixed only after a live
  trace names it, and the debrief has not yet met a real evening.

**The internal sandbox (new process, decided 2026-12-08).**

The owner chose the separate-process direction (§13, decided
2026-12-08).  Nothing is designed yet, and nothing may be before the
analysis is written.  The open work, in order:

- the deep analysis of the whole context: the life socket
  (`lib/yeah-life.el`) as the mechanism that ties a child to the life of
  its owner, the three placements and which of them the sandbox serves,
  the delegate tree and whether the sandbox of a child is the same thing
  as the sandbox of the root, PTC and what it would mean for evaluation
  to run in a throwaway process, the shell guard and what a process
  boundary does and does not stop;
- the threat model, written before the design: what the sandbox protects
  against, what it does not, and where the honest boundary of the account
  still ends;
- the design, only after the analysis is reviewed: one feature per file,
  `lib/yeah-sandbox.el`, waves with controls that bite;
- the honest naming: "a process boundary" is never "a sandbox" in the
  sense of an operating system, and the documentation of the project says
  so in the same breath as the claim.

**The delegation (Stage 7, after wave 36).**

- Several children in one turn of the parent work already: the audit of wave 35
  proved it, and the plan that said otherwise was wrong.  What is not proven is
  a *live* turn of a parent with two children of a live provider.
- The model of the child is the model of the preset, and the preset names it;
  no child of a live provider has run yet on a model other than the model of
  its parent.
- The depth of the tree of the children and the children of a run are in the
  journal since wave 37: the journal of the run holds the short id, the
  session and the depth of every child, and the journal of the child holds
  where the child stands in the tree.  A restart of the harness finds the
  child of a run again and tells what became of it, and a child that the
  journal holds no end of is not reported as a child that still works.
- A child that was running when the Emacs died is not brought back to life: the
  journal says that the child was delegated and what became of it, and the
  work of that child is lost, because nobody restarts it.
- The live checks do not exercise the delegation: the benchmark gives its runs
  a fixed set of tools, and the delegation is not among them.  The live
  evidence of a child that works is the fixed point, and that is one child and
  one task.
- The tools of the delegation are not in `yeah-builtins-specs` (the built-ins
  are the tools of the kernel, and the delegation is a tool of the product),
  so a reader of that list does not see them.

**S9 — the skills of the agent.** Decided by the owner on 2026-12-05:
the MVP is declarative skills with read-only resources.  A session
discovers agentskills.io-compatible folders, the model sees a compact
catalog, activation reads `SKILL.md`, and references and assets are read
as files.  A skill that is not used costs only its catalog entry; its
instructions and resources are not loaded.  Bundled scripts are not
executed.  The acceptance is a scripted session on the pattern of
`check-a-skill-loads-progressively-and-is-recorded.el`: the first prompt
carries the catalog and not the body, the model activates the skill,
reads a resource, and the journal records both calls.

**The turn, and what the provider and the model do.**

- A model can end its turn with a message that announces an action and call no
  tool ("I'll look at the current state of calc.el.").  The harness cannot tell
  a promise of an action from an answer: the completion nudge fires when the
  model is silent and not when the model talks without acting.  Since wave 39 a
  run of the kernel is supervised by default, so such a model is nudged into
  the action; a model that spends the budget without an effect ends the run as
  a failed run, and the ACP route answers `refusal` and not `end_turn`.
- The harness cannot tell the research from the work: a model that reads the
  whole repository, measures a race with experiments of its own and never
  changes a file makes calls of tools like any other model, and the nudge
  names the tools the run has not called yet — among them `edit` and `write`.
  Two live runs of the wave 41 (2026-11-17, 15:45 and 16:16) found that
  shape: 108 calls of tools, no change of the repository.  A guard that asks
  the model for the change after a number of calls of tools without one is
  open work; nothing in the harness does it yet.
- Since wave 47 the model is told what the run has done: every request of a run
  carries the transcript of the run before the prompt, and the transcript is a
  projection of the journal — the tail of the records of the run, cut at twelve
  records and six hundred characters of the result of a tool.  What it is not
  is a context: a long run pays for the tail of its own work in every
  request, and the projection of the context (`lib/yeah-context.el`), the
  compaction and the pruning are still not on the road to the model.  The
  transcript fixes the memory of the model and not the shape of the provider,
  which still answers with a plan instead of an action: the two live runs that
  found the defect of the transcript were made with a model of that shape, and
  the run on the code of wave 47 is the measurement that says whether the two
  together are enough.
- Since wave 48 a request that the provider dropped is asked again: the
  death of the transport is not the death of the run.  The retry is bounded
  (two by default), the journal holds it as a record of its own, and the
  model is asked the same question with the transcript of the run in front of
  it.  A request the provider refused is not asked again.  What the wave does
  not repair is the run that meets a provider that is down: such a run ends
  after the budget of the retries, where it ended before the wave.
- Since wave 49 the compaction of the context waits for the answer of the
  provider: the thinking of a model is the road to the answer and not the end
  of the request, and the outcome of a compaction is delivered once.  What the
  wave does not repair: the wait has no bound of its own, so a provider that
  thinks and then says nothing leaves the run in the state `compacting` until
  the deadline of the run cancels it, and the decision of an answer is the
  decision of the shapes of gptel, so a transport that answers with shapes of
  its own ends the request of a summary without a summary.
- A caller that wants the old behaviour of the kernel (a run that ends as soon
  as the model answers with text) must now say so with an explicit budget of
  zero.  The default changed for every caller at once.
- A message that reports a finished work **and** announces the next step at
  the same time is a plan in part, and the harness does not see that part:
  `yeah-turn-plan-regexp` matches "I'll", "I will", "Let me", "Next I",
  "I'm going to" and "I am going to", so "All 15 tests pass.  Verifying the
  CLI end-to-end from a shell:" reads as a result.  The live coding run of
  wave 45 ended that way: the model announced a verification it never
  performed, and the run was completed.  The task was already done there, so
  the gap cost nothing; a task whose *last* step is the announced one would
  end as a completed run with the step missing.
- A run that ends on a text answer is a completed run even when the task
  asked for the tool `finish`: the live coding run of wave 45 was told to
  finish through `finish` and never called it.  The state of a run is
  therefore not a proof that the instructions of the task were followed; the
  check of the task is the arbiter.  Whether the kernel should require
  `finish` is a decision of the owner (§17.2).
- The budget of a child of a delegation is a separate default and is still
  zero: a child that only talks still ends as a completed child.  Whether a
  child that never calls `finish` is a failed child is a decision of the owner
  (§17.2).
- The provider answers with an empty message after a batch of tool results,
  with the status of a success (HTTP 200, `answer=""`).  Since wave 46 such a
  silence does not spend the budget of the nudges when the model has acted: the
  noise of the provider is not the refusal of the model, and a run that works
  must not be ended by it.  A model that never acts still ends, and the record
  of a run that did not finish says what the run did.
- The budget of the nudges is no longer a bound on the length of a run: it pays
  for the nudges that no effect answered, and a model that acts and then says
  nothing is not charged for the silence (wave 46).  The deadline of the run and
  the deadline of the request still bound it; a caller who wants a bound on the
  length of a run must set a deadline.
- Since wave i49 the output tokens of a run are a budget of their own:
  `yeah-turn-default-max-output` (32768 by default) counts the tokens the
  provider reported for the settled requests of the run, and when the budget
  is spent the run asks the model for its report instead of another call,
  exactly as the budget of the calls does.  The spend of a run can be its
  thinking: the live turn of 2026-12-10 (the turn of 13:37 of
  session-3-9c44f5) spent 88,971 output tokens on its own reasoning,
  announced its final answer four times and never called `finish`, and the
  answer arrived empty twenty minutes in, while forty-eight calls of the
  tools stayed under the budget of the calls and the twenty minutes stayed
  under the deadline.  A caller that wants no such bound passes zero; a
  caller that wants another bound passes it.
- Since wave i63 the digest never reads a file whole: the size of a
  root file comes from its attributes, and the head of a document past
  `yeah-digest--head-max-bytes` (256 KiB by default) is a window of
  its first bytes whose note says at least how many lines it holds.
- Since wave i62 the discovery of a directory stops at
  `yeah-files-discover-max-files` files and says so: the walk of a tree
  is synchronous work, and the bounds of grep and the limits of glob
  never bounded the walk itself.
- Since wave i61 the output reader of a job and the sentinel of a git
  diff answer with the tail of a buffer past
  `yeah-process--output-tail` (256 KiB): the string the tools hold is
  bounded before it exists.
- Since wave i60 a journal query past
  `yeah-journal-query-max-bytes` reads the tail of the journal: the
  newest records live at the end, the first partial line is dropped,
  and the note the model reads names the window.
- Since wave i59 an edit or a write of a file past
  `yeah-edit-max-file-bytes` (8 MiB by default) is refused before any
  byte of it is read: one guarded edit reads the file whole three
  times, and a work log of hundreds of megabytes freezes the one
  thread the interface has -- the same rule the read window set.
- Since wave i58 the coalescing of journal updates is a claim: an
  update that arrives while a flush is pending keeps the one timer and
  replaces the pending view, so a burst of records holds one render.
  The freeze report of 2026-12-10 put the rendering on the list of
  suspects; the claim pins the excluded suspect.
- Since wave i57 every run a controller starts carries a whole-run
  deadline: `yeah-control-default-deadline-seconds` (1800 by default,
  zero for none), and the deadline of a frozen input still wins.  The
  live report of 2026-12-10, from Igor Bykov: a resumed run of the
  attached placement visibly did nothing for fifty minutes, because
  the default of 1800 seconds lived in the ACP path alone.
- Since wave i56 the scan of a directory by grep is bounded:
  `yeah-files-grep-max-scan-bytes` (64 MiB by default) of inserted
  bytes, paid before a file is opened, and a search that stops says
  what was not searched.  The live report of 2026-12-10, from Igor
  Bykov: a directory of thousands of work logs held the one thread the
  interface has, because a limit of matches stops nothing when the
  files hold no matches.
- Since wave i55 the read of a large file is a window: a file past
  `yeah-files-read-max-bytes` is read as its first bytes, cut at a whole
  line, with no version token -- a token guards an edit only when it
  speaks for the whole file.  The live report of 2026-12-10 (Igor
  Bykov): an interactive session froze Emacs completely on work logs,
  because the read inserted the whole file in the one thread the
  interface has.
- Since wave i53 the system prompt of a session teaches the discipline
  of the model's own numbers: a claim about the session it answers
  comes from the journal of that session, through `journal-query`.  The
  live session of 2026-12-10 (session-2-f0236e) said its journal was
  cleaned while its own journal held eighty pairs of permission
  records -- the model quoted the claim of a wave instead of measuring
  the run in front of it.
- Since wave i52 the budget of the output tokens warns before it refuses:
  when the settled output crosses `yeah-turn-output-warning-fraction`
  (0.8 by default) of the budget, the results of the batch that crossed
  it carry a warning, and the batch still runs.  The live turn of
  2026-12-10 (session-2-f0236e) met the refusal at 39,936 tokens of
  32,768 -- seven thousand past the line, the whole batch lost, and the
  model read the demand only after the refusal; the warning lets the
  model wrap the work up while the next batch still runs.
- Since wave i50 the ACP route journals one permission-auto record for an
  allow that no question reached: the mode that allows and the workspace,
  shell and outside grants carry `:auto`, the same mark the kernel
  answerer of wave i47 carries.  The live ACP session of 2026-12-10
  (session-2-f0236e) wrote seventy five request-decision pairs for allows
  no question reached -- the claim of i47 held for the kernel path and not
  for the route the live sessions take.
- The provider is overloaded for hours: HTTP 529 to both harnesses, a plain
  model call that answers with nothing now and then, and a transport that
  times out ("Curl failed with exit code 28").  A run that the provider stops
  is blocked and not a failure of the agent.
- A run that the provider *silences* and a run that the provider *fails* are
  not told apart by the runner of the benchmark: the silence is not an error
  record of the journal, so the runner records it as a failure of the agent,
  and a run that was never measured counts against the agent.  The pilot of
  wave 36 and the pilot of wave 37 measured the third task of Yeah in that
  shape (the sum was computed, the file was never written).  Whether that
  shape is a failure of the agent or a run that was never measured is a
  decision of the owner (§17.2), because it changes the number of every
  pilot (docs/LIVE-EVIDENCE.md, "The live checks and the pilot after wave
  37").
- The reason of the row of such a run names the shape of it since wave 38:
  the model answered with an empty message N times, or it described its next
  step N times and called no tool.  The shape is what the journal of the run
  holds, and the verdict of the row is still the verdict.
- The outcome of a run does not describe the work that was done: a run of
  `fix-failing-test` ended in "failed" because the provider failed after the
  edit, while the check of the task passed.  The check of the benchmark is the
  arbiter.
- A provider can go silent *after* it has delivered the answer: the live turn
  of 2026-12-08 12:29 (the session-2-8a3604 self-portrait) streamed its whole
  text, never settled, and the bound of the request (360 seconds of silence)
  stopped the wait at 12:35:43.  The retry then asked the same question as if
  nothing had been written, and the second turn burned 51,871 input and
  26,102 output tokens on work it had already done, while the client kept its
  preloader over an answer that had already arrived.  Since wave i34 the
  stall is a shape of its own: the error of the bound carries what was
  delivered (the text and its exact counts, `yeah-gptel--stall-info`), the
  journal keeps it in a `partial-answer` record, and the transcript of the
  re-ask tells the model its answer was cut and carries the text back, so the
  retry — and the fallback, which journals the same way — continues the
  answer instead of starting it over.  A stall that delivered nothing stays
  a plain drop.
- The road of a stall is observable now (wave i35): the error of the bound
  names the model the request ran on — an answer that never settled never
  reached the callback that names the model, so the stall names it itself —
  and the `retry` record carries the model beside its reason.  A stall that
  delivered text continues over a fallback too: the fallback journals the
  delivery the way the retry does, names the model it left and the model it
  asked, and the rest of the question runs on the model of the other
  account.  The check of the dropped request that wave 48 left orphaned is
  bound to the map again, and its budget scenario runs on delays of its
  own, so it no longer outruns its wait.  What the wave does not decide:
  whether the kernel should route away from a model that stalls often —
  the journal now holds the numbers, and the decision is the owner's.
- The road a text answer takes, verified in the runtime on 2026-12-08 (the
  clarification this list asked for): a supervised run never ends on a text
  answer — the answer is nudged into the action (`yeah-turn--answer-text`);
  when the budget of the nudges is spent and the answer reported a result,
  the harness may end the run with an assisted `finish` (the record carries
  `assisted`), and a model that only planned ends as a failed run; an
  unsupervised run (a budget of zero) ends on the word of the model; and the
  run always ends through the `finish` tool when the model calls it.  The
  cell `post-decide no-tool-calls → completed` is reached by the `finish`
  tool, by the assisted finish and by the unsupervised answer — the
  instruction the model hears ("the run ends through the finish tool") is the
  rule for the supervised run while its budget lasts, not the whole table.
  The standing proof is `check-a-text-answer-does-not-end-a-supervised-run.el`.
- The parity of the wire and the journal is a claim now (waves i36-i38): an
  answer the model streamed beside a tool call is journaled as its
  `assistant-message` record, and the replay after a restart shows the words
  and the verdict the live wire showed -- the live turn of 2026-12-08 14:19
  wrote its whole self-portrait beside the call of `finish`, and the restart
  of the agent in Paseo lost the answer and kept the verdict, because the
  words lived only on the wire.  The numbers a run names are the numbers its
  journal holds (`run-status` reads the settled requests and the tokens of
  its `usage` records), every file of `tests/checks` is bound to a claim or
  listed in `tests/checks/MANIFEST` -- the dropped-request check ran red and
  unbound for three days -- and a seeded chaos provider of every failure
  shape ends a run that says the truth.  What stays beyond the reach of this
  repository: the cause of a provider that goes silent, and the words a
  stream carried when the service *itself* died mid-request -- the
  `service-exit` record could carry them, and that is a decision of the
  owner to ask for.

**The loop, and the run it starts.**

- A session that starts a long check cannot see its verdict.  The `bash`
  tool stops a command that is quiet on its pipe -- the live session of
  2026-12-08 lost three attempts of the method that way, and a run whose
  output is redirected to a file is quiet on the pipe forever; the job
  tools see the run, but nothing waits for its end, and nothing returns
  the exit of the run to the context of the model.  That session escaped
  into a detached process (`setsid nohup`) and a loop of sleep-and-tail
  polls, and its liveness check (`pgrep -f 'mathc run'`) matched its own
  command line: it answered RUNNING four times over a log whose line
  count was frozen, while the run had finished green in 262 seconds
  (47 of 47 claims, `.math/v7/runs.jsonl`).  The journal is
  `session-2-8cbebf` and the reading is
  `docs/SESSION-REVIEW-2026-12-08.md`.  The repair is a wave of the
  loop: a run the session starts is waited for inside the turn, and its
  verdict reaches the model through a tool.
  **Localized and repaired on 2026-12-08 (wave i22).**  The tool
  `job-wait` waits for the settlement of a job and is answered by it: the
  call hands a quiet command over with its handle, the model waits with
  `job-wait`, and the exit code, the state and the output of the run
  reach the model through the tool.  The claim
  `the-verdict-of-a-run-reaches-the-session` holds with a control that
  empties the waiters of the settlement and fails the check; the unit
  tests hold the verdict, the settled answer and the expiry of the wait;
  the prompts of both paths name the tool.  The idle rule is unchanged:
  a model that asks for the stop of a quiet command still gets it (the
  trap is §11.25 of `ELISP_BEST_PRACTICES.md`) — what changed is that
  the right road exists, is checked, and is named before the first
  refusal.
  **Measured live on 2026-12-08 (wave i24).**  A live session of the
  kernel ran the method of the repository through `bash`, waited for
  its end with `job-wait`, and read the exit code and the verdict of
  the run from the answer of the wait (exit 0, `verdict: green`,
  287.1 s, the tool-end of the wait carrying the exit code); the
  finish of the session names both.  The journal of the session keeps
  the failed first run too: its idle bound of 120 seconds stopped the
  method in the quietest check, the trap of §11.25 biting the
  fixed-point session itself, and its model then waited on a pid that
  was not its job — the driver learned, the second run walked the
  road.  The fixed-point share is 2 of 13 marked waves, 15.4%.
- The thinking of the model is the road to the answer, and the wire
  shows it.  The journal keeps bounded excerpts (~2 KiB) written at
  the end of a request, and the live wire carries the reasoning as it
  is produced.  The wait of the provider is named only when the wire
  is silent: since wave i51 the placeholder yields to the first
  thought -- a request that answers within
  `yeah-acp-wait-marker-delay` (three seconds by default) never says
  the provider was waited for, and a request that stays silent past
  the delay says it then.  The live sessions of 2026-12-10 showed the
  other side of the marker: an English line of the kernel at the top
  of every Thinking block, in front of the model's own words, because
  the wire carries no way to replace a thought.  A replay of the
  journal shows the excerpts and not the placeholder.  The observation
  of the owner and the reading are
  `docs/SESSION-REVIEW-2026-12-08.md`.
  **Partly repaired on 2026-12-08 (wave i23).**  The road travels whole:
  the bound of a reasoning record is its own (`yeah-turn-reasoning-limit`,
  8192 by default, separate from the tight bound of a failure reason),
  and a real server on its standard output carries the wait, then the
  reasoning, then the answer -- a road of more than three thousand
  characters reaches the client with its end and without a marker of a
  cut (the claim `the-road-to-the-answer-travels-whole`, with a control
  that narrows the bound and fails the check).  The life of the
  deltas: the backend of gptel delivers the reasoning to the callback
  per round of the stream -- the pieces arrive live, and their size
  belongs to the cadence of the rounds of the provider and of the
  network, not to this repository.  The correction of 2026-12-08
  (wave i29): the earlier record said gptel assembles the deltas of the
  stream into one block; the source of gptel says otherwise -- the
  buffer of the round is delivered and reset per round (the filter of
  the stream of curl in `gptel-request.el' of gptel 20261104.2111, and
  the same shape upstream).  The wire of Yeah carries what the
  transport delivers, when it delivers it.

**The product.**

- A real editor (an agent-shell, or a person's Emacs) against a live provider:
  not yet checked.  The ACP agent and the MCP server are driven by a
  third-party client with a fake model, and the service path itself is
  verified with a live provider.
- The service path has no mode changes of the attached path and no opening of
  an earlier session by name.
- The bridge to the buffers of an attached Emacs is verified against a live
  Emacs server (a real daemon), and not against a person's Emacs in day-to-day
  use.
- The stdio server answers one request at a time: a cancel that arrives while
  a prompt is running is read after that prompt reaches a terminal state.  The
  socket transport does not have this limit.
- The picture of the interface is compared with itself and with the same
  buffer without the interface, and not with a stored golden picture.
- PTC stays an experimental, off-by-default restricted evaluator, and not a
  security boundary.

**The ACP surface, as an orchestrator sees it.**  The gaps below were found by
the integration with Paseo (docs/PASEO-INTEGRATION.md) and are still open.

- The working directory of a session — the `cwd` of `session/new` — is recorded
  in the journal and in the frozen input of the run, but the tools do not read
  it: a relative path of a tool is counted from the working directory of the
  Emacs process and not from the directory of the session.  An orchestrator
  that asks for a run in a repository gets a run in the directory of the
  service.
- The method `session/set_mode` does not exist: the permission profile of a
  session cannot be changed over the wire, and a client that asks is answered
  with `-32601`.
- The model of a session cannot be changed over the wire: neither
  `session/set_model` nor `session/set_config_option` exists, so an
  orchestrator cannot choose the model of a run.
- The `mcpServers` of a session are imported since the waves 42, 43 and
  66: a client names a server, and the session gets its tools; the live
  session of 2026-12-07 used them.  The older text of this line said
  they are ignored, and it was wrong (the correction of
  `docs/STATUS.md` §3, 2026-12-07); the gaps that remain are written in
  `docs/PASEO-INTEGRATION-PLAN.md`.
- The `tool_call` of the wire names the tool and carries what it was called
  with and what it returned (`rawInput` and `rawOutput`), but no `kind`: a
  client that renders the call of a tool by its kind — a read, an edit, a
  shell — sees the name of the tool and nothing else.  The arguments of a
  call are positional, so a client that looks for named fields (`path`,
  `oldText`, `query`) does not find them.
- The thinking of the model does not travel as it is produced: the journal
  records bounded excerpts at the end of a request, and the wire sends
  "waiting for the provider" as a thought chunk at the start of every
  request, so a client that renders Thinking shows the placeholder through
  the whole wait (the observation of the owner of 2026-12-08,
  `docs/SESSION-REVIEW-2026-12-08.md`; the repair is named in the section
  "The loop, and the run it starts" above).
  **The state of the thinking travels since wave i69.**  The words travel as
  `agent_thought_chunk` (waves i23 and i29), and the state of the run
  travels as `yeah/thinking`: a request that began says `thinking`, a tool
  that was called, an answer that arrived, a finish and the end of the run
  say `ended`, and the notification travels only to the clients that asked
  for it in `_meta`.  The plugin of the orchestrator turns the state into
  one row of the timeline -- a call named `thinking`, running while the
  kernel says `thinking` -- so a client that renders the run by its last
  tool call draws «Thinking» and not a read that ended minutes ago (the
  live session of 2026-12-10, session-3-9c44f5, the turn of 13:37).  The
  claim is `the-orchestrator-sees-the-thinking-of-a-run`, and its control
  takes the send of the state out of the kernel.
- The process of the server outlives the agent.  A client that keeps the pipe
  of the server open after the last turn leaves an Emacs process alive, and
  some of those processes burn half a core in a tight loop of userspace: one
  of them was measured with 1.9 million involuntary context switches and six
  voluntary ones, and it never slept.  The read loop of the server is not the
  cause: an idle server costs no CPU and leaves cleanly when its input ends,
  and a server that waits for a turn the model never answers costs about four
  per cent of a core.  The spin is therefore on the path of the live request
  of the provider, and the loop itself is not localized yet.  The client that
  leaves the process behind is the plugin that spawned it: nothing closes the
  pipe of the server when the session of the agent is over.
  **Localized and repaired on 2026-12-01 (wave 149).**  The loop was the pump
  of the wire: `yeah-wire-pump-until` waited for a predicate with
  `accept-process-output` at zero seconds, which yields nothing, and the serve loop
  of ACP pumped it after every handled message while a turn was live -- so the
  server burned a core for as long as the model worked.  The pump now sleeps
  for fifty milliseconds between the turns, and two canaries hold the repair:
  one measures the pump itself, the other serves a request whose transport
  answers after three seconds and holds the CPU of the server during the
  served turn and the idle after it against their bounds.  The canary runs a
  fake transport, so what it proves is the kernel and the wire on the served
  path; the client of the real provider is caught by the live run, not by the
  canary.

**The rest of the surface, found on 2026-11-18.**  The list above is the
surface as it was on 2026-11-16 and as the plan of the owner names it
(§18.3, wave 43).  A second reading of the code of 2026-11-18 added four gaps
that this list does not name, and one of them is not in the core at all:

- The route of ACP in Paseo refuses a steering message before it sends the
  prompt (`packages/plugin/src/server/acp.test.ts`: "refuses unsupported
  steering before sending an ACP prompt").  The kernel has `session/steer`, so
  the ability is there and the orchestrator does not reach it.  The repair is
  in the repository of Paseo, not in this one.
- The outcome of a run does not travel over the wire: `usage`, `nudge`,
  `unfinished` and `error` are in the journal and not in `session/update`, so
  an orchestrator sees the `stopReason` and nothing else.
- Every connection to the provider creates a real session for the sake of the
  catalog of the provider, and that session stays in the journal of the kernel
  having done nothing.
- The plugin of Paseo speaks to a fresh Emacs process per connection instead
  of the service of the kernel over its socket.  The socket is the transport
  that lets a cancellation preempt a running prompt, and the service is the
  primary placement of this harness (§7 of `docs/ARCHITECTURE.md`).

The reading itself, with the evidence for every gap, is
`docs/PASEO-INTEGRATION-PLAN.md`.  The plugin of Paseo lives in this
repository now, in `plugin/yeah-provider/` (decision of the owner,
2026-11-18); it was outside the repository and outside version control
before that, and the two facts are recorded in the revision 4 of
`docs/PASEO-INTEGRATION.md`.

**The measurement.**

- The pilot is three tasks.  The sample is small, and the numbers of the runs
  of waves 33, 34, 35, 36, 37 and 38 (2 of 3, 1 of 3, 2 of 3 and one blocked,
  2 of 3, 2 of 3) differ by the noise of the provider and of the model.
- The second harness is `pi` 1.1.0, which is checked in the environment;
  `opencode` is not installed here.
- One verifier of the standing specification is a race.  The check of
  `bridge-keeps-the-answer` reads the buffer of an attached Emacs a hundred
  and twenty times while a thread keeps the parent late, and it fails only
  when the answer is really lost.  Six runs of the evidence bound that claim
  on 2026-11-16: five bit, and one did not — the control reached the
  subject, the verifier after the control still passed, the claim came out
  `inconclusive`, and the map came out `unknown`.  A claim whose control does
  not always bite is not established: until the check of that race is
  deterministic, the verdict of the map can be `unknown` for a reason that has
  nothing to do with the code it names.  The claim itself is not weakened
  here, and nobody may quote it as established on the strength of the runs
  where the race happened.

**The red canary of an archived claim (found 2026-12-08).**

- The canary `tests/checks/check-the-diagram-pipeline-renders-both-themes.sh`
  of the archived claim `the-diagram-pipeline-renders-both-themes` answers red
  on `main` (measured 2026-12-08 on the tree of `b04e6b1`; the claim is
  archived, so the gate does not run it).  Two probes fail.  The textual
  probe names `scripts/demo-session-screenshots.sh`, which since 2026-12-07
  (9172291) resolves its own Emacs beside the one chain of the search
  (`scripts/lib/tools.sh`).  The missing-instrument probe sees the pipeline
  answer 0 where PlantUML is not there: the probe strips `HOME`, the
  directories of the `PATH` and the store of nix, and the chain still
  resolves the instrument through the real home of the user (`getent
  passwd`, the step of `scripts/lib/tools.sh`) -- on this host
  `~/.nix-profile/bin/plantuml` is there, and no environment of the probe
  can strip it.  What is open, and it is a wave of its own: either the demo
  script reads its tools from the one chain, or the owner decides how the
  missing-instrument promise is measured on a host whose real home carries
  the instrument -- the probe cannot prove absence on it today.

### 17.2 The decisions of the owner

None of these may be decided by an agent.  Each of them is recorded with
`mathc record` when a person decides it, and not by an edit of the code.

**The decisions of 2026-12-17 (az, the choice form over the six
findings and the open work):**

- The reliability plan (`docs/plan-2026-12-16-reliability.md`) is
  merged into this file as history: П1 (the debrief file) is
  implemented (e45c7f6), П2 (turn-end on every terminal) was refuted
  by the code and confirmed by the journals, П3 (the restart after the
  release) is done and the kernel stamp names the running release, П4
  (the delivery metric) is measured -- three live runs answered
  completed with one nudge each (2026-12-17, `tests/live/
  live-answer-delivery.el`); the plan's own critical check stands.
- The delivery reserve of the output budget: the share of 20% with the
  floor of 4096 tokens -- implemented (§18.5).
- A supervised child of a delegation that never called `finish' ends
  as a failed child; a child with no supervision budget keeps the
  contract of waves 35–37 -- implemented (§18.5).
- The answer of a run does not have to travel through `finish` when
  the run delivered its words: the check of the task is the arbiter,
  and the state of a run is not a proof that the instructions of the
  task were followed -- the contract stands as waves i75/i96/i110
  drew it.
- The shape "a run whose model answered with an empty message" is a
  run that was never measured, not a failure of the agent: the rows of
  such runs in `docs/LIVE-EVIDENCE.md` and in every future pilot are
  read as unmeasured, and the parity sums count only measured rows.
- Every `session/update` on the wire carries the wall clock of the
  moment it left the kernel (`timestamp`, additive) -- implemented
  (21e5921).
- An oversized state of a handoff is compacted by the kernel into a
  pointer to the file the kernel wrote, and the handoff settles --
  implemented (this wave); the state field's contract grows the
  kernel-written pointer as its legal content.
- The client of a session (the id of the orchestrator's agent) rides
  the kernel record and the service log -- implemented (this wave);
  the plugin pass-through of the per-agent id is the open remainder
  (the kernel reads the environment and the `_meta` of the wire
  today).
- The release v0.14.3 is authorized: the tag and the push of the main
  follow this wave's gate.
- Deferred by the owner: the redraw of `site/assets/og.png` (design
  work), the stability of `paseo logs` after a restart of the daemon
  (the recommendation 4 of the transport incident of 2026-12-14).

**Open since 2026-12-08 (the visual follow-ups):**

- The promotion of `/benchmark/` to its own page — decided by the owner on
  2026-12-13 by direct request and implemented on `feat/site-benchmark-tab`
  (see `docs/site-waves/wave-4-owner-decisions.md` §2, the decision record).
- `site/assets/og.png` is a drawn graphic from 2026-11-30 that reads
  `v0.4.0`; the core is at v0.10.2.  Redrawing it is design work of the
  owner, not a wave of the code.
- The clock of a record reaches the attached placement but not the
  service placement: `session/update` carries no timestamp.  Adding the
  field is an additive extension of the ACP surface (a client that
  ignores unknown fields is unaffected); whether the wire grows is the
  owner's decision.

**One of them was decided on 2026-11-16 (az): the priority of the next wave.**
It is recorded as the judgment claim
`the-owner-decided-the-order-of-the-next-waves` — a human review, bound to
the materials of this repository by `mathc record` — and the plan that the
decision refers to is §18.  The decisions that §18.5 names stay open: no
wave of that plan takes them, and no agent may take them either.

- ~~The threshold of the parity, and the final set of the tasks of the
  benchmark (`docs/PLAN.md` §13).~~  **Decided on 2026-12-07 (az delegated
  the choice to the agent of the session): the standing set is
  `parity-set-v1`, the twenty-one tasks of `bench/manifest.el`, and the
  parity rule is the one §13 states — at least 17 of 21 and at least one
  task fewer than the comparator, with the repetition rule for differences
  of two tasks or fewer and cost as a separate flag.**  Recorded as the
  judgment claim `the-owner-set-the-parity-threshold`.  The rule does not
  make the pilot a verdict: until a comparative run is published on
  `parity-set-v1`, parity is still not claimed anywhere.
  **Renewed on 2026-12-11 (az): the standing set is `parity-set-v2`, the
  twenty-three tasks — `read-large-diff` and `stop-a-process-tree` joined
  the twenty-one — and the rule is the one §13 states for the second
  set.**  Recorded as the judgment claim
  `the-owner-set-the-parity-threshold-v2`.
  **Renewed again later the same day (az): the standing set is
  `parity-set-v3`, the twenty-four tasks — `run-a-huge-output` joined
  the twenty-three — and the rule is the one §13 states for the third
  set.**  Recorded as the judgment claim
  `the-owner-set-the-parity-threshold-v3`.
- Whether a run that the provider silenced is a failure of the agent or a run
  that was never measured.  The runner of the benchmark knows a run that the
  provider failed from the error records of the journal; the silence of the
  provider is not an error record, so such a run counts against the agent
  today.  The decision changes the number of every pilot, and the pilot of
  wave 36 measured a task of Yeah in that shape (docs/LIVE-EVIDENCE.md, "The
  live checks and the pilot after wave 36").  **Decided on 2026-12-05
  (az): such a run counts against the agent.**  Recorded as the judgment
  claim `the-owner-decided-a-silenced-provider-is-a-failure`; the road
  that serves the decision is an agent that recovers -- the bound of one
  request (2026-12-05) and the bounded retry of wave 48 make the silence
  an honest failure with a reason.
- The second harness of the comparison, if it is not `pi`.
- The placement of the frame server for the pixel check.  The check is outside
  the map of the method: without a frame server it is blocked, and not a pass.
- The priority of the next wave: the parallel children of Stage 7, a wider
  pilot, a real editor against a live provider, or the gaps of the service
  path.  **Decided on 2026-11-16 (az):** the order is wave 41 (the
  deterministic verifier of the bridge), wave 42 (the process of the server),
  wave 43 (the surface of ACP for an orchestrator), wave 44 (parallel
  children in a live turn) — §18, recorded as the judgment claim
  `the-owner-decided-the-order-of-the-next-waves`.
- The minimum versions of Emacs and gptel, and the cycle of the releases.
- The policy of the unattended command and of the network.
- Whether a restricted evaluation deserves a design of its own process at all.
- The access of the service to the personal buffers of the person.
- The channels of the distribution and the signing of the packages.
- The compatibility with Apache-2.0 of every optional integration.
- The road of a provider that stalls often: the journal of a stall names the
  model, the byte count and the time of it since wave i35, and the numbers
  are waiting for a policy -- route the next run of that model away, warn,
  or keep only counting.  The decision changes what a run does on a stall,
  so it is the owner's.
- The bound of silence of `glm-5.3-flash` and of every cheap model the tests
  run on: today it is the default 240 seconds by the absence of an entry,
  which the docstring of the alist names on purpose (2026-12-08); a measured
  entry of its own is the alternative.
- The answer of a replay: with the streamed answer journaled, the replay
  shows the words of the answer and the summary of `finish` -- both, in the
  order the wire carried them.  If the owner wants the verdict folded into
  the answer or the words dropped when a verdict exists, that is a change of
  what a client sees twice.
- The delivery reserve of the output budget: a long-thinking round
  cannot be warned inside itself, so the warning share (0.8) is crossed
  inside the round and the round overshoots the budget (measured
  2026-12-12: one request at 14,706 output tokens; the warning at
  95.7 percent; the overshoot to 39,609 of 32,768 -- session-2-de7533).
  The bottom of the delivery ladder (wave i96) already delivers the
  answer over such an overshoot; whether the kernel also reserves a
  share of the budget for the delivery -- and what fraction and floor
  -- is the owner's decision.  **Decided on 2026-12-17 (az): the
  kernel reserves the share of 20% of the output budget for the
  delivery, with the floor of 4096 tokens -- the work of the run
  stands on the work line (`yeah-turn--work-budget`), and the tokens
  behind it belong to the delivery; the fraction of zero restores the
  road the kernel owned before.  Implemented with
  `tests/checks/check-...` bound to the claim
  `the-delivery-reserve-keeps-the-answer-funded` (§17.1).  (§18.5)
- The budget of the completion supervision of a child of a delegation.  The
  default of the kernel is positive since wave 39, and the default of the child
  is still zero: a child that only talks and never calls `finish` ends as a
  completed child today.  The wave did not change the default of the child,
  because the claims of the delegation (§17.1) do not say that a child that
  never finishes is a failed child, and a silent change of that meaning would
  make the claims of wave 35–37 untrue.  **Decided on 2026-12-17
  (az): the child carries the parent's supervision, and a supervised
  child that never called `finish' ends as a failed child; a child
  with no supervision budget keeps the contract of waves 35–37.
  Implemented in `yeah-subagent--finish` and
  `yeah-subagent-max-nudges` (the default is the parent's three).**
  (§18.5).

### 17.3 The order, if the owner says nothing

The owner did say something about the next waves on 2026-11-16 (az), and that
order (§18) comes first.  What follows is the order of the rest, if the
owner says nothing about them either.

1. **The pilot again**, with a larger set of tasks, when the provider answers.
   The row of a run that did not finish names the shape of it since wave 38,
   so a reader of the pilot sees the cause of a failed check and not only its
   verdict.  Whether such a run is a failure of the agent or a run that was
   never measured is still the decision of the owner (§17.2), because it
   changes the number of every pilot.
2. **The pixel check**, when the owner names the place of the frame server.

Wave 38 closed the naming of the shape: the reason of the row of a run that
did not finish says what the journal of the run holds, and the verdict of the
row is not touched by that.

Wave 37 closed the depth of the tree: the children of a run and their depth are
in the journal now, and a restart of the harness finds the child of a run again
and tells what became of it.

Wave 36 was the plan above that said otherwise: it was to be the parallel
children of the delegation, and the audit proved that several children in one
turn of the parent work already.  Wave 36 was the defect that the audit found
instead — the delegation was written into the journal of another run — and with
it the short id of the child and the time of the child.

Re-opened when a person says so: the math-coding aim block in AGENTS.md is
written by `mathc install` and is not edited by hand.


## 18. The plan of the open waves — the truth of 2026-12-07

The sequence below replaced the letters S1a-S4 on 2026-12-07 (wave i11):
the audit of the wave found every letter implemented and closed - S1a in
the split of 2026-12-03 (wave 182), S1b in the plan-mode loop whose
acceptance runs as
`tests/checks/check-a-plan-mode-session-plans-and-finishes.el`, S2 in the
file scope of `grep`, the `exit_code` and `duration_ms` fields of
`tool-end` (waves 184 and 187) and the reason a gone job names, S3 in the
tool `xref-definitions` of `lib/yeah-xref.el`, S4 in the guidance of a
repeated refusal, the read-only hint of the tools of an MCP server and
the assisted finish. The closed narrative, with the claims that close
every letter, lives in `docs/archive/plan-history.md` (section 20). The
claim `the-plan-of-open-waves-names-what-is-open` keeps this section
honest: this section names no archived claim, and a wave that closes its
work moves its letter here and its narrative to the archive.

**T1 - the uncovered surface of the map.** This is a standing sequence,
not one wave. The map names the files the claims do not touch
(`mathc next` walks them one at a time; the first is
`ELISP_BEST_PRACTICES.md`), and every wave may close a file by giving
the code it describes a claim with a control that bites. A file that
stays uncovered is not a defect; a file whose subject changes while its
claims hold nothing about it is.

**T2 - the loop measures its own waves.** The practice the letters left
behind: a wave that runs inside Yeah measures its share of bash calls
and its refusals through `journal-query`, and the numbers land in the
note of the wave. Wave i10 ran outside Yeah (a Codex session in Paseo
that analyzed a Yeah session), so its note carries the journal numbers
of the session it analyzed instead - the practice bows to the honest
source of the numbers.

**T3 - the decisions of the owner stay open in section 17.** The
integration with Paseo waits on the adapter of the orchestrator and on
the operating model of the service placement (section 17.2 and
`docs/PASEO-INTEGRATION-PLAN.md` section 5); `finish-assisted` waits in
section 17.2. No agent decides them silently.

**Wave i119 — closed on 2026-12-14.** The explicit self-handoff of a
run that cannot fit its output budget: the model calls the built-in
`handoff` tool, the journal records the transfer with the frozen chain
fields, the run ends in the terminal state `handed-off`, and the
controller automatically queues the next micro-run with the original
task, bounded by `yeah-control-default-max-micro-runs` (default 4, the
owner decision of `docs/AGENT-MICRO-RUNS-PLAN.md` §9).  The wave
narrative and its claims live in `waves/wave-i119.json` and
`waves/wave-i120.json`; the live GLM test of a real chain of at least
two micro-runs was the open criterion and is **closed on 2026-12-15**:
the live chain ran twice that day -- the baseline run and the
acceptance run on the fixed code (`docs/LIVE-EVIDENCE.md`, "The
acceptance run of the fixed chain (2026-12-15)", both 2026-12-15), 4
micro-runs with 4 settled handoffs against the baseline's 52 failed
attempts, and the transfer was honest at the chain limit.

**Wave i122 — closed on 2026-12-15.** The live canary of the delivery
(`tests/live/live-answer-delivery.el`) ran against the real provider
twice on 2026-12-15 and held the invariant of wave i75: the terminal
state was `completed`, the `assistant-message` carried the answer with
`from-thinking` absent (the model's own words, 0 records delivered from
thinking), and the ladder paid exactly one refusal round per run -- the
nudge that names the `finish` tool -- before the finish settled.  The
command, the numbers with their `journal-query` sources and the
verdict live in `docs/LIVE-EVIDENCE.md`, "The live canary of the
delivery (2026-12-15)"; the wave record is `waves/wave-i122.json`.  No
code changed: a green canary closes as a measurement, not a repair.
The count of the refusal rounds (1 per run) is **material for the
owner's decision** on tightening the block of wave i108 (§17.1) and is
left to the owner; this wave does not decide it.

**Wave i123 — closed on 2026-12-15.**  The wire of ACP learned the
difference between the answer and the report of the run.  The live
session session-2-e70a20 (2026-12-15) showed the person the answer of
the model and then the summary of the `finish` as a second message on
the same channel: the finish branch of `yeah-acp--update-for` carried
the summary of every finish as another `agent_message_chunk`, and the
comment that called the summary "the answer of the agent" dated from
before the waves i75 and i110 moved the answer to its own road.  The
wave adds the guard `yeah-acp--delivered-words-p`: when the records of
the session already hold a substantive assistant-message (no
`:progress` note -- the road is never the answer, wave i86 -- and a
payload of at least `yeah-turn-delivery-min-text-chars`) or a promoted
summary (`:from-summary`, wave i110), the finish sends no message
chunk at all; the report of the run stays in the journal, which the
replay reads.  Suppression was chosen over a thought chunk: a thought
chunk is the road the client renders as the thinking of the model, and
the report of the run is neither the thinking nor the answer -- it is
the bookkeeping at the end of the road, and the journal already holds
it.  The channel of the last hope keeps its old road: the finish that
is the only words of the run (the model that answers through the
finish tool) still carries its summary as the message.  The red unit
came first: two failures at 2026-12-15 08:37 UTC (the finish beside
delivered words, the finish beside a promoted summary), the fix at
08:41 UTC with the full acp suite green.  Claim:
`a-finish-beside-delivered-words-is-not-a-second-answer` -- verifier
`./scripts/dev ert tests/unit/test-yeah-acp.el`, control
`sed -i 's/(and records (yeah-acp--delivered-words-p records))/(and
records nil)/' lib/yeah-acp.el` (the broken guard returns the summary
to the message channel -- red).  To hold the map budget of 50, the
stable low-risk claim `the-version-has-one-source` went dormant (the
weekly full run keeps it; the precedent of the sidebar claim of
2026-12-14).  Wave record: `waves/wave-i123.json`.

**Wave i139 — closed on 2026-12-17.**  The installer of the attached
placement on the stock Emacs application for Android:
`install/yeah-android-fetch.el` is one file without git, tar or curl --
the person downloads it alone, loads it with `M-x load-file`, runs
`M-x yeah-android-fetch`, and the 115 pinned raw files (yeah of this
branch: 88; gptel v0.9.9.6: 18; compat 30.1.0.0: 8; transient
v0.9.4: 1) travel over the built-in HTTP of Emacs, with
`init-android.el` written beside the tree.  A lost file answers
`yeah-android-fetch-failed`, never a false success; the two facts the
device decides (subprocess support, TLS) are the probes of
`M-x yeah-android-fetch-probe` and the reading of
`docs/ANDROID-ATTACHED-RUN.md` -- they remain unrun on a device, and
the claim does not name them.  Claim:
`android-fetch-installs-without-git-tar-or-curl` -- verifier
`./scripts/dev check
tests/checks/check-android-fetch-installs-without-git-tar-or-curl.el`,
control `sed -i 's|lib/yeah\.el"|lib/yeah-NOPE.el"|'
install/yeah-android-fetch.el` (the coverage, the fetch child and the
load child answer red together -- bitten 2026-12-17).  Wave record:
`waves/wave-i139.json`.

**Wave i140 — closed on 2026-12-17.**  The first live run of i139 on the
stock Android application died at `void-function gptel-make-openai`:
the constructor and `gptel-request` travel through package autoload
cookies, which a raw load-path layout never processes.  The generated
`init-android.el` now generates and loads `gptel/gptel-autoloads.el`
once, and the check holds the generated snippet to that contract by
content (control: remove `loaddefs-generate` from the installer --
red).  Wave record: `waves/wave-i140.json`.

**Wave i195 — closed on 2026-12-20.**  The gptel side of the accounts
contract of wave i194: `lib/yeah-gptel-providers.el` builds the gptel
backend of the kind an account names (openai, openai-responses), refuses
an unknown kind and a gptel-less world instead of pretending, probes a
backend with one minimal request -- synchronous and bounded for batch
roads, asynchronous for the interactive roads of the wizard -- and
registers build and probe on the contract with one install.  Claims:
`the-gptel-provider-builds-the-kind-it-names` and
`a-failed-probe-is-an-error-not-a-success`, both ERT-bound with sed
controls that bit (2026-12-20).  Wave record: `waves/wave-i195.json`.

**Wave i196 — closed on 2026-12-20.**  The wizard of the provider
accounts: `M-x yeah-configure-model` walks the dialect, the account, the
key and the models, and writes the three files the accounts layer speaks
-- the accounts file (no secret), the keys file (0600) and the service
init (provider install, accounts load, default model); an account
updates instead of duplicating, and an empty key keeps the stored one.
`M-x yeah-configure-probe` asks the provider itself without waiting.
Claims: `the-wizard-writes-the-secret-only-into-the-keys-file` and
`the-wizard-init-loads-and-defaults-the-account`, canary-bound with
controls that bit (2026-12-20).  Wave record: `waves/wave-i196.json`.

**Wave i199 — closed on 2026-12-21.**  The heartbeat of wave i93
learned the suspended frame: the OS hides the frame before it freezes
the process, so the beat that sees an iconified frame forgets the
baseline and the first beat after the return clears the suspension
without a record -- the phone had written hours of `main-thread-stall'
on every return to the app.  The open of an agent became a whole
screen: `yeah-product-sidebar-on-open' shows the session sidebar beside
the transcript and `yeah-product-compose-on-open-always' ends every
open with the composer under it, the cursor in the input -- the phone
sets both, the desktop defaults stay reading.  Claims:
`a-hidden-frame-names-no-stall`, `the-opened-agent-shows-the-sidebar`
and `the-opened-agent-opens-with-the-cursor-in-the-composer`, bound to
the two new checks with sed controls that bit (2026-12-21).  Wave
record: `waves/wave-i199.json`.

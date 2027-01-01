# PLAN — the live plan of Yeah

> **Status: the live plan — what is open now.**  Rewritten on 2026-12-21
> from the ledger of the previous PLAN.md: the plans that had been executed
> or superseded moved to `docs/archive/`, and this file keeps only what is
> open.  The full §17.1 ledger with the «Repaired on…» marks of every
> closed defect, the full §17.2 decision record and the §18 wave log live
> in `docs/archive/plan-2026-12-21.md`; the closed stages, the closed wave
> history (§16) and the Paseo order (§19) live in
> `docs/archive/plan-history.md`.  Older documents that say
> "`docs/PLAN.md` §16" or "§19" mean the archive now.
>
> The machine-checked present is `spec.json` and `./scripts/dev map`; the
> live numbers with dates and commands are `docs/STATUS.md`; the
> normative target is `docs/ARCHITECTURE.md`; the binding engineering
> rules are `docs/ENGINEERING.md`.  A number without a date and a command
> is a memory, and a memory is not evidence.

## 1. Current baseline

The kernel, the wires and the product surfaces work and are measured; the
dated numbers with their commands are `docs/STATUS.md` §2, and the machine
verdict of the tree is `./scripts/dev map`.  The release of the core is
v0.18.0 (`VERSION`); the journal of the site and the mobile page carry
their own releases.

Stages 0–7 are implemented offline.  The distance to a usable product is
no longer in missing stages: it is the open work of §17.1 — the live gap
of the delegation, the delivery health of the answer, the remaining gaps
of the ACP surface, the packaging wave and the decisions of the owner
(§17.2).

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
through the emacsclient bridge; external clients and orchestrators speak
ACP or MCP to the same service.  The attached `M-x yeah` placement
remains the demo, development and fallback path.

## 3. Where the plan documents went (2026-12-21)

The plan documents that had been executed or superseded moved to
`docs/archive/` on 2026-12-21.  What each of them was and why it moved:

- `docs/archive/AGENT-MICRO-RUNS-PLAN.md` — executed: the handoff and the
  chain of micro-runs landed as waves i119/i120 and the live chain closed
  its criterion on 2026-12-15.
- `docs/archive/AGENT-QUALITY-PLAN.md` — proposal of 2026-12-08,
  superseded by `docs/archive/plan-2026-12-16-reliability.md` and the
  decisions of the owner of 2026-12-17.
- `docs/archive/ARCHITECTURE-CATCHUP-PLAN.md` — the tracks A–E are landed;
  the machine verdict is `./scripts/dev map`.
- `docs/archive/GAPS-2026-11.md`, `docs/archive/GOALS-2026-11.md`,
  `docs/archive/PLAN-AGENT-2026-11.md`, `docs/archive/PARALLEL-PLAN-2026-11.md`,
  `docs/archive/PLAN-USABLE-2026-11.md`, `docs/archive/PLAN-NEXT.md`,
  `docs/archive/TRENDS-2026-11.md` — the reading of November 2026: a past
  tree, not the current one.  The still-important pieces (the mixed
  message, the verdict of a research-only run) are distilled into §17.
- `docs/archive/HARNESS-QUALITY-PLAN-2026-12-08.md` — superseded by the
  reliability plan of 2026-12-16.
- `docs/archive/IMPROVEMENTS-2026-12-03.md` — the reading of 2026-12-03;
  its repairs carry their waves in `docs/archive/plan-2026-12-21.md` §17.1.
- `docs/archive/IMPROVEMENTS-2026-12-15.md` — all three improvements are
  resolved; №3 was decided and implemented on 2026-12-17.
- `docs/archive/PASEO-INTEGRATION-PLAN.md` — the order of the work moved
  to `docs/archive/plan-history.md` §19 on 2026-12-03; the wire gaps that
  stay open are distilled into §17.1, and the live state is
  `docs/PASEO-INTEGRATION.md`.
- `docs/archive/SITE-DIAGRAMS-PLAN.md` — the diagrams are drawn; the frame
  and the voice are `docs/SITE-DESIGN.md` and `docs/SITE-STYLE.md`.
- `docs/archive/WEB-UI-PLAN.md` — a design that no wave was ever assigned
  to; adopting it is the decision of the owner (§17.2).
- `docs/archive/plan-2026-12-16-reliability.md` — merged into §17.2 as
  history by the decision of the owner of 2026-12-17.
- `docs/archive/REVIEW-2026-11-15.md` and
  `docs/archive/SESSION-REVIEW-2026-12-03.md` …
  `docs/archive/SESSION-REVIEW-2026-12-11.md` — the session reviews of
  November and early December, and the fresh review of 2026-12-19
  (archived the day its live findings were distilled into §17.1):
  every session review now lives in `docs/archive/`.
- `docs/archive/TRANSPORT-INCIDENT-2026-12-08.md` …
  `docs/archive/PLATFORM-SLICES.md` — the older incident reports
  (the two transport incidents and the churn incident of 2026-12-19),
  the research analyses of the external
  harnesses (`EMACS-AGENTS-*`), the context-window report on a past
  revision, and the two proposals that their waves executed
  (`SERVICE-STOP-VS-CLIENTS`, `PLATFORM-SLICES`).  The evidence note
  `docs/archive/UNPROVEN-IDS-2026-12-15.md` moved beside them: its
  kernel recommendations are implemented (the client id rides the kernel
  record since the decision of 2026-12-17) or deferred by the owner
  (§17.2).

Every reading of a past tree — session review, incident report, gap
analysis, quality plan — lives in `docs/archive/`, and a new one lands
there directly: it is history the moment it is written, and the entry
point (`AGENTS.md`) carries the rule of how to read it.  The live
numbers are `docs/STATUS.md`; the live runs are
`docs/LIVE-EVIDENCE.md`.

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

## 13. Decisions still requiring product ownership

These are not implementation details for an agent to decide silently; the
live decision record and the decisions already taken are §17.2.

- exact minimum Emacs/gptel versions and release cadence;
- default unattended capabilities and command/network policy;
- service-mode access to personal buffers;
- whether a restricted evaluation deserves a design of its own process at
  all — the sandbox wave starts only after its analysis is reviewed, and
  its file `lib/yeah-sandbox.el` is deliberately absent until then;
- package distribution channels (MELPA/ELPA/bootstrap) and signing;
- the compatibility with Apache-2.0 of every optional integration.

## 17. What is left, and who decides it

### 17.1 The open work of the code

The full ledger of the open work, with the «Repaired on…» mark of every
defect that a wave closed, is `docs/archive/plan-2026-12-21.md` §17.1.
What is genuinely open today, each with its evidence:

1. **The delivery health of the week is unpriced; the ten-day window
   is green.**  The reading of 2026-12-20 answered red (22.1 percent
   over 375 turns, `yeah-delivery-health-red-above`).  The reading of
   2026-12-26 measures 18.6 percent over the last 10 days (199 turns,
   37 assisted) -- under the threshold of 20 -- while the 7-day window
   holds only 31 turns (38.7 percent), too few to price the defect.
   The prevention waves i187/i188 are in; the ritual stays: watch the
   share, and a week whose meaningful window answers red again is the
   next prevention wave.
2. **The live delegation gap.**  Repaired on 2026-12-29 (verified, wave
   i293): `tests/live/live-two-children.el` answered green twice on
   qwen3.8-flash (the owner named it for the run while the GLM quota is
   exhausted) — the parent completes, two spawns sub-1/sub-2 in one turn,
   two child-ends.  The red of 2026-12-10 (glm-5.3-flash through the zai
   responses endpoint) was closed by the waves that followed; the
   children's turns start and end on the current tree.  The offline
   canary of wave 110 had quietly gone red — its claim is archived (the
   gate skips it) and its fakes predated the delivery guard of wave i83;
   wave i293 repaired the fakes (the parent carries its answer as
   streamed message text; supervision is isolated as in the unit test),
   the control bitten.  What stays open: the live journals still show
   caught rough edges — an intermittent `file-already-exists' on the
   sessions directory during concurrent spawns, and `void-variable'
   jka-compr errors in a child (item 27).  The spike of the child-process
   road lives in the parked branch `feat/recursive-spawn` (06755f7,
   2026-12-27: `lib/yeah-subagent-process.el`, the wire answers pending);
   it is WIP, not merge-ready — the owner chose the in-process path (A)
   for this gap on 2026-12-29, and the process road stays a separate
   effort.
3. **The mixed message.**  A message that reports a finished work and
   announces the next step still reads as a result, because
   `yeah-turn-plan-regexp` matches the announcement only in its pure
   forms; every correction pays a full roundtrip of the context.  The
   repair plan is §1.1 of `docs/archive/PLAN-USABLE-2026-11.md`; the
   verdict of a research-only run that never changes a file is a decision
   of the owner (§17.2).
4. **The wire, as an orchestrator sees it.**  The `cwd` of a session does
   not reach the tools; `session/set_mode` and `session/set_model` do not
   exist, so the permission profile and the model cannot change over the
   wire; the outcome of a run (`usage`, `nudge`, `unfinished`, `error`)
   does not travel in `session/update`; `tool_call` carries no `kind`; the
   per-agent client id stops at the kernel record — the pass-through in
   `plugin/yeah-provider` is the open remainder.  The reading with the
   evidence of every gap is `docs/archive/PASEO-INTEGRATION-PLAN.md`; the
   live state is `docs/PASEO-INTEGRATION.md`.  The process of the
   server outlives the agent as well: nothing closes the pipe of the
   server when the session of the agent is over (the spin itself was
   repaired by wave 149), so a client that leaves its pipe open leaves
   an Emacs process behind.
5. **The margin of the freeze on a large read.**  The kernel repairs of
   December (waves i86–i89) hold; what stays open is the live redisplay
   measurement (a screen is owed to it), the incremental projection, and
   the end-to-end question on the bench task `read-large-diff` of
   `parity-set-v3`.
6. **The delegation margins.**  A child that was running when the Emacs
   died is not brought back to life; the steering route of ACP in the
   orchestrator is the repository of Paseo, not this one.
7. **The product checks.**  A real editor against a live provider is not
   checked yet; the bridge is verified against a live Emacs server and not
   against a person's Emacs in day-to-day use; the picture of the
   interface is compared with itself and not with a stored golden picture.
   PTC stays experimental, off by default, and is not a security boundary.
   (Reconciled 2026-12-29: the pixel check refuses stored goldens by
   design — a stored picture fails on every machine whose fonts differ,
   `tests/pixel/check-interface-is-seen.sh`; the golden road is an owner
   decision (§17.2) and the same-run A/B stands until then. The
   contradiction is reported, not resolved silently; see
   `docs/archive/DEBUG-LOOP-DESIGN-2026-12-29.md` §3.)
8. **The skills (S9).**  Declarative skills and read-only resources work;
   the scripts a skill may bundle are not executed.
9. **The packaging wave.**  The kernel does not carry the headers of a
   package yet; the package-lint canary
   (`tests/checks/check-package-lint.el`) answers 2 (blocked) until the
   wave that introduces the headers, adds the claim with a control and
   wires `scripts/elint-install` to the MELPA archive.  It is the
   prerequisite of the distribution decision (§17.2).
10. **The red canary of an archived claim.**
    `tests/checks/check-the-diagram-pipeline-renders-both-themes.sh`
    answers red on `main` (found 2026-12-08); the claim is archived, so
    the gate does not run it.  What is open is a wave of its own: either
    the demo script reads its tools from the one chain, or the owner
    decides how the missing-instrument promise is measured on a host whose
    real home carries the instrument.
11. **The map under parallel workers flaps.**  Three runs of
    `gate-fast` on 2026-12-19 (06:13–06:18 UTC) answered
    `every-control-reaches-its-subject: refuted`, while the same check
    on the same tree and in the `git archive` copy answered 0, and a
    full run with `MATHC_WORKERS=1` (373 s) answered green with a
    control that bit.  The flap repeated on 2026-12-21: one gate
    answered 3 on the map step, the next answered 0, and three later
    runs (gate and map, on the branch and on the clean `main`)
    answered 3 again on the same claims — the verdict of the map is
    not stable, and the budget line names the same six claims every
    time.  The mechanism is a hypothesis (the controls of parallel claims
    break the shared checkout of the copy), not a measurement.  The
    choice — `MATHC_WORKERS=1` in the rituals of this host, or the
    isolation of the copies in mathc — is the owner's (§17.2).  The
    reading is `docs/archive/SESSION-REVIEW-2026-12-19.md` §8.  Again on
    2026-12-31 (06:10–06:21 UTC): three runs of `gate-fast` on a branch
    that changes documents only answered 3 on one claim,
    `prompts-strip-text-properties` (inconclusive in the copy of the
    method), the third of them with `MATHC_WORKERS=1`, while the same
    check answered 0 on `main`, on the branch and in a `git archive`
    copy of it.  The parallel controls are not the whole mechanism.
12. **The allocator of the waves does not see branch names.**  The
    collision of 183/184 on 2026-12-19 happened because `wave-next`
    counts the waves of the working tree and the wave stubs, not the
    names of the local branches; the renumbering and the fix commit
    `535aa2a` restored the wave file that a rebase had deleted.  The
    candidate: scan the names of the local branches too.  The reading
    is `docs/archive/SERVICE-CHURN-INCIDENT-2026-12-19.md` §4.
13. **The socket check of the plugin is broken on `main`.**
    `tests/checks/check-the-plugin-talks-to-the-core-over-the-socket.sh`
    builds a launch without `accounts`, and `launchEnv` falls on
    `accounts.map`; the claim behind it is archived, so the gate does
    not hold the check.  The repair is a wave of its own.  The reading
    is the same incident §4.
14. **The memory of a long-lived service.**  The service that served
    the long session-6 grew to 4.6 GB RSS (56 percent of the RAM of
    the host, measured `ps -eo pid,rss` on 2026-12-19 11:31 UTC) and
    was killed by memory together with a gate.  A budget of the memory
    of the service is the open candidate.  The reading is the same
    incident §4.
15. **The margins of the fourth «Познай себя».**  From the reading of
    `docs/archive/SESSION-REVIEW-2026-12-19.md`: a stray token resets
    without a trace for the model (the person sees no stray, and the
    model never learns its token died — §3.5); the kernel stamp of a
    running core can disagree with the HEAD of the checkout it serves
    (`237914a` against `630de5a`, §3.7); a handoff refused by the
    validator at a spent budget has no corrective retry (§5); the
    drought-nudge comes late and the plan «исследуй всё → пиши всё»
    loses to the output budget (§6); the static input of a real
    self-session holds about 25k tokens per read-only request
    (2 957 888 cached over 79 requests, `journal-query`, 2026-12-19 —
    the waves 153/155/156 dieted the bench session to 4 138 static
    tokens, and the real session still pays twenty-five thousand); and
    the procedural guard — the gate before `main` and the quiescence
    of the live journals before the install — is a ritual the session
    of 2026-12-19 skipped once, and a red check landed in `main`.
16. **The phone walk of 2026-12-23: the defects the tree cannot reach.**
    The owner walked the phone and reported five defects.  Three were
    repaired by wave i219 — every pick in the sidebar opened a new twin
    journal buffer, the `main-thread-stall' records rendered as
    top-level messages that grew with every freeze of the port, and
    the icon decoration trusted the Android font fallback that draws
    empty boxes beside the touch buttons.  What stays open lives
    outside this tree: a swipe from the left answers buffer switching
    instead of winner-mode (the binding is the phone's own touch
    layer, which is not in this repository); the provider-settings
    screen stays in place after its Save button (no provider-settings
    buffer exists in the kernel, so the screen is also the phone's
    own); and a stylus tap on the minibuffer hangs the port with an
    endless buzz — a behaviour of the Emacs Android build whose cause
    cannot be named from this host, and a hypothesis is not a repair.
    Closing them needs the phone's init or the device itself; the
    evidence is the owner's report and the screenshot of 2026-12-23
    23:12 (Android 1440x2946), not a check this tree can run.
17. **The phone walk of 2026-12-24: the approval surface.**  The
    owner answered a permission question on the phone and the run
    stayed `awaiting-approval': two tools asked at once (`run-status'
    and `journal-query'), the single approval view kept only the
    newest question, and the oldest waited for its deadline with no
    view and no answer.  Both tools declare the risk `read' and
    needed no question at all — the attached path asked them anyway,
    because its person answerer kept a second, stale name list
    instead of the kernel's no-question decision.  The answer
    `always' was not remembered on that path either, and the answer
    buttons read as links and answered neither the stylus nor the
    finger of the phone.  Wave i223 repairs the four that live in
    this tree: the approval view holds a queue of waiting questions,
    the async profile road asks the kernel's no-question and standing
    decisions first, the interactive answerer scopes and remembers
    the answer, and the answer buttons answer RET, mouse-1 and
    mouse-3 with a button face.  What stays open lives in the
    phone's own repository (yeah-mobile): the global tool bar does
    not yet carry a `Разрешение' button that is always visible while
    a question waits — the kernel now owns the count and the raise
    road (`yeah-approval-ui-count', `yeah-approval-ui-raise', the
    mode-line segment), and the touch layer of the phone must read
    them into its toolbar.  The kernel cannot paint the phone's tool
    bar from this tree; the evidence is the owner's report and the
    screenshot of 2026-12-24 05:34 (the journal read `run-status
    Awaiting Approval' and `journal-query Running', with the first
    approval empty: `Resource: nil, Arguments: []').

18. **The mobile road of 2026-12-24: the permissions of the person,
    the evaluation of the kernel and the sources of the release.**
    The owner chose the road of the next minor version after the walk
    of the v0.60 build; the facts that ground it were measured on
    2026-12-24.  The page of the site answered v0.60 after the
    release of v0.61: the commit 11c39cd wrote the journal of builds
    and left the header, the hero, the button and the sha256 of
    v0.60, and the phone of the owner took v0.60 because the button
    sent it there (the owner's report, 2026-12-24 17:00 UTC); the
    release itself is live — `gh release view v0.61` answers the APK
    of 66360049 bytes with the digest
    `58c13a84599edc67b9246f53d2333f1189cbac1fc391ffd6b2eef1e5d7626227`
    — and the commit d07a260 repaired the chrome.  The kernel of
    v0.60 carries the approval queue of i223 but not the visitor
    window of i230: the `KERNEL.sha' of v0.60 names b80e4a0, and
    `git merge-base --is-ancestor a14b617 b80e4a0` answers 1 while the
    same question over aeb07d6 of v0.61 answers 0 — the phone meets a
    question that takes the screen until it takes v0.61.  (The
    tool-bar remainder of item 17 is answered by v0.58 of yeah-mobile,
    whose changelog names the button that carries the waiting
    question; the reconciliation of the two texts rides with the road
    below.)  The permission kernel holds no ledger of the standing
    grants and no revoke: `yeah-perm-rules-list' answers and nothing
    removes, so the answer `session' for Bash stays until the process
    dies.  The approval view prints the action, the resource, the
    arguments and the diff, where the owner asked for one line, a
    picker of the queue and a blink of the waiting count.  The
    network tools of the phone are broken by the build: ssh, scp and
    ssh-keygen answer x86-64 ELF because the openssh build passes no
    cross compiler, curl links a libcurl the APK does not carry, and
    git is built NO_CURL, so no remote-https exists (`file` over the
    tools of the yeah-mobile checkout, 2026-12-24).  The payload is a
    copy with no `.git` (the owner's report of the phone,
    2026-12-24), while the owner wants the sources of the release
    wired to github.com/11111000000/yeah-mobile and pulled by git.
    The owner also instructed the two evaluation roads: Emacs Lisp in
    the living Emacs behind one explicit, revocable grant, and Emacs
    Lisp in a child process always available; the standing decision of
    §17.2 rides with the wave that implements the living road.  The
    order of the waves is §18 T4.
    Two reports of the walk that followed: the owner's verdict on the
    pills of v0.61 is that the plain icons were fine and the change
    was not wanted (the report of 2026-12-24, with the screenshot of
    the phone) — the wave of the tool bar returns the plain icons and
    rewrites the check that enforces the pills.  And the owner
    reported that the answer `a' for Bash still asked again on the
    phone, while the kernel road is green: the batch check of
    2026-12-24 wrote the rule through the same answerer and the next
    call — with another command — answered itself ("the standing
    rules allow bash on shell"), and the first diagnosis blamed the
    environment of the phone (the path of the rules file or its
    state).  The revision of 2026-12-24 withdrew that diagnosis: the
    defect lived in the kernel — the key of a grant was the text of
    the command, so the rule the phone wrote for one command never
    covered the next — and the key is now the name of the thing the
    action acts on; a rule that cannot be written answers once and
    says so in the journal instead of a minibuffer message.  The
    repair rides with the grant waves (the ledger i231 and the
    revision i241 of this branch).
    Three more reports of the walk (2026-12-24 17:43 UTC): the answer
    buttons of a choice form stand one under another on one background
    and read as one block — the person asks for a visible distance
    between the buttons and a border that survives the wrap of a row
    (the port draws `:box' displaced, so the border must not rest on
    it); the «настроить модель» button of the splash stands larger
    than its neighbours and keeps standing out after the model is
    configured; and the line that says the keys are not configured
    keeps showing after they are — the splash knows the state
    (`yeah-splash--key-present-p'), the line does not follow it.  The
    waves of the phone carry the three.

19. **The benchmark: what the comparison of 2026-12-25 leaves open.**
    The first comparison on `parity-set-v4` is published (three runs,
    Yeah 81 of 81 against `pi` 81 of 81, `docs/LIVE-EVIDENCE.md`, the last
     section) and the page of the benchmark draws it (wave i249).  Six
     things stayed open on 2026-12-25.  (a) The floors of parity were declared for
     `parity-set-v3` and were not renewed for the twenty-seven tasks of
     `parity-set-v4`: the page draws no verdict until the owner decides
     (§17.2).  (b) Both sides sit at the ceiling of the set on
     glm-5.3-flash; a set that discriminates between the harnesses at this
     model is not built.  (c) Repaired on 2026-12-26 (0db9223):
     `CHANGELOG.md` is in the tree, and the notes of v0.19.0 to v0.23.0
     ride in it; `AGENTS.md` says it changes in the release commit.
     Until then no `CHANGELOG.md` was in the tree and the notes of a
     release lived in the message of its tag; the contradiction was
     reported here and not resolved.  (d) The claim
     `the-four-page-site-is-one-frame` is bound to an ADR whose digest
    changed on 2026-12-13; it is amended in place to five pages and stays
    dormant until the owner runs `mathc review-source`.  (e) The File menu
    of the journal, the comparison and the mobile page does not open the
    mobile page; only the main page and the benchmark do.  (f) `pi` times
    its messages and not its tools: the page shows the tools of a step as
    the gap between two answers and says so.

20. **The walk of the screens never walked its service.**  Repaired on
    2026-12-26 by wave i268.  The ten service cases of the claim
    `every-screen-opens' answered blocked on every fresh run -- the
    probe of the socket ran before the walk made its runtime
    directory -- and behind the block sat three defects more: the
    wizard left its service init in the session of the walk, the
    context of the service expected a screen the reset had closed,
    and a cancel with nothing in flight left the status line of a
    service screen on `cancelling' for good.  The walk now answers 87
    passed, 0 failed, 0 blocked.  Command:
    `./scripts/dev check tests/checks/check-every-screen-opens.el`.
    What stays open: the road a person really takes -- the wizard,
    then yeah -- is not walked, because the walk carries no gptel.

21. **The service-UI test races the debounce.**  Repaired on
    2026-12-29 by waves i284 and i285.  Measured 2026-12-29
    13:30 UTC on the tree of the v0.20.0 release preparation:
    `./scripts/dev ert tests/unit/*.el` answered 1128/1129 —
    `yeah-service-ui-starts-clean-and-names-a-missing-model`
    (tests/unit/test-yeah-service-ui-journal.el:56) read an empty
    buffer where the journal owes «has no model».  The test lets the
    debounce timer run with one `(accept-process-output nil 0.2)`;
    `accept-process-output' returns early when any process speaks,
    and under the load of the full suite a neighbour's output stole
    the window.  The same file alone answers 2/2 (13:30:56), and the
    method copy answered 1129/1129 at 13:27 (`gate-fast` of the i273
    merge).  The repair waits for the consequence (the buffer names
    the missing model) within a 2.0 s bound, not one fixed slice of
    time; the full suite answers 1129/1129 on the repaired tree
    (13:39:14).  The first repair misplaced `accept-process-output'
    as a member of the while's condition: its nil timeout ended the
    loop, and the full suite still reddened (13:42:50, the test
    failing in 0.106 s).  i285 made it the while's body; the control
    now fails at the 2.1 s deadline (the wait is real), and three
    full-suite runs answer 1129/1129 (13:47–13:49).

22. **The kernel stamp does not name the Emacs it runs on.** The
    kernel entry of `yeah-events.el` carries `:digest :source`
    (required) and `:version :commit :files :client` (optional) — no
    `:emacs-version`; `yeah-acp--kernel-stamp-ensure`
    (`yeah-acp.el:140`) computes no version. The self-session of
    2026-12-29 (`session-3-c0617c`) confabulated «Emacs 30.0.5» while
    the service runs 30.2 (`readlink /proc/4779/exe`, 2026-12-29):
    the journal had no version to read, and the model guessed. The
    live version is available (`yeah-debrief.el:273`,
    `yeah-debug.el:465`) but unstamped. The wave: the optional field,
    the stamp writes `emacs-version`, a control that bites. The
    reading is `docs/archive/SELF-KNOWLEDGE-VERIFICATION-2026-12-29.md`.

23. **The self-discipline names the stamp but not the unknown-rule.**
    `yeah-discipline-self-template` (`yeah-disciplines.el:221`) says
    «Your body is stamped in the journal… say which one», but it does
    not say that a body fact absent from the stamp or a tool result
    is unknown rather than guessed, and it does not name
    `debrief_text` as the instrument of the live version. The same
    self-session paid for the gap with the confabulation of item 22.
    The wave enhances the template and checks the built prompt
    carries the rule.

24. **The skill body travels without a frame.** `yeah-skill-load`
    (`yeah-skill.el:270`) returns the instruction text of a skill
    with no line naming it as instructions rather than facts about
    the session or the environment. The self-session of 2026-12-29
    loaded humanize-writer (47210 bytes of payload, journal id 118)
    and mixed its text with an imagined «claude-opus-4-8 catalog»
    (reasoning ids 14, 46, 58; the string is absent from the repo and
    the skill file). The wave prepends the framing line; the control
    strips it and reddens the check. The prompt's own origin stays
    unproven — the full system prompt is not journaled.

25. **The transport's served model is not attested.** `session-model`
    records the client's choice (`yeah-acp.el:2267`), and the prompt
    line is built from the same state (`:979`) — but neither `usage`
    (input/output/cached only) nor `request-started` (turn_id only)
    names the model the transport really answered with; the
    vocabulary has `model-fallback`, yet a fallback leaves no
    per-request trace. The self-session of 2026-12-29 closed «кто я»
    too confidently: «я qwen4-max» is a fact about configuration, not
    about the weights. The wave: the usage writer
    (`yeah-turn.el:4042`) stamps the served model, the schema gains
    the optional field, a fallback run journals served ≠ configured,
    and the control bites. Sequenced after item 22 (both touch the
    schema). The reading is
    `docs/archive/SELF-KNOWLEDGE-VERIFICATION-2026-12-29.md` §7.

26. **The journal measurement road has a gap the verifier fell into.**
    `journal-query` offers `runs` (per-turn requests/input/output,
    `yeah-journal-query.el:211`) but no per-turn tool distribution and
    no turn filter on `count`/`records`. The verification turn of
    2026-12-29 grepped the raw JSONL by a bare turn-id prefix its own
    commands contained (bash ids 412/430), self-matched, and its
    clean full-field filter (id 467) was refused by the output budget
    (tool-end 468) — the decisive check died last. The wave: turn
    scoping on count/records and tool counts in the runs entry; the
    discipline side rides item 23 (decisive-cheap-first, and the
    self-contamination rule for measuring one's own session).  Wave
    i322 (2026-12-31) landed the reading side: the `timeline` mode
    answers one line per record — id, type, tool, the length of the
    payload, the flags — and no payload; the `records` mode cuts every
    record at 160 characters with the real length stated (`:full t`
    answers it whole); the anchor is a record id (`:direction`
    around/before/after, the anchor counts in the limit) instead of
    offset arithmetic; and `count` with `:by tools` answers the tool
    distribution of a turn or of the whole journal. The turn scoping
    itself had landed with wave i292.

27. **The delegation path's caught rough edges.**  The live run of
    2026-12-29 14:32 UTC (qwen3.8-flash, wave i293) completed, but its
    journals carried errors the flight recorder caught: an intermittent
    `file-already-exists' on the sessions directory during concurrent
    child spawns (the parent journal, id 15; also seen in offline
    async-parent probes), `void-variable' jka-compr-shell /
    jka-compr-dd-program in child sub-1 (ids 42–44), and a `read' of a
    directory answered `Not a regular file' in sub-2.  None broke the
    run — the assertions held — but the race is a real defect of the
    concurrent spawn path.  It is intermittent: five offline probes and
    the second live run did not reproduce it, and `make-directory' with
    parents t is exist-ok, so the culprit is not yet pinned (no biting
    control yet).  The wave: catch the signal with a backtrace in a
    faithful concurrent-spawn probe, pin the caller, fix it with a
    control; the jka-compr void-variable and the directory-read refusal
    ride the same reading.

28. **The exit is the one budget that can refuse the end.**  Part A
    (defect 1, the root) repaired on 2026-12-29 by wave i296: the
    output budget exempts the exit batch unconditionally, as the
    budgets of the calls and of the ceiling do; part B (defects 2–4)
    stays open.  The live run of 2026-12-29 14:38–14:46 UTC (session-3-c0617c, turn
    `input-ebc54c2c…`) delivered one answer **three times** and still
    ended `failed`. The code confirms four defects in `lib/yeah-turn.el`:
    (1) `yeah-turn--output-budget-spent-p` (:1746) measures an exit
    batch against the *full* `max-output`, so once the delivery itself
    pushes settled past the cap (36671 of 32768) `finish`/`handoff` are
    refused — while the calls budget (:1703) and the session ceiling
    (:2102) exempt the exit unconditionally, and the docstring of
    `batch-carries-exit-p` (:2227) promises the output does not stand in
    the way of the end; (2) `output-report-text` (:1869) always says
    «write the answer as the text of your message» even when
    `delivered-text-p` (:2236) is already true → a duplicate answer;
    (3) the answer road classes a substantive delivered answer of a
    supervised tool-using run as premature (`answer-text` :3858) and
    nudges «not another report» (`nudge-result-text` :4346) → a re-ask
    and a third answer, while `finish-assisted` (:3709) fires only after
    the nudges are spent, which the budget refusal (`end-on-report`)
    pre-empts; (4) `end-on-report` (:1892) fails the run without checking
    `delivered-text-p` first, and `thinking-bottom-p` (:2613) is blocked
    when text is delivered, so a run with words but no exit has no
    rescue → a false `failed`. The repair is two sequential waves (both
    touch `yeah-turn.el`): **A** — the output budget exempts the exit
    batch exactly as the calls budget and the session ceiling do, the
    root that closes the incident after answer #1; **B** — the demand
    and the verdict stop fighting a delivered answer (ask only the exit
    when text is delivered, the answer road does not class it premature,
    `end-on-report` completes assisted on delivered words). Each with a
    control that bites. The full reading is
    `docs/archive/EXIT-DELIVERY-REPAIR-PLAN-2026-12-29.md`; it folds into
    item 1 (the delivery-health watch, re-measured after A+B) and item 15
    (the handoff refused at a spent budget, retry landed beside A).

29. **The xwidgets build is in; its legal product use is not designed
    yet.**  The owner made xwidgets mandatory in our desktop build on
    2026-12-29.  Wave i305 pins Emacs 31.1 with xwidgets from a second
    nixpkgs input and keeps the rest of the toolchain stable; the obsolete
    `if-let`/`when-let` forms are migrated so the byte-compilation is
    clean on the 29.4, 31.1 and 32.0.50 stands.  The claim
    `default-emacs-carries-xwidgets` runs
    `tests/checks/check-default-emacs-carries-xwidgets.sh` under the
    default shell: a real GUI WebKit page changes its title through
    `xwidget-webkit-execute-script` under Xvfb (green, 3.5 s warm,
    2026-12-29; the cold run took 39.1 s).  The runtime remains loadable
    without xwidget-internal and the explicit `emacs30` command keeps the
    30.2 compatibility check on Emacs 30.2.  What stays open is the
    product design: which authorised UI surfaces (embedded help, legal
    login, an owned web UI)
    use the carrier, and how their session data is isolated.  Web-chat
    automation remains outside the public catalog and outside the
    assumed product; Android WebView is a separate yeah-mobile question.

30. **The long task does not reliably reach a terminal state.**  The live
    session of 2026-12-30 (“Stop images opening in external program”,
    `session-2-f9a4a8`) took 14 turns, 7 handoffs, 3 finishes, 2 service
    kills and 1 `unfinished`; a duplicate session
    (`session-2-c55bf7`) ran in parallel on the same worktree.  The code
    confirms the eight findings of the reliability reading: handoff is
    validated twice and differently (`yeah-handoff-tool` compacts the
    state, `yeah-turn--settle-handoff` writes the raw arguments, and
    `yeah-events--check-handoff` fails on the over-limit field); there is
    no task lease; a service stop kills a live turn after 2 s; the 32k
    output budget is spent before the first edit on a research-heavy
    task; tool errors are opaque; quota exhaustion is retried in a loop;
    the answer can live in reasoning while the UI waits for a message;
    and no gate measures the whole road.  The plan, the eight workstreams
    and the parallel subagent/discriminator protocol are
    `docs/AGENT-RELIABILITY-PLAN.md`.  Open: all eight findings; the
    technical `openwith` fix itself is already merged (`59e53db`).
    Landed (wave i323): the handoff checkpoint of the output budget
    rides at the settle that crosses 65 percent of the budget, strictly
    before the refusal of the spent budget, so a dying run leaves its
    state on disk.
    Landed (wave i338): at the spent budget the kernel refreshes that
    checkpoint with the last words of the run and settles the handoff
    itself from it -- the calls of the crossing batch are journaled as
    not executed, and the demand road of the spent budget stands only
    when the checkpoints are off.

31. **The delivery ladder reads a form of arguments the wire never
    sends, and a remark counts as the answer.**  Read 2026-12-31 on the
    tree of `354ec9c` from the Yeah Mobile session `session-2-63b4a3`
    (`deepseek-chat`): its first turn ended `completed` with two remarks
    of 82 and 109 characters on the wire and its answer, 261
    characters, in the summary of `finish`.  The code confirms two
    independent causes.  (1) gptel hands every call as `(TOOL ARGS CB)`
    with ARGS a plist (`gptel-request.el:837–848`, `:1964`), the
    transport forwards it (`lib/yeah-gptel.el:973–975`), and
    `yeah-turn--summary-of-batch`, `yeah-turn--finish-answer-of-batch`
    and `yeah-turn--bash-command` read a positional list
    (`lib/yeah-turn.el:2913–2939`, `:1563–1573`).  The project's own
    checks answer it: with the fixture rewritten to
    `(list :summary summary)`, `./scripts/dev check` on copies of
    `check-a-substantial-summary-finish-delivers-the-message.el` and
    `check-a-finish-in-a-batch-without-a-message-is-refused.el` answers
    exit 1 («the summary never reached the message channel», «the batch
    slid through the guard»); with the fixture of the tree, exit 0
    (2026-12-31, Emacs 30.2, outside `mathc run`).  The live journals of
    this host (1,881 files) hold no `from-summary` record
    (`grep -l '"from-summary":true' ~/.local/share/yeah/projects/*/sessions/*.jsonl | wc -l`
    = 0), and 49 finishes since wave i110 carry a summary of 512+
    characters with no message of the model, 47 of them delivered from
    thinking instead.  (2) Any `assistant-message` of 32 characters
    without `:progress` makes `yeah-turn--delivered-text-p` true
    (`lib/yeah-turn.el:2428`), and the text before a tool call is
    journaled as such a message (`:3004–3012`); nine guards ask the
    predicate.  The wire keeps a second copy of it without the filter of
    the run (`lib/yeah-acp.el:1358–1372`).  Beside these: `write`
    returns no version of the file it wrote (`lib/yeah-edit.el:483–489`;
    `edit` does, `:235`), and `journal-query` answers «0 records of type
    :» to an empty `:type` (`lib/yeah-journal-query.el:430–434`).  The
    near-term work — one entry for the arguments, one definition of the
    answer, the tools that return what the next call needs — and the
    long-range questions marked for analysis are
    `docs/AGENT-EFFICIENCY-PLAN.md`; the reading is
    `docs/archive/DELIVERY-EFFICIENCY-READING-2026-12-31.md`.  N1 of
    the plan is the prerequisite of W7 and W8 of the reliability road
    (§18 T5).  Delivered 2026-12-31 by wave i317 (cause 1): the one
    entry — `yeah-turn--normalize-call-args` converts plist,
    positional list or string once at `yeah-turn--take-calls`, the
    three late conversions and the private string parse of
    `yeah-turn--bash-command` are gone; the two delivery checks run
    their fixture in both shapes through one helper and each still
    bites under its own inverted control (the entry conversion — resp.
    the promotion call — sed-reverted, both answer exit 1; the old
    summary check could not, its scenario pushed failures onto its
    parameter and the caller never collected the return — fixed in the
    same wave); 12/12 ert, parens, byte-compile-all, both checks green.
    Delivered 2026-12-31 by wave i319 (cause 2): one definition of the
    answer — `yeah-turn--delivered-words-of-run` reads the words of the
    run by its run id, `yeah-turn--delivered-text-p` and
    `yeah-turn--last-delivered-text` read it, the wire's copy
    (`yeah-acp--delivered-words-p`) is deleted and the finish clause
    asks the same reader with the run id of the finish record; the
    promotion gains the second arm — a summary longer than the longest
    payload the run delivered is the answer (the remarks on the road
    are not).  Both controls bite: the arm sed-removed, the new check
    answers exit 1 («the summary never reached the message channel»);
    the run-id filter sed-replaced by `t`, the wire unit test of the
    later run goes red; the tree is restored byte-identical in both.
    61/61 ert, parens, byte-compile-all, three checks green.
    Delivered 2026-12-31 by wave i320 (N3): the tools return what the
    next call needs — `write` carries the version of the file it
    wrote in its metadata and in its text (`lib/yeah-edit.el:486`),
    `journal-query` refuses a present-but-empty `:type` by name and
    one helper (`yeah-journal-query--optional`) decides «an empty
    string is not given» for every optional string of the tool, and
    the description of `debrief_text` names both values of `detail`.
    Both controls bite: the `:version` line sed-removed, the write
    check answers exit 1 («the write answered no version»); the
    guard sed-removed, the false-empty check answers exit 1 in the
    count and the records modes; the tree is restored byte-identical
    in both.  43/43 ert, parens, byte-compile-all, both checks
    green.  N1–N3 landed (waves i317, i319, i320).  Delivered
    2026-12-31 by wave i321 (the delivery-health reread): the
    re-measurement answered — the gate reads 7 days 160 turns /
    5 assisted / 3.1%, 10 days 179 / 9 / 5.0%, 14 days 307 / 149
    delivered / 32 assisted / 10.4% (`yeah-delivery-health-share`
    and `yeah-delivery-health-verdict`, commands in
    `waves/wave-i321.json`) — and the rehearsal caught a tool
    defect of the same family as this item: `grep` in the
    directory scope answered a bare «No matches» while the files
    it never searched (the 3.6 MB log of the rehearsal) were
    named nowhere.  The landed tree names its skips: the note
    «(1 file skipped and not searched: 1 past the size bound of
    1048576 bytes (yeah-files--grep-max-file-size), 0 binary, 0
    unreadable)» rides every answer whose coverage was not whole
    (`lib/yeah-files.el:566–573`, the note built at `:126`) and
    the raw counts ride the metadata; whole coverage answers
    exactly as before.  The new test fails on an inverted shadow
    copy (the note sed-removed, `check-parens` clean) and the
    tree answers 20/20.  L9 read (nothing under `lib/` handles a
    `length` stop — the turn reads only its own bounds,
    `lib/yeah-gptel.el:696` — so a cut answer is
    indistinguishable from a complete one) and L10 read (the
    catalog, `lib/yeah-model.el:37`, declares names only; no
    reasoning field exists).  Open: W7, W8 of the reliability
    road, L1–L8 and L11–L13 of
    `docs/AGENT-EFFICIENCY-PLAN.md`.  L2 measured 2026-12-31 by wave
    i324 (docs/archive/REMARK-VS-ANSWER-STUDY-2026-12-31.md): the
    silent class 51 of 250 completed runs, 47 percent of the
    delivered runs ended mid-road; the owner chooses among the
    options A/B/C of the study's section 5.  (corrected
    2027-01-01, wave i342: the 47% counted the finish call itself
    as the last tool; without finish and handoff tool-ends the
    mid-road class is 23 of 212 delivered completed runs (~11%)
    on today's universe, and option A's refusal estimate is 83 of
    272).

32. **The gate before a merge is stated three ways.**  `AGENTS.md`
    (e5b2c14, 2026-12-29) runs `./scripts/dev gate-fast` once per branch
    at merge readiness and `./scripts/dev map` for the record;
    `docs/PLAN.md` §17.2 (1697690, the decision of the owner of
    2026-12-29) makes the per-merge gate the short loop and reserves
    gate-fast, the map and the full gate for the release;
    `docs/AGENT-RELIABILITY-PLAN.md` §5 (0855291, 2026-12-30) runs
    gate-fast and the map at each merge.  Reported 2026-12-31 before
    merging a diff of documents alone; not resolved by an agent.

### 17.2 The decisions of the owner

None of these may be decided by an agent.  Each of them is recorded with
`mathc record` when a person decides it, and not by an edit of the code.
The full decision record with its evidence is
`docs/archive/plan-2026-12-21.md` §17.2.

Open today:

- the second harness of the comparison, if it is not `pi`;
- the placement of the frame server for the pixel check;
- the minimum versions of Emacs and gptel, and the cycle of the releases;
- the policy of the unattended command and of the network;
- whether a restricted evaluation deserves a design of its own process at
  all (the sandbox wave waits on the review of its analysis);
- the access of the service to the personal buffers of the person;
- the channels of the distribution and the signing of the packages;
- the compatibility with Apache-2.0 of every optional integration;
- the road of a provider that stalls often: route the next run of that
  model away, warn, or keep only counting (the journal names the stall
  since wave i35);
- the measured bound of silence of `glm-5.3-flash` and of every cheap
  model the tests run on (today it is the default 240 seconds by the
  absence of an entry);
- the answer of a replay: the words and the summary of `finish` both
  travel — whether to fold the verdict into the answer or drop the words
  is a change of what a client sees twice;
- the tightening of the refusal block of wave i108: the count of the
  refusal rounds (one per run, wave i122) is the material of the decision;
- the verdict of a research-only run that never changes a file: a run
  that was never measured, or a failure of the agent;
- whether `docs/archive/WEB-UI-PLAN.md` is adopted into waves;
- deferred by the owner (design work, not a wave): the redraw of
  `site/assets/og.png`; the stability of `paseo logs` after a restart of
  the daemon (the recommendation 4 of the transport incident of
  2026-12-14).
- the map under parallel workers: `MATHC_WORKERS=1` in the rituals of
  this host, or the isolation of the copies in mathc — the flap is
  measured (three refuted runs of 2026-12-19; on 2026-12-21 the map
  answered unknown, then green, then unknown three times on the same
  claims), the mechanism is not (§17.1 item 11).

The decisions already taken, in one paragraph each, so that nobody has to
excavate them from the archive to know they exist:

- 2026-12-29 (the delegation run): the owner named qwen3.8-flash for
  `tests/live/live-two-children.el` while the GLM quota is exhausted
  (zai: insufficient balance; zai_3: weekly limit, reset 2026-12-30
  21:54 UTC).  The standing rule reserves live test runs to the cheap
  GLM model; this is the owner's named exception for this run, not a
  change of the rule.  The owner also chose the in-process path (A) for
  the live delegation gap over finishing the process-road spike (B).

- 2026-12-29 (later): the owner simplified the development procedure
  and named the self-agent the implementer. Each detail of the open
  work is developed in a separate session of the Yeah agent itself
  (the Y-combinator road: Yeah develops Yeah), in its own git
  worktree, committed and merged into `main` under a shared merge
  lock. The per-merge gate is the short loop — `parens`, the affected
  unit file, the byte-compilation, and the wave's own check with a
  control shown to bite; the full math-coding methodology (gate-fast,
  the map, the full gate) is reserved for the release of a version,
  not spent per merge. The wave and its biting control stay
  mandatory: a check that cannot fail is a comment, and unknown is
  not pass. The self-development is marked for the Y-combinator
  count: the wave carries `made_by: "yeah"` (the convention of waves
  i122/i123) and its note carries the journal-query metrics of the
  session that made it — requests, nudges, the bash share — so the
  fixed point is measured, not asserted. The release ritual keeps the
  long checks before the tag (the decision of 2026-12-24).

- 2026-12-29: the provider carries a fourth default account, Qwen Token
  Plan (`qwen`), beside the three GLM accounts of Z.ai — the owner
  approved the merge-and-release plan that names wave i273.  The
  decision of 2026-12-09 (three GLM accounts) is extended, not replaced;
  the default account stays `zai_3`, and every live test run stays on
  the cheap `glm-5.3-flash`.

- 2026-12-26: the claim budget rises from 80 to 100 (the owner's
  decision, spec.json `claim_budget`).  The waves i251-i266 outgrew the
  old budget and the map answered unknown on the count; the freeze
  question of the release preparation is closed by the raise, and the
  budget line stays the ritual that prices the growth of the
  specification.

- 2026-11-16: the order of the waves 41–44 (the deterministic verifier of
  the bridge, the process of the server, the surface of ACP for an
  orchestrator, the parallel children of a live turn) — all four closed.
- 2026-12-05: a run that the provider silenced counts against the agent;
  the road that serves the decision is an agent that recovers.
- 2026-12-07/11: the standing parity set is `parity-set-v3` (twenty-four
  tasks) and the parity rule is the one §13 of the archive states.
- 2026-12-17 (the batch over the reliability plan and the six findings):
  the reliability plan merged into the plan as history; the delivery
  reserve of the output budget is 20% with the floor of 4096 tokens; a
  supervised child that never called `finish` ends as a failed child; a
  run whose model answered with an empty message is a run that was never
  measured, not a failure; every `session/update` carries the wall clock;
  an oversized handoff state is compacted by the kernel into a pointer to
  the file the kernel wrote; the per-agent client id rides the kernel
  record (the plugin pass-through stays open, §17.1); the release v0.14.3
  was authorized.

### 17.3 The order, if the owner says nothing

The order of the open waves is §18 (T4).  The decisions that §17.2 names
stay open: no wave takes them, and no agent may take them either.

## 18. The plan of the open waves

The letters S1a–S4 of the older plan closed by 2026-12-07, and the closed
narrative lives in `docs/archive/plan-history.md` (section 20).  The wave
records i1–i207 live in `waves/*.json`; the log of the closed waves that
the previous plan carried lives in
`docs/archive/plan-2026-12-21.md` §18.  This section names only what is
open; a wave that closes its work moves its letter here and its narrative
to its record in `waves/`.

**T1 - the uncovered surface of the map.**  This is a standing sequence,
not one wave.  The map names the files the claims do not touch
(`mathc next` walks them one at a time), and every wave may close a file
by giving the code it describes a claim with a control that bites.  A
file that stays uncovered is not a defect; a file whose subject changes
while its claims hold nothing about it is.

**T2 - the loop measures its own waves.**  The practice the letters left
behind: a wave that runs inside Yeah measures its share of bash calls and
its refusals through `journal-query`, and the numbers land in the note of
the wave.  A wave that runs outside Yeah carries the journal numbers of
the session it analyzed instead — the practice bows to the honest source
of the numbers.

**T3 - the decisions of the owner stay open in section 17.**  The gaps of
the ACP surface wait with §17.1, the choices wait in §17.2.  No agent
decides them silently.

**T4 - the immediate execution order.**  The owner named the mobile
road of 2026-12-24 (§17.1 item 18) the order of the next minor
version; its waves ride first, each with its check and its control,
and a check that cannot fail is a comment:

1. the ledger of the standing grants (§17.1 item 18): the retract of
   an allow rule from every carrier, the view that names the scope
   and the origin of every grant, the indicator of what the person
   gave, and the journal record of the revoke;
2. the approval view of one line (§17.1 item 18): the question names
   the action, the resource and the scope, the arguments and the
   diff answer a key of their own, the queue opens as a list the
   person picks from, and the waiting count blinks on a timer that
   lives only while a question waits; the answer buttons keep a
   visible boundary between neighbours — a line of the background of
   the buffer and a border that survives the wrap of a row;
3. the evaluation in the living Emacs behind one explicit grant
   (§17.1 item 18): the wildcards and the auto profile do not open
   it, the plan profile denies it, the grant lives in the ledger and
   dies by one tap, and the wave records the decision of the owner
   before the code;
4. the evaluation in a child Emacs (§17.1 item 18): make-process, the
   timeout of a check, the structured result, the analysis of the
   boundary riding with the wave and the review of the owner before
   the merge;
5. the tools of the phone, in the yeah-mobile repository (§17.1 item
   18): the openssh cross-compile, the static curl with the CA path
   of the real payload, the git with remote-https, and the ssh-keygen
   that works;
6. the sources in the release, in the yeah-mobile repository (§17.1
   item 18): the APK carries the tree as a shallow checkout with
   origin on github.com/11111000000/yeah-mobile, and the update of
   the payload pulls;
7. the tool bar of the phone, in the yeah-mobile repository: it
   reads the kernel's count and raise roads, blinks while a question
   waits, and carries the state of the eval grant; the icons return
   to the plain stage of the owner's verdict of 2026-12-24, and the
   check of the pills is rewritten with them; the splash answers the
   same walk — the «настроить модель» button no longer stands above
   its neighbours once the model is configured, and the line of the
   missing key stops showing once the key is set;
8. the guide of the contributor: the phone's own configuration, the
   edit of the payload, the clone of the kernel, the SSH key born on
   the phone, and the PR to the parent;
9. the release v0.62 of yeah-mobile. (Reconciled 2026-12-29: yeah-mobile
   shipped v0.70 on 2026-12-29 — the signing key rotated, so v0.70 is a
   fresh install — and its kernel rides the parent at i277; the v0.62
   target of this list is superseded. The debug-ladder waves i278–i280
   ride v0.71; the remaining T4 items and the keyboard roadmap stay with
   the owner. See `docs/archive/DEBUG-LOOP-DESIGN-2026-12-29.md` §10.)

**T5 - the reliability road of the long task.**  The plan is
`docs/AGENT-RELIABILITY-PLAN.md`.  The order is B (lease and lifecycle)
→ A (handoff, budget, quota, delivery) → C (tool contracts and the
reliability gate), with a read-only discriminator reviewing every branch
before the root merges it.  The first wave is allocated at implementation
start with `./scripts/dev wave-next`; the number is never picked by hand.

The reading of 2026-12-31
(`docs/archive/DELIVERY-EFFICIENCY-READING-2026-12-31.md`, §17.1 item
31) adds a prerequisite to this road: the readers of a call's arguments
parse a positional list and the transport hands a plist, so W7 and W5
would be verified once more on a fixture the wire never sends.  N1 of
`docs/AGENT-EFFICIENCY-PLAN.md` rides before W7; N2 and N3 refine W7
and W5; the long-range questions (L1–L13) are marked for analysis in
that plan.

After that road, if the owner says nothing, the waves go in this
order:

1. the live delegation child-start gap (§17.1 item 2): the children's
   turns must start against the live provider, and
   `tests/live/live-two-children.el` must answer green twice;
2. the delivery health watch (§17.1 item 1): a week of the gate's data
   after the prevention waves i187/i188; a share that stays red is the
   next prevention wave;
3. the mixed-message repair (§17.1 item 3), by the cheap candidate of
   `docs/archive/PLAN-USABLE-2026-11.md` §1.1 unless the owner chooses the
   twelfth state;
4. the ACP wire gaps (§17.1 item 4) in the order: the `cwd` of a session
   reaches the tools; the outcome of a run travels in `session/update`;
   `session/set_mode` and `session/set_model`; the `kind` of `tool_call`;
5. the packaging wave (§17.1 item 9): package headers, then the
   package-lint canary activates;
6. the product checks (§17.1 item 7): a real editor against a live
   provider, the bridge against a person's Emacs, the golden picture — as
   the owner names the placements (§17.2).

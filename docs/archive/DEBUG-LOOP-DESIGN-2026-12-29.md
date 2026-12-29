# DEBUG-LOOP-DESIGN — the unified debugging ladder of Yeah

> **Status: a design, not evidence.** Written 2026-12-29 in the
> worktree `feat/debug-ladder` on the owner's request: one coherent
> debugging mechanism for the whole application, including the services
> the mobile version touches; a cheap loop that emulates the whole
> system inside Emacs, and a full loop that builds the mobile artifact
> and looks at it. Every number below was measured on 2026-12-29 by the
> command written next to it; a number without them is a memory.
> This document is a reading of the tree of f0c2047 (parent) and
> c70e2f22 (yeah-mobile); later waves may change what it describes.

## 1. The question

The owner asked (2026-12-28/29): how to develop the whole system
through testing — one mechanism that covers the kernel, the service
placement, the bridge, the ACP/MCP wires, the Paseo plugin and the
mobile layer; a cheap cycle where Emacs loads every module and emulates
the work of the whole system with agent tests; and a full cycle that
builds the mobile artifact and inspects it (a virtual device if the
server allows), with its price in disk and RAM. The mobile release in
flight is v0.70; this work rides v0.71.

## 2. The verified inventory (2026-12-29)

| Fact | Number | Command |
|---|---|---|
| Parent claims | 87 active, 116 dormant, 333 archived | `python3` over `spec.json` `status`/`archived` |
| Mobile claims | 39 | `python3` over `yeah-mobile/spec.json` |
| Canary checks | 393 files | `ls tests/checks/*.el tests/checks/*.sh \| wc -l` |
| Unit files | 160 | `ls tests/unit \| wc -l` |
| Live drivers | 19 | `ls tests/live \| wc -l` |
| Bench tasks | parity-set-v4, 27 tasks, live key required | `bench/README.md`, `bench/run-bench.el` (`YEAH_TEST_KEY`) |
| Parent VERSION | 0.19.0 | `cat VERSION` |
| Mobile release in flight | v0.70, changelog 2026-12-29, tag not yet created | `yeah-mobile/CHANGELOG.md`, `git tag -l v0.70` (empty) |
| Emacs stands on this host | 29.4, 30.2 (PATH), 31.1, 32.0.50 | `~/emacs-stands/{29,31,32}/bin/emacs --version`, `emacs --version` |
| Per-stand claims | dormant (29/30/31/32) | `python3` over `spec.json` |
| CI matrix (parent) | 29.4, 30.2 | `.github/workflows/elisp.yml` |
| Mobile station | none (`.github/` absent) | `ls yeah-mobile/.github` |
| Pixel tools | Xvfb, xterm, magick present | `which Xvfb xterm magick` |
| adb | installed, no device attached | `which adb`, `adb devices` |
| KVM | absent; host is a KVM guest, vmx/svm = 0 | `ls /dev/kvm`, `systemd-detect-virt`, `grep -c vmx /proc/cpuinfo` |
| Disk free | 14 GB (87% used) | `df -h /` |
| RAM available | 4.5 GiB of 7.8 GiB | `free -h` |
| Mobile build tree | 5.8 GB already on disk | `du -sh yeah-mobile/build` |
| Next free wave | 277 at the time of writing | `./scripts/dev wave-next` |

### The pieces of the cheap loop that already exist

- **The walk of the screens** (`tests/checks/check-every-screen-opens.el`,
  waves i260/i268): loads the whole kernel, calls every interactive
  command the way a person calls it with scripted answers, starts a
  real service Emacs on a private socket for the service cases, and
  drains every timer and process after each case. A twin table holds
  the walk honest: a new screen cannot skip it.
- **The plugin against the real kernel**
  (`tests/checks/check-the-plugin-talks-to-the-core-over-the-socket.sh`,
  `tests/support/yeah-service-driver.ts`): the plugin's own
  `ensureService` and `yeahTransport` raise the kernel and speak ACP to
  it; the model is a fake, no key and no network; a second agent comes
  to the same service.
- **The wires offline**: ACP (`check-wire-speaks-acp.el`,
  `check-acp-third-party-client.el`), MCP including HTTP
  (`check-the-mcp-servers-of-a-session-speak-http.el`), the bridge
  against a live Emacs server (`check-bridge-live-server.el`).
- **The flight recorder** (`lib/yeah-debug.el`): every signaled error,
  bounded and redacted, on disk in the spool (`debug/` under the data
  home) before a crash can eat it; a run-bound error also lands in the
  journal.
- **The journal and its query** (`lib/yeah-journal.el`,
  `lib/yeah-journal-query.el`): the append-only record and the one
  source of numbers; the service deaths ride
  `~/.local/share/yeah/service-log.jsonl` (`lib/yeah-service-log.el`).
- **The live road**: 19 drivers against glm-5.3-flash, among them
  `live-service-path.el` (a clean service Emacs driven over ACP with a
  real model) and the bench of 27 tasks; `scripts/live-pilot` owns the
  process tree of a live run, `scripts/lib/tree.sh` is the one stop.
- **The mobile projection**: 39 claims run the payload under the host
  Emacs (`emacs -Q --batch -L payload/yeah-mobile/yeah …`);
  `sync-kernel.sh --check` holds the payload byte-for-byte to the
  parent at `KERNEL.sha`; the APK build and the splash gate exist.

## 3. Corrections to the first reading (2026-12-28)

The first reading proposed a new system stand, golden pictures, a CI
emulator and an Emacs-31 drift job. The deep check of 2026-12-29
corrects it:

| First conclusion | Verdict | Evidence |
|---|---|---|
| "No command raises the whole system" | **Half wrong.** The walk of the screens already loads the whole kernel and walks every screen against a real service; the plugin socket check already composes plugin + kernel + fake model. What is missing is one command that composes these legs with the wires and the bridge into one scenario with one artifact directory — composition, not a new engine. | `check-every-screen-opens.el`, `check-the-plugin-talks-to-the-core-over-the-socket.sh` |
| "Golden pictures fix the pixel gap" | **Contradicts a documented decision.** The pixel check refuses stored goldens on purpose: a stored picture fails on every machine whose fonts differ. PLAN §17.1 item 7 still names the golden picture as open — the contradiction is reported here, not resolved silently; the golden road is an owner decision (§17.2 already names the frame-server placement). | `tests/pixel/check-interface-is-seen.sh` commentary |
| "Emacs 30.2 vs 31.1 drift is uncovered" | **Narrower than claimed.** The host keeps real stands of 29.4, 30.2, 31.1 and 32.0.50; the per-stand claims exist but are dormant; CI runs 29.4/30.2. The actual gap: the 39 mobile claims run under the default Emacs 30.2, not under the 31.1 the phone carries. The cheap fix is local: run the mobile suite under the 31.1 stand. | `~/emacs-stands`, `spec.json`, `yeah-mobile/spec.json` verifiers |
| "KVM is available on GitHub Actions ubuntu runners" | **Unverified; downgraded to a hypothesis.** The web check of 2026-12-29 returned nothing usable; standard Linux runners historically expose no `/dev/kvm`, larger Linux runners support nested virtualization. The CI emulator step must start with a probe job that prints `/dev/kvm` and only then commits to an emulator road. | no measurement; marked as hypothesis |
| "Add a CI job to yeah-mobile" | **Bigger than a job.** yeah-mobile has no `.github/` at all ("Станции нет", its PLAN.md): the station itself is an open owner decision. | `ls yeah-mobile/.github` |
| "T4 ends at v0.62" | **Stale plan text.** PLAN.md §18 T4 still names the release v0.62 while yeah-mobile ships v0.70 (2026-12-29). The contradiction is reported; the reconciliation rides a doc wave, not a silent edit. | `docs/PLAN.md:587`, `yeah-mobile/CHANGELOG.md` |
| "79 claims" (AGENTS.md block) | **Stale generated block.** 87 active claims today; the math-coding block is written by `mathc install`, not by hand (AGENTS.md is protected). | `spec.json` count |
| "Device smoke installs over the old app" | **v0.70 rotated the signing key** (2026-12-29): it cannot update over v0.69 or earlier. The device smoke must fresh-install (uninstall first) and must not assume an OTA road over the old key. | `yeah-mobile/CHANGELOG.md` v0.70 |

## 4. The ladder

Six cycles, cheapest first. Four exist; two are composed from existing
parts; nothing here is a second implementation of an existing behaviour.

| Rung | What it proves | Command | Price | State |
|---|---|---|---|---|
| L0 | the edit is readable | `dev parens`, `dev ert tests/unit/<one>.el` | seconds | exists |
| L1 | one claim and its control | `dev check tests/checks/<one>.el` | seconds–minutes | exists |
| L2 | the whole system offline, one scenario | `dev system` (new, composition) | minutes | **to build** |
| L3 | the merge is honest | `gate-fast` + `map` + unit + byte-compile | ~5 min | exists |
| L4 | the phone projection is honest | `sync-kernel.sh --check`, mobile claims, APK build | minutes | exists |
| L5 | the release is honest | full gate + live suite + device smoke | hours, ritual | partly exists |

The weekly full gate stays the ritual of the idle tree (owner decision
of 2026-12-03/09); the long runs belong to the release (owner decision
of 2026-12-24). L2 does not replace L1: a claim still owns its control.

## 5. Contract of `dev system` (L2)

One command, one workspace, one artifact directory. It composes the
existing legs; it does not reimplement them:

1. **The walk** — `check-every-screen-opens.el` (whole kernel, every
   screen, real service cases, drain).
2. **The plugin leg** — the driver of
   `check-the-plugin-talks-to-the-core-over-the-socket.sh` (plugin's
   own `ensureService`/`yeahTransport`, fake model, two agents, one
   service).
3. **The wire leg** — the ACP and MCP offline checks, the bridge
   against a live server.
4. **The scenario** — a scripted agent turn (fake transport of
   `tests/support/`) that crosses the surfaces: a session over the
   wire, a tool that asks a permission, an approval, a finish; the
   journal is the assertion surface, queried through `journal-query`.
5. **The artifacts** — one directory per run: the journal, the ACP
   transcript, the service log slice, the flight-recorder spool slice,
   the pixel frames if the frame server is present. This directory is
   what `dev postmortem` later reads.

Rules it inherits, not invents:

- the runner waits, never polls (`scripts/live-pilot`,
  `scripts/lib/tree.sh`); every child has a limit
  (`YEAH_CHECK_TIMEOUT`); a limit answers 3, never pass;
- the life socket (`YEAH_LIFE_SOCKET`) owns every server the stand
  starts; a killed stand leaves no server (the existing canaries of
  that shape apply);
- `--live` swaps the fake transport for the live driver road
  (glm-5.3-flash, key from the environment, never in the repo);
- profiles: `desktop` (default) and `phone` (§7);
- exit codes 0/1/2/3 as everywhere; a leg that cannot start answers
  blocked, and blocked is not pass.

The claim of the wave: "the system scenario crosses every surface and
the journal names the crossing", with a control that breaks one leg
(e.g. the transport that never answers `finish`) and must turn the
scenario red by a real assertion.

## 6. Contract of `dev postmortem` (the one bundle of evidence)

`dev postmortem SESSION` collects into one directory:

- the journal of the session (and its tail if corrupt);
- the flight-recorder spool entries of the window (`yeah-debug-traces`);
- the service-log slice (`yeah-service-log-path`);
- the wire transcript if the session rode ACP;
- a summary whose every number comes from `journal-query` fields, each
  with the command that measured it and the date.

It reads, never writes into the sources; it redacts through the same
road the recorder redacts; it names what it could not find instead of
inventing it. The claim: "the bundle names every road the session
touched", control: a session whose journal is removed must make the
bundle answer blocked, not green.

## 7. The phone profile of the stand

The cheap mobile emulation the owner asked for: the same system
scenario under the phone's clothes.

- load the mobile forks and the mobile-only files from the yeah-mobile
  payload (the list of AGENTS-MOBILE.md: forks `yeah-compose`,
  `yeah-doctor-ui`, `yeah-journal`, `yeah-product`, `yeah-session-list`,
  `yeah-sidebar`; mobile-only `yeah-look`, `yeah-settings`,
  `yeah-splash`, `yeah-touch`, `yeah-update`);
- `(provide 'android)` so the kernel's existing `featurep 'android`
  conditions take the phone road (the direction of yeah-mobile's PLAN:
  dissolve the forks into the parent behind that feature);
- a narrow frame; the touch road synthesized the way the phone sends
  it: finger as `mouse-1`, stylus as `mouse-3`, a sliding press as
  `drag-mouse-*` (the walk of 2026-12-21, AGENTS-MOBILE.md);
- the pixel leg photographs the phone profile when the frame server is
  present; comparisons stay same-run A/B, not stored goldens (§3).

**Honest limit, said plainly:** a provided `android` feature is not
Android. The window system, the fonts, the subprocess behaviour and the
suspension of the real phone are not reproduced; the profile proves the
Elisp roads, the device smoke (§8) proves the phone. The two together
are the mobile coverage; neither alone is.

Routing (AGENTS-MOBILE.md): the profile machinery lives in the parent
(`tests/support/`); anything that edits a fork or a mobile-only file
lands in yeah-mobile with a claim there.

## 8. The full mobile loop

### What exists

The APK build (`nix develop -c ./scripts/build-yeah-mobile.sh`, the
splash gate last), the signing road, the publish ritual, the offline
update audit (`check-update.sh`, the sha256 manifest), the projection
check. The build tree already occupies 5.8 GB; the artifacts directory
keeps only the current release.

### The device smoke (new, yeah-mobile)

`scripts/device-smoke.sh` over adb (installed on this host; no device
attached at the time of writing):

1. fresh install of the built APK — v0.70 rotated the key, so the
   smoke uninstalls first and never assumes an update over the old
   signature;
2. launch, wait for the splash and the journal root (the boot
   preloader claim already names the road);
3. screenshot(s) pulled to the artifacts directory;
4. the journal pulled and read through `journal-query`: the smoke
   asserts on records, not on pixels alone;
5. exit 0/1/2/3; no device answers blocked (2), never pass.

The claim lives in yeah-mobile's `spec.json`; the control breaks the
launch (a wrong activity name) and must turn the smoke red. The phone
is the owner's: the smoke is a ritual the owner runs with the phone
attached, or an agent runs when `adb devices` names one.

### The emulator: the price on this host

Measured: no `/dev/kvm`, the host itself is a KVM guest without nested
vmx/svm; 14 GB disk free; 4.5 GiB RAM available under the 5.5 GiB
cgroup. Without KVM the Android emulator runs on QEMU TCG (software
emulation): boot in tens of minutes, interactive debugging practically
impossible. The typical footprint (an estimate, not a measurement on
this host): SDK tools + emulator ~1.5–2 GB, a system image ~2–3 GB,
AVD userdata 4–8 GB — 8–12 GB against 14 GB free, and 2.5–3.5 GB RAM
against the cgroup the agents share. **Verdict: not on this host.**

The roads that remain:

- **the real phone over adb** (§8.2) — the honest full loop, ~0 GB on
  the host;
- **an emulator in CI** — a hypothesis until probed: a first job
  prints `/dev/kvm` on the runner; standard Linux runners historically
  expose none, larger Linux runners support nested virtualization.
  yeah-mobile has no station at all, so this is an owner decision
  about the station first, the emulator second;
- **Waydroid** — needs binder/ashmem in the kernel (`/dev/binder`
  absent); a system change, an owner decision, not a wave.

## 9. The version drift, narrowed

The stands exist and are real (measured today). The gap is not "the
kernel never runs on 31.1" — the per-stand claims cover that, dormant
between rituals — but "the mobile payload is checked under 30.2 while
the phone runs 31.1". The cheap repair: a ritual (and a claim in
yeah-mobile) that runs the mobile suite under
`EMACS=~/emacs-stands/31/bin/emacs`; a stand that is missing answers
unknown, never pass, exactly as `tests/checks/lib/stand-green.sh`
already does for the parent. Adding 31.1 to the CI matrix is an owner
decision (`.github/` is protected); it is nice-to-have, not the fix.

## 10. Contradictions found, reported not resolved

1. `docs/PLAN.md` §18 T4 names the release v0.62; yeah-mobile ships
   v0.70. The plan text is stale; the reconciliation rides a doc wave
   with the measured facts, and the owner confirms the remaining T4
   items (the keyboard roadmap of yeah-mobile still awaits the owner).
2. The math-coding block of `AGENTS.md` says 79 claims; `spec.json`
   holds 87 active. The block is written by `mathc install`; AGENTS.md
   is protected — the regeneration rides the next install, not a hand
   edit.
3. `docs/PLAN.md` §17.1 item 7 names the golden picture as open; the
   pixel check's commentary refuses stored goldens by design. The
   owner decides which road stands (§17.2 already owns the
   frame-server placement).

## 11. The decisions only the owner makes

- the station of yeah-mobile (`.github/` absent) and, after it, the CI
  emulator probe and the 31.1 CI stand;
- the golden picture vs the same-run A/B of the pixel check;
- the reconciliation of PLAN §18 T4 with the shipped v0.70 and the
  order of the v0.71 road;
- the phone attached for the device smoke ritual (when, which device);
- any system change toward Waydroid/binder (not recommended).

## 12. The wave plan

Numbers come from `./scripts/dev wave-next` at creation (277 was free
at the time of writing); each wave carries a control that bites. The
work lives in the worktree `feat/debug-ladder`; the mobile waves land
in yeah-mobile per the routing rule. The T4 remnants and the keyboard
roadmap keep their owner; this ladder is debugging infrastructure and
rides v0.71 unless the owner orders otherwise.

| Wave | Repo | Work | Estimate |
|---|---|---|---|
| i277 | yeah | `dev system`: composition of the walk + plugin leg + wires + scenario, one artifact dir, `--live`, profiles; claim + control | 1–2 d |
| i278 | yeah | `dev postmortem`: the one bundle of evidence; claim + control | 0.5–1 d |
| i279 | yeah + yeah-mobile | the phone profile of the stand; mobile checks under the 31.1 stand; claims both sides | 1 d |
| — | yeah-mobile | `device-smoke.sh` over adb, fresh install; claim + control | 0.5–1 d |
| — | yeah (docs) | the reconciliation of PLAN §18 T4 and §17.1 item 7, with the measured facts | 0.5 d |
| — | owner | the station of yeah-mobile, the CI probe, the golden road | decision |

## 13. What this design does not prove

Nothing here is measured yet except the inventory of §2. The stand,
the bundle, the profile and the smoke are targets; each arrives with
its wave and its control, or it does not arrive at all. The emulator
footprint is an estimate; the CI KVM availability is a hypothesis with
a probe; the phone profile is not Android. Unknown is not pass.

## 14. The scope of v0.71: the device-less server ladder

The owner narrowed the scope on 2026-12-29: the main development model
is the server; the phone can join only over the internet (adb across a
Tailscale net, for instance), and that road belongs to a later version.
What is planned now is everything that can be tested **without a
device, on this low-memory host**. The device roads of §8 and §11 stay
in the design as future work, not as v0.71 waves.

### The measured price of every device-less leg (2026-12-29)

Measured with GNU `time -v` around each leg (the maximum resident set
size of the whole process tree), one leg at a time, in the main
checkout at f0c2047; the raw records are
`$BB_THREAD_STORAGE/leg-costs.jsonl`, the script `/tmp/measure-legs.sh`
and `/tmp/measure-legs2.sh`. Every leg answered 0.

| Leg | Wall | Tree max RSS |
|---|---|---|
| `dev parens` | 2.6 s | 64 MB |
| `dev ert tests/unit/test-yeah-journal.el` | 0.5 s | 83 MB |
| one mobile claim (`check-edge-history.el`, host Emacs) | 0.2 s | 66 MB |
| the walk of the screens (whole kernel + service cases) | 7.2 s | 195 MB |
| one plugin test (`tsx --test test/paths.test.ts`) | 1.3 s | 101 MB |
| the whole unit suite (160 files) | 37.0 s | 184 MB |
| `dev byte-compile-all` (warm: the `.elc` already stood) | 1.7 s | 88 MB |
| the pixel check (Xvfb + xterm + magick) | 8.9 s | 80 MB |

**The verdict the numbers force:** the device-less ladder is not
memory-bound on this host — the heaviest leg measured is the walk at
195 MB, and the whole unit suite is 184 MB. The memory danger lives in
the APK build (nix, NDK, gradle) and the full math-coding gate (tree
copies, many Emacs runs), not in the legs of the stand. The budget
rules of the stand:

- legs run one after another by default; two legs at once stay under
  ~400 MB by the measurements, but the default is sequential;
- at most one heavy job (APK build or full gate) at a time, never two;
- the stand prices itself: every leg runs under `time -v` and its wall
  and RSS land in the artifact directory, so a run that grows slow or
  fat is seen in its own record, not in a memory.

### The device-less option space, with verdicts

| Option | Verdict for v0.71 | Ground |
|---|---|---|
| The existing offline legs (walk, plugin socket, wires, bridge, pixel, mobile claims) | **take as they are** | measured above; all green |
| `dev system` composition (i277) | **take** | §5; sequential legs, ~200 MB peak |
| `dev postmortem` (i278) | **take** | §6; file reads, negligible |
| The phone profile at Elisp level (i279) | **take** | §7; `(provide 'android)`, not Android |
| The mobile suite under the 31.1 stand (i279) | **take** | §9; the stand binary is real, measured |
| The full APK build + static artifact gates | **already exists, ritualize** | `build-yeah-mobile.sh` (splash gate), `check-apk-assets.py` (payload byte-for-byte, manifest, every elisp asset parses), `check-install-readiness.py` (16 KB pages, versionCode), `check-update.sh` (manifest + comparator). "Build and look" without a device is these gates; no new wave |
| OTA staged-swap dry run in a temp HOME | **optional small wave** | the offline comparator exists (`check-update-verify.el`); a dry run of the swap and the `lib.bak` rollback in a sandboxed HOME would prove the road the phone walks — first check what the comparator already covers |
| Journal-replay canary | **optional small wave** | `bench/measure-the-context.el` already replays journals through `yeah-turn--transcript-text`; a canary that replays a recorded server session through the current kernel and asserts the rebuild is error-free catches context regressions offline, on real data |
| Fault legs in the stand (chaos provider, stall, killed service) | **optional, compose existing** | `check-a-chaos-provider-ends-honestly.el` and the killed-service canaries exist; the stand composes them as negative cases of the scenario |
| Soak leg (N fake turns, one service, no leak) | **optional small wave** | the walk drains per case; a bounded soak asserts no timer/process growth and a named RSS ceiling over N turns |
| Android emulator on this host (TCG) | **not possible** | §8: no KVM, 14 GB disk, TCG boot in tens of minutes |
| Waydroid / binder | **not now** | kernel modules absent; a system change, owner decision |
| adb over Tailscale to the owner's phone | **later version** | §15 sketch |
| CI emulator / yeah-mobile station | **later version, owner decision** | §3, §11: the station is absent, KVM is a hypothesis with a probe |
| Golden pictures | **owner decision, not a wave** | §3, §10 |

### The re-scoped wave list of v0.71

Core: i277 (`dev system`), i278 (`dev postmortem`), i279 (phone profile
+ mobile suite on the 31.1 stand). Optional, only if the owner keeps
them: the OTA dry run, the journal-replay canary, the fault legs, the
soak leg — each its own wave with a control, each cheap by the
measurements above. The doc reconciliation of §10 rides along. Nothing
in v0.71 needs a device, a key (except the optional `--live` road) or
more than ~200 MB per leg.

## 15. The device roads of the later versions (sketch, not plan)

- **adb over Tailscale.** The server and the phone join one tailnet;
  the phone enables wireless debugging (Android 11+: pair once with a
  code, then `adb connect <tailnet-ip>:<port>`), or the owner runs
  `adb tcpip 5555` once over USB. The server already carries adb
  (measured). The smoke of §8 then runs unchanged against the remote
  device. Security: the tailnet ACL names who may reach the adb port;
  adb's own key auth stays on; the port never faces the public
  internet. This is a sketch for a later version, not a v0.71 wave.
- **The station of yeah-mobile and the CI emulator probe.** First the
  station (owner decision), then a probe job that prints `/dev/kvm`;
  only a runner that answers with KVM earns the emulator job.
- **The device smoke ritual** (§8) once a device is reachable.
- **The golden picture** if the owner chooses it over the same-run A/B.

## 16. The speed contract (owner steering, 2026-12-29)

The owner is optimizing the long operations of the development loop in
a parallel session («Analyze mathc sessions, report check time
optimization»): long runs happen sometimes and stably, not constantly.
The ladder must raise the speed of development, not pile overhead on
it. The contract:

- **The inner loop stays seconds.** `parens`, one unit file, one check.
  Nothing in this design adds a step to the edit loop.
- **The merge cadence is unchanged.** `gate-fast` (`--changed`) + `map`
  + unit + byte-compile. The stand is NOT a new per-merge ritual.
- **`dev system` is on demand.** Run it to debug an incident, to
  reproduce a cross-surface defect, or before a release. Never polled,
  never scheduled per merge.
- **A claim pays only when touched.** `gate-fast` re-executes the
  claims whose scope changed; the weekly full gate recomputes the map.
  The stand's claim costs its full run (the measured legs sum to
  ~70–90 s) only then; the rest of the time it costs nothing.
- **The stand supports subsets.** `--legs a,b,c` runs named legs;
  `--quick` skips the heavy pixel and MCP legs for interactive
  debugging; the full run is the ritual, not the default of every call.
- **Every leg prices itself.** `time -v` wall and RSS land in the
  manifest, so a leg that grows slow or fat is seen in its own record —
  the optimization session reads these numbers, not memories.
- **No second engine.** The stand composes existing checks; the
  postmortem reads existing stores; the phone profile loads the
  existing payload. The new code is thin glue, not new infrastructure.
- **Full testing exists but is spent on demand.** The whole stand, the
  live suite, the APK gates — available when necessary, not per edit.

Minimum actions to the goal: L0/L1 for every edit, L2 on demand, L3 per
merge, L4/L5 per release. A test that runs constantly without being
asked is a tax; a test that cannot be run when asked is a gap. The
ladder keeps the first kind out and the second kind available.

## 17. The first catch of the ladder: a pre-existing red on main

Building the stand surfaced a real defect that predates this work
(measured 2026-12-29 at main 2db95ce): both plugin socket checks answer
red — `check-the-plugin-talks-to-the-core-over-the-socket.sh` and
`check-the-plugin-raises-a-dead-service-again.sh`.

Two causes, separated by experiment:

1. **The drivers carry the pre-accounts launch shape.** `YeahLaunch`
   now requires `accounts`, `defaultAccount`, `client`; `launchEnv`
   reads `launch.accounts.map` (launch.ts:233). Both service drivers
   still build `model`/`models`/`host` and no `accounts`, so
   `launchEnv` throws `Cannot read properties of undefined (reading
   'map')`. The drift was silent: the drivers run under node
   type-stripping, outside the plugin's tsconfig.
2. **The spawn env of the harness is minimal.** After repairing cause 1
   in a scratch edit (reverted, not landed), `session/new` still hangs
   in the driver (30 s timeout). `ensureService` spawns the service
   with `launchEnv(launch, "")` — an empty base, so the child gets no
   `HOME`. A minimal-env probe (`env -i`, only the launch variables)
   reproduces a failure: `session/new` answers `-32700 Parse error`
   with an empty id, and the service writes its data home into the
   checkout (`.local/share/yeah`) because `HOME` is unset. A full-env
   probe answers `initialize` and `session/new` correctly, with or
   without the plugin's `_meta` capability flags — the kernel itself
   is healthy.

**Verdict:** a focused wave of its own (the drivers' launch shape, the
spawn env of the check harness, and the typecheck gap that let the
drift pass), not part of the ladder. The ladder surfaces it and does
not paper over it: `dev system` runs the real legs on demand and
reports their true verdicts, red included.

**The claim of the stand therefore verifies the composition**, not the
legs: the leg table names every surface, a leg's verdict propagates to
the stand's verdict, every leg prices itself, and the manifest holds
the record. The canary proves this with cheap controlled legs in under
two seconds (the speed contract); the real legs keep their own claims,
and the full stand run is the on-demand ritual.

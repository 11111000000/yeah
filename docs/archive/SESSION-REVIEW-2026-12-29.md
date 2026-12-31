# SESSION-REVIEW-2026-12-29 — the recent Paseo sessions and the refinement plan

> **Status: a reading of a past tree.** Written 2026-12-29 on the tree of
> `c5f6cc5` (yeah, main) and `66a7f3bb` (yeah-mobile, main). It describes
> the sessions and the tree as they stood on that date; later waves may
> repair what it names. The live plan stays `docs/PLAN.md` §17–§18; this
> review distills the sessions into an ordered refinement plan and
> reports the contradictions it found. A number without a date and a
> command is a memory, and a memory is not evidence.

## 1. Scope and method

28 Paseo agents live in `~/Projects/yeah` (`paseo ls --json`, 2026-12-29
~14:00 UTC); the tails of the twelve most recent substantive sessions
were read with `paseo logs <id> --tail 300 --filter text`. The sessions
of 2026-12-27…29 dominate; the older ones (benchmark page, lispm
comparison, the release preparation of v0.19.0) are closed by their
merges and are not re-read here.

No device is attached to this host (`adb devices`, the inventory of
`docs/archive/DEBUG-LOOP-DESIGN-2026-12-29.md` §2). Every phone-side
behaviour below is therefore **unverified on the device** — the reviews
name what was merged, not what the phone confirmed.

## 2. What the sessions landed

| Session (short id) | Subject | Outcome, with the merge |
|---|---|---|
| `913774e` | the Qwen settings of the owner | wave i273, the fourth account `qwen`; merged `e4a6507`, the owner's decision of 2026-12-29 recorded |
| `53b2816` | one debugging mechanism for the whole system | the debug ladder, waves i278–i280 (`dev system`, `dev postmortem`, the phone profile); merged `5e20617`; the design is `DEBUG-LOOP-DESIGN-2026-12-29.md` |
| `cd7ecbe` | no icons in the journal | wave i281, the gate asks `char-displayable-p` with a character; merged `8677e98`. The phone-side confirmation (OTA + restart + the disk probe) was left with the owner and has not returned |
| `3a5de51` | the flickering scroll arrows → the agent rules | the rules wave: AGENTS.md + ELISP §11.39 (the regex orphan, the ad-hoc run bounds); merged `372c594`. The scroll behaviour itself was repaired in yeah-mobile (below) |
| `940e6b0` | the error on close/refresh in the session list | the session-list header and the dead buzz repaired in yeah-mobile (v0.71, `c8fb443d`); the phone walk checklist was handed to the owner, the answers have not returned |
| `353410c` | the journal does not update | wave i282, the tick renders only what moved, pixel scroll; merged `dabbaee`, gate-fast and the full gate green. The follow-tail repair of its first report was **not** done (§3) |
| `7966592` | rewrite journal issues 2 and 3 | issue 3 rewritten (`b0a5d92`, `459d3ca`), issue 2 third edition (`e922950`), merged `f2e94b7`, pushed, Pages deploys |
| `3c6e51a` | the arrows flicker and vanish at rest | yeah-mobile `fix/scroll-hints-persist`: the arrows hang at rest, reveal waits for the finger to lift; merged `0975d3fc`, pushed. The APK claim was already red before it (§4) |
| `6d51725` | the menu must not replace the screen | yeah-mobile `fix/menu-bottom-window` (merged `f5be33d1`) and `feat/doctor-selftest` — the tappable «Тесты»/«Шрифт» diagnostics (merged `66a7f3bb`, **not pushed**). The menu icons through new registry kinds were deferred |
| `227d0dc` | the splash still says «ключ не настроен» | yeah-mobile splash redraw on the wizard return, merged `e0538bb5`; rides the next build |
| `11a01f7` | the analysis of two days, the orphan sweep | the regex orphan (PID 4229) confirmed dead, the neighbour notified; the build-optimization plan paused: п.1 merged (`5ca1501`, the wait rules), п.2 prototyped, п.3 drafted (§3) |
| `b137148` | the toolbar repair → journal issue 3 | issue 3 published with the participation protocol; the hover-overlay and the residual «Args out of range» of v0.70 were named as the next phone walk |
| `bf09346` | the unmerged branches (running at the time of writing) | in flight; it read the service-UI debounce race (§17.1 item 21). This review does not duplicate its work |

## 3. What the sessions left open

1. **The follow-tail repair** (session `353410c`, its first report): a
   replaced block does not catch the tail, and a window without focus
   does not follow. Not done; it touches the same
   `apply-view`/`restore-window-state` ground as i282, so it rides after
   i282, sequentially, as its own wave.
2. **The service-UI test races the debounce** (`docs/PLAN.md` §17.1
   item 21, added `c5f6cc5`): 1128/1129 under the full suite on
   2026-12-29 13:30 UTC; the wait must observe the consequence within a
   bound, not one fixed 0.2 s slice. Session `bf09346` was on it.
3. **The sync fork guard** (yeah-mobile worktree
   `~/.paseo/worktrees/sync-fork-guard`, branch `fix/sync-fork-guard`,
   `189dd7d3`): refuse a fork carry that deletes fresh kernel code.
   Committed, not merged, and behind main (its base is the i277 sync).
   It answers the KERNEL.sha drift the doctor session met.
4. **The build script preflight** (session `11a01f7`):
   `scripts/build-yeah-mobile.sh:15` still defaults the build tools to
   `android-14`, and line 305 runs `zipalign -f -P 16` with no preflight
   that the tool supports `-P`. The v071b build needed the android-15
   override; the fix was proposed, not landed.
5. **The build optimization, paused** (session `11a01f7`): п.2 — the
   worktree-seed prototype measured 539→145 s, not implemented as a
   wave (`worktree-seed` is absent from `scripts/dev`, grep 2026-12-29);
   п.3 — the incrementality between build attempts, a draft. Both wait
   for the owner's word.
6. **The menu icons through the registry kinds** (session `6d51725`):
   deferred — a wave in yeah (new kinds) plus the sync, if the owner
   wants it.
7. **The scroll momentum** (yeah-mobile `feat/scroll-momentum`,
   `3e0209c1`): opt-in, default nil, prepared but **not merged**; it
   needs a device run and the claim workflow before the merge.
8. **The phone confirmations owed by the owner**: the icons disk probe
   (`cd7ecbe`), the session-list/approval tap walk (`940e6b0`), the
   scroll-hints rest (`3c6e51a`), the «Тесты»/«Шрифт» report
   (`6d51725`). None has returned; the fixes are merged, the device
   verdict is unknown, and unknown is not pass.
9. **The stale branches to settle**: `fix/look-glyphs-and-modifier-chips`
   (last commit 2026-12-24, the pills the owner's verdict of 2026-12-24
   refused — a candidate to drop, not to revive) and the
   `fix/kernel-sync-v050` worktree (2026-12-22, stale).

## 4. The release gap — planned and merged, but not in a release

**The core, v0.20.0.** The notes are committed (`a506161`, waves
i267–i283) but the release procedure has not run: `VERSION` reads
0.19.0, `git tag` has no v0.20.0, and main stands 2 ahead of
origin/main (`git status -sb`, 2026-12-29). 88 commits ride since
v0.19.0 (`git log --oneline v0.19.0..main | wc -l`). The release ritual
(`AGENTS.md`, «The release of a tag»): the long checks on the tree to be
tagged (the owner's decision of 2026-12-24), `./scripts/dev release
0.20.0 "<subject>"`, `git push origin main v0.20.0`, the install. The
responsive journal, the debug ladder, the Qwen account, the approval
settlement and the icon repairs are all in main and none is tagged.

**The phone, v0.72.** yeah-mobile main stands 2 ahead of origin/main
(the doctor self-test merge `66a7f3bb`). The APK of v0.71 lags the
payload sources: the claim `the-apk-answers-its-sources` answers red on
main already at `f5be33d1` (the scroll-hints session measured it), and
the menu, the persistent arrows and the doctor buttons add to the drift.
The kernel approval settlement of i283 (`737c7e1`) is not yet synced
into the mobile forks `yeah-ui`/`yeah-journal`. The road: push main,
sync the kernel, rebuild the APK, release v0.72, and carry the version,
the sha256 and the journal line onto the `*mobile*` page of the site
(`AGENTS.md`, «The release of a mobile build»).

**The two roads to the phone are different.** The OTA reads
`raw.githubusercontent.com` (`payload/yeah-mobile/yeah/yeah-update.el:145`,
grep 2026-12-29) — the pushed main, so an Elisp fix reaches the phone by
the push plus the OTA plus a full restart (the loaded libraries do not
re-read themselves). The APK of the GitHub Release is the other road:
it carries the native parts and the artifact claims, and a new install
takes it. The doctor session's «OTA из GitHub Release» conflated the
two; the contradiction is reported here, not silently resolved.

## 5. The refinement plan, in order

The numbers of new waves come from `./scripts/dev wave-next` at
creation (284 was free at the time of writing); nothing here allocates
a number. The order respects `docs/PLAN.md` §18: the mobile road
rides first, the delegation and the wire follow.

**P0 — the release contour (delivers what is already merged).**

1. The core v0.20.0: the long checks of the release ritual, the bump,
   the tag, the push, the install. Owner's gate: the full gate before
   the tag (the decision of 2026-12-24).
2. The phone v0.72: push the doctor merge; sync the kernel at i283 into
   the forks (or dissolve the forks behind `featurep 'android'`, the
   direction of `yeah-mobile/PLAN.md`); land the sync fork guard (§3.3)
   before the sync so a carry cannot delete fresh kernel code; rebuild
   the APK with the android-15 preflight (§3.4); release; the site page.
3. The device smoke of the merged fixes (§3.8) — needs the owner's
   device and the word; the server-side ladder of v0.71 stands ready
   (`dev system`, `dev postmortem`).

**P1 — the short repairs the sessions named.**

4. The follow-tail wave (§3.1), after i282, with a control that bites.
5. The debounce-race wait (§3.2) — in flight in session `bf09346`; do
   not duplicate, verify its landing.
6. The build optimization п.2 (`worktree-seed`, the measured 539→145 s)
   as a wave, and п.3 (the incrementality between attempts) as its own
   analysis first — the owner's word gates both.
7. The stale branches (§3.9): drop or rebase by the owner's verdict.

**P2 — the open order of `docs/PLAN.md` §18, after the mobile road.**

8. The live delegation child-start gap (§17.1 item 2): the top of the
   order; `tests/live/live-two-children.el` must answer green twice;
   the parked spike `feat/recursive-spawn` (`06755f7`) is WIP, not
   merge-ready.
9. The delivery health watch (§17.1 item 1): the 10-day window is green
   (18.6%, 2026-12-26), the 7-day window is too small to price; a red
   meaningful week is the next prevention wave.
10. The mixed-message repair (§17.1 item 3), the cheap candidate unless
    the owner chooses the twelfth state.
11. The ACP wire gaps (§17.1 item 4) in the named order: cwd → outcome
    in `session/update` → `set_mode`/`set_model` → `kind`; the plugin
    client-id pass-through; the server pipe that outlives the agent.
12. The packaging wave (§17.1 item 9): the headers, then the
    package-lint canary activates; it gates the distribution decision.
13. The product checks (§17.1 item 7): a real editor against a live
    provider, the bridge against a person's Emacs; the golden picture
    waits for the owner (§17.2).

**P3 — the rituals, the hygiene, and the decisions only the owner makes.**

14. The map flap under parallel workers (§17.1 item 11):
    `MATHC_WORKERS=1` in the rituals or the isolation of the copies —
    the owner's choice; the mechanism is still a hypothesis.
15. The wave allocator that does not see branch names (§17.1 item 12);
    the broken plugin socket check on main (§17.1 item 13); the red
    diagram canary of the archived claim (§17.1 item 10) — each a wave
    of its own.
16. The memory budget of the long-lived service (§17.1 item 14, the
    4.6 GB RSS of 2026-12-19) and the static-input diet of a real
    self-session (§17.1 item 15, ~25k tokens per read-only request).
17. The mobile T4 remnants (§17.1 item 18, the reconciliation of
    2026-12-29): the phone tools cross-compile, the sources in the
    release, the contributor guide — their closure is not confirmed by
    the changelogs of v0.70/v0.71 and stays with the owner; the keyboard
    roadmap (`yeah-mobile/docs/KEYBOARD-ROADMAP-2026-12-28.md`) assigns
    nothing — every binding is the owner's, wave by wave.
18. The phone defects outside this tree (§17.1 item 16): the left-swipe
    that answers buffer switching, the provider-settings screen after
    Save, the stylus minibuffer buzz — they need the phone's init or
    the device, not a wave here.
19. The menu icons through the registry kinds (§3.6) and the scroll
    momentum (§3.7) — by the owner's word.

## 6. Contradictions found, reported not resolved

1. `docs/PLAN.md` §1 names the release of the core as v0.18.0;
   `VERSION` reads 0.19.0 and the changelog carries the v0.20.0 notes.
   The baseline text is stale; the reconciliation rides a doc wave, not
   a silent edit.
2. The math-coding block of `AGENTS.md` says 79 claims; `spec.json`
   holds 89 active (python over `spec.json`, 2026-12-29). The block is
   written by `mathc install`; AGENTS.md is protected — the
   regeneration rides the next install. (The 87 of the debug-ladder
   design grew to 89 the same day.)
3. The OTA source: the doctor session said «GitHub Release»,
   `yeah-update.el:145` reads `raw.githubusercontent.com` — two roads,
   §4. The update documentation should name both without conflating
   them.

## 7. What this review does not prove

Nothing here is a device verdict, a live-provider run, or a gate
result. The merges are named by their SHAs; the phone behaviour, the
delegation gap and the release gates keep their own evidence roads
(`docs/LIVE-EVIDENCE.md`, the release ritual). Unknown is not pass.

## 8. Addendum of 2026-12-31: three measurements that lived only in the entry point

Added on 2026-12-31, when the entry point was said once and ordered by
use (wave i315); the sections above are the reading of 2026-12-29 and
are not touched. Until then the three measurements below stood in
`AGENTS.md` and nowhere else in the tree (`grep` over the documents
and the sources, 2026-12-30). They are carried here verbatim, with the
source they named: the timelines of Paseo and `.math/v7/runs.jsonl`.
They carry a date and a named source, and no command that reproduces
them — by the rule of this review they are dated memories, not
evidence, and they are kept because the rules they justify cite them.

1. The wait. Measured 2026-12-29: 45 sleep-poll calls burned 129
   minutes in two days — 80 of them beside gates, 46 beside the Android
   build. The breakdown adds up to neither figure (80 + 46 is neither
   129 nor 45); its unit is not recorded, and it is reproduced as it
   stood.
2. The gate of the loop. Measured 2026-12-29: branches paid 2–5
   gate-fast runs each.
3. The fresh worktree. Measured 2026-12-29: a fresh worktree paid a
   full 87/87 run (525 s), because the evidence of `.math/` does not
   travel with `git worktree add`. Sections 3 and 5 above record the
   prototype of `worktree-seed` at 539→145 s; the subcommand
   `./scripts/dev worktree-seed` is that copy made a command.

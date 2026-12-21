# MOBILE-CONTRIBUTION-ARCHITECTURE — «Русло», the three contours

> Wave i200.  This is the design the contribution contour is built to
> become, not a claim that it works today.  The dialectic it answers:
> the proof that rides with an artifact is authored by the interested
> party — so the artifact carries the falsifier, and the station owns
> the execution of the falsifier.

## Contour A — «у себя»: local, own risk

The user's Elisp lives in their own configuration and in
`yeah-tools-register` registrations of the service init file.  Nothing
leaves the device.  The agent's journal records the work with full
traces — the journal is the one place the project deliberately
disagrees with Lao Tzu: the good traveler leaves every track.

## Contour B — «в ядро»: the contribution

The change is born as a wave on the phone: intent, check, promise,
objection, a claim whose control bites.  Pre-flight (byte-compilation,
unit tests, parens, the security checklist) is **economy**: it fails
fast at the source and does not burn the station.  It is never proof:
CI re-executes everything (`docs/PR-VERIFICATION.md`).

### The tap

`pr_create` is a separately permissioned tool.  One tap authorizes
exactly one push of one branch to the user's own fork and one PR —
never a push to `origin/main`, which stays authorized only by a merge
into `main`.  The screen of the tap shows a **machine-derived summary
built from the journal**: the files, the checks, the verdicts, the
target repository.  The model composes none of it — a summary written
in prose is a road for injection, and the override is behind friction,
not behind one more tap.  The tap carries the person's sign-off.

### The attestation

What travels with the wave is a projection: commands, verdicts, dates
and `journal-query` numbers.  The journal itself — prompts, fragments,
private context — stays on the device.  `docs/CONTRIBUTING.md` owns the
contract; the PR template carries its fields.

## Contour C — «к себе»: the update

The update button is delivery, not trust.  Its defaults are safe
without any audit: a pinned release (never a mutable branch), a
sha256 manifest (never a file size), a staged swap with `lib.bak` as
the manual rollback.  The audit by the receiver's own agent is a
capability — the same checklist as the contributor's pre-flight — and
runs over the diff old→new; its verdict lands in the journal, and
unknown is not pass.

### The auditor and the audited

The audit must not run on the very Elisp it judges.  The target
architecture runs the verification from the immutable side of the APK
in a clean process; the first implemented step pins the release and
verifies content hashes with an external hasher outside the Elisp
evaluator.  The residual risk is named: a fully compromised live
session can still lie about what it saw — that gap closes with the
APK-side audit wave, and until then the release pin and the manifest
are the anchors.

## Credentials — the lifecycle

- **Generation:** `ssh-keygen` on the device; the private key never
  leaves it.  The token is fine-grained: fork write plus PR create,
  nothing wider.
- **Storage:** `auth-source` (netrc, mode 0600).  Never `settings.el`,
  never a `setq`, never the journal, never the model's context.
- **Rotation and revocation:** the UI names the keys and tokens it
  owns; a lost phone revokes them in GitHub in one screen.
- **Loss:** the journal is device-local by design; a wiped phone loses
  the history and keeps the secrets out of the backup — that is the
  intended trade, and the docs say it out loud.

## Honest boundaries

This document is a target, not evidence.  The tap, the attestation
export and the APK-side audit land as waves with controls that bite;
until they do, the merge rules, the journal debts and the masking
waves stand exactly as `docs/PLAN.md` and `docs/AGENT-SAFETY.md` state
them.

## The maturity ladder of Contour C

The destination names channels, promotion and revocation; the present
is one contributor and one phone.  What is on now: the pinned release
and the sha256 manifest — they guard the one user that exists.  What
waits for its fact: the testing channel (the first users who ask for
it), the promotion pipeline (the first mass users), the revocation
list (the first incident a forward-fix cannot heal).  Until its fact,
a fixed release heals forward, and `SECURITY.md` is the public
chronicle — no mechanism is kept alive for a community that has not
arrived yet.

## The shadows — born with the contour

The dialectic that produced this document also produced its ten
shadows: the negative knowledge the contour is built *against*, named
here on paper before the first line of the button exists.  A shadow
without a rule that absorbs it would be a beautiful anxiety; every
line below names where its answer lives.

| Shadow | The rule that absorbs it | Where |
|---|---|---|
| The proof that rides with the artifact is authored by the interested party | The artifact carries the falsifier; the station executes it on runners the author does not control | `docs/PR-VERIFICATION.md` |
| The journal is private life, not cargo | The attestation is a projection: commands, verdicts, numbers; the journal stays on the device | this file, Contour B |
| The constitution is part of the attack surface | Protected paths change only under the `owner-reviewed` label; `scripts/pr-contract` refuses the rest | `docs/CONTRIBUTING.md` |
| The auditor of an update runs on the Elisp it judges | The audit reads from the immutable APK side; the first step pins the release and hashes the content | this file, Contour C |
| The tap screen is written by the model | The summary of the tap is derived from the journal by code, never composed by prose | this file, Contour B |
| CI and the model are a free resource for an attacker | Fork PRs run without secrets, per-PR concurrency, a first-time human gate, a review budget, degradation without the model | `docs/PR-VERIFICATION.md` |
| The fixed point can be a fixed error | The reviewer is a person first; an agent-reviewer arrives later and only as diversity, never as the only reader | `docs/PR-VERIFICATION.md` |
| Negative procedures are missing | Refusal names its reason, appeal is a new wave, a vulnerability travels the private channel | `docs/CONTRIBUTING.md`, `SECURITY.md` |
| The button does not know its target repo | Routing is explicit: the core PR goes to `yeah`, the mobile layer to `yeah-mobile`, the wave names its repo | `docs/CONTRIBUTING.md` |
| Users are not homogeneous | The update is default-safe without the audit; the audit is a capability, and trust is an accumulated track record | this file, Contour C |

The one shadow the table cannot absorb is time: a rule on paper bites
only when a control executes it.  Each row above arrives with its wave
or it does not arrive at all — unknown is not pass.

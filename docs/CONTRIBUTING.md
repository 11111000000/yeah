# CONTRIBUTING — the contract of a contribution

> Wave i200.  This file is part of the constitution: a PR that changes
> it carries the `owner-reviewed` label, and `scripts/pr-contract`
> enforces that.  The contract exists so that a contribution is born
> with its own falsifier — quality is made at the source, and the
> station answers with re-execution, not with trust.

## The unit of contribution is a wave

A PR is not a diff.  A PR is a wave: `waves/wave-iNNN.json` with intent,
check, promise and objection, allocated by `./scripts/dev wave-next` —
a number picked by hand is a collision with a parallel agent.  A PR
that changes `lib/`, `tests/`, `scripts/`, `plugin/`, `bench/` or
`spec.json` without a new wave fails the `pr-contract` gate.

## The station re-executes; the attestation is a claim

Everything you attach to a PR — commands, verdicts, numbers — is an
attestation: a claim about work done on your machine.  CI re-executes
the checks on runners you do not control.  A green attestation is
economy (your PR fails fast, our CI does not burn time on a broken
tree); it is never proof.  What runs on the station:

- `pr-contract` (this contract),
- the math-coding map (unknown is not pass),
- byte-compilation without warnings, the unit tests, relint,
- the plugin gate when `plugin/` changes.

## The journal stays home

The attestation is a projection, never the journal: commands, verdicts,
dates and `journal-query` numbers may travel; prompts, file contents
and secrets may not.  Until the masking waves land, a raw journal is
by definition private material.

## Protected paths — the constitution

`spec.json`, `AGENTS.md`, `SECURITY.md`, `.github/`,
`docs/CONTRIBUTING.md`, `docs/PR-VERIFICATION.md`,
`docs/MOBILE-CONTRIBUTION-ARCHITECTURE.md` and
`docs/SECURITY-CHECKLIST.md` change only under the `owner-reviewed`
label.  The gate that guards the constitution is part of the surface
it guards; only the owner's eyes close that loop.

## Routing — one wave, one repo

A change to the core goes to this repository; a change to the mobile
layer goes to `yeah-mobile`.  The wave names the repo it rides in, and
the wave schema carries its `schema_version` — an old app produces an
old schema, and the gates read the version before they judge the shape.

## Negative procedures

- **Refusal** names its reason: a red check, an unrouted wave, a
  protected path without the label — never a silent close.
- **Appeal** is a new wave that answers the objection, not a relabel.
- **A vulnerability** travels the private channel of `SECURITY.md`;
  a public PR that spells it out is a disclosure, not a report.

## Trust is a track record, not a caste

A first PR gets the full human review; a history of green waves earns
lighter checks.  Nobody is born trusted, nobody stays trusted on
reputation alone — the accumulated evidence decides.

## The maturity ladder — a mechanism arrives with its fact

The contour above is the destination, not the present.  A rule that
outlives the community it serves is a tax paid by people who do not
exist; a rule introduced before its fact solves an imagined problem
and creates a real one: maintenance.  The ladder names the fact that
turns each mechanism on — no dates, no wishes, only events.

| Fact | The minimum it turns on | What stays off |
|---|---|---|
| One contributor (today) | the wave, the control, the PR template, the checklist, `pr-contract` | review queues, SLA, the reviewer agent, CLA, the two-person rule |
| Two or three participants | `CONTRIBUTORS.md` by wave, a mentor for a first PR, a trail of green waves, sampling reads of each other's PRs | formal roles, WIP limits, auto-merge of another's PR |
| The first external PR | the full human review of that PR, the DCO line | branch protection, bots, required checks for everyone |
| A weekly flow of PRs | branch protection and required checks, review sampling by rule, review metrics from `journal-query` | the reviewer agent while a person still keeps up |
| The first incident or missed canary | a checklist item born from the scar, a deterministic check where one is possible, a blameless review | new laws "just in case" |
| A second maintainer | a second CODEOWNER, the two-person rule for protected paths | — |
| Mass users of updates | promotion: the full gate, the tag; forward-fix; `SECURITY.md` as the public chronicle | soak dashboards, telemetry |

Two standing rules keep the ladder honest:

1. **A law is born from a scar or a demographic fact, never from
   fear.**  A rule that cites neither gets a sunset date.
2. **A wave that adds a rule names the rule it removes or the human
   burden it automates.**  The net growth of laws is zero or less.

## The person signs

The PR template carries a DCO line.  The agent prepares the work; the
person who taps *send* answers for it.

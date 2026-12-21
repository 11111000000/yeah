<!-- The contribution contract is docs/CONTRIBUTING.md; the checklist is
     docs/SECURITY-CHECKLIST.md.  The station re-executes every check:
     what you write here is a claim, and CI is the answer. -->

> The five steps and the pre-flight commands live in
> `docs/CONTRIBUTING.md` — "Quickstart" and "Pre-flight".  An agent of
> any harness follows "The protocol of an agent" there.

## Wave

- [ ] A new `waves/wave-iNNN.json` is part of this diff, allocated by
      `./scripts/dev wave-next` (required when `lib/`, `tests/`,
      `scripts/`, `plugin/`, `bench/` or `spec.json` change).

## Attestation — a projection, never the journal

Commands, verdicts and numbers only.  No prompts, no file contents,
no secrets: the journal of your session stays on your machine.

- Commands run (each with its date):
- Verdicts:
- Numbers (from `journal-query`, if the change claims a measurement):

## Routing

- [ ] Core (`yeah`)
- [ ] Mobile layer (`yeah-mobile`) — the wave names the repo it rides in.

## Security checklist

- [ ] I walked `docs/SECURITY-CHECKLIST.md` with my own agent before
      sending this PR.

## Sign-off

- [ ] DCO: `Signed-off-by: Name <email>` — the person, not the agent,
      answers for this change.

## Protected paths

If this diff touches `spec.json`, `AGENTS.md`, `SECURITY.md`,
`.github/`, `docs/CONTRIBUTING.md`, `docs/PR-VERIFICATION.md`,
`docs/MOBILE-CONTRIBUTION-ARCHITECTURE.md` or
`docs/SECURITY-CHECKLIST.md`, the `owner-reviewed` label is required;
a maintainer adds it after review.

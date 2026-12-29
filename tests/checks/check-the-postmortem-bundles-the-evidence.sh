#!/usr/bin/env bash
# check-the-postmortem-bundles-the-evidence.sh — canary for the claim
# `the-postmortem-bundles-the-evidence-of-a-session`.
#
# The subject is the collector: one command gathers the journal, the
# flight-recorder spool, the service-log slice and a journal-query
# summary into one directory, and a session without a journal answers
# blocked, never green. The canary drives it over a controlled data home
# with a fake session, a fake trace and a fake service log.
#
# The control of the claim deletes the journal-copy line; the bundle
# then lacks its journal while the collector still answers green, and
# the canary's assertion fails by a real assertion.
#
# Exit codes: 0 — the bundle holds; 1 — it does not; 2 — blocked.

set -u

cd "$(dirname "$0")/../.." || exit 2
[ -x scripts/dev ] || exit 2

failures=0
fail() { echo "postmortem: $1" >&2; failures=1; }

tmp="$(mktemp -d "${TMPDIR:-/tmp}/yeah-postmortem-XXXXXX")" || exit 2
trap 'rm -rf "$tmp"' EXIT

data="$tmp/data"
mkdir -p "$data/yeah/sessions" "$data/yeah/debug"
printf '%s\n' \
  '{"type":"session-started","session":"good","ts":"2026-12-29T06:00:00Z"}' \
  '{"type":"request-started","turn_id":"t1"}' \
  '{"type":"assistant-message","text":"hello","turn_id":"t1"}' \
  '{"type":"turn-end","state":"completed","turn_id":"t1"}' \
  > "$data/yeah/sessions/good.jsonl"
printf 'trace fixture\n' > "$data/yeah/debug/trace-001.txt"
printf '%s\n' '{"event":"exit","reason":"test"}' > "$data/yeah/service-log.jsonl"

# --- a session with a journal: the bundle is green and whole --------------

XDG_DATA_HOME="$data" ./scripts/dev postmortem good "$tmp/out" >"$tmp/out.log" 2>&1
rc=$?
[ "$rc" -eq 0 ] || fail "a session with a journal answered $rc, not 0 ($(cat "$tmp/out.log"))"
[ -f "$tmp/out/journal.jsonl" ] || fail "the bundle holds no journal"
[ -f "$tmp/out/summary.txt" ] || fail "the bundle holds no summary"
[ -f "$tmp/out/manifest.json" ] || fail "the bundle holds no manifest"
[ -f "$tmp/out/service-log.jsonl" ] || fail "the bundle holds no service-log slice"
[ -f "$tmp/out/spool/trace-001.txt" ] || fail "the bundle holds no flight-recorder trace"
grep -q 'records' "$tmp/out/summary.txt" || fail "the summary carries no journal-query number"
grep -q 'command:' "$tmp/out/summary.txt" || fail "the summary names not the command that measured it"
grep -q '2026-' "$tmp/out/summary.txt" || fail "the summary carries no date"
grep -q '"journal":"' "$tmp/out/manifest.json" || fail "the manifest names not the journal"

# --- a session without a journal: blocked, never green --------------------

XDG_DATA_HOME="$data" ./scripts/dev postmortem absent "$tmp/out2" >"$tmp/out2.log" 2>&1
rc=$?
[ "$rc" -eq 2 ] || fail "a session without a journal answered $rc, not 2 (blocked, never pass)"
grep -q '"journal":"null"' "$tmp/out2/manifest.json" || fail "the manifest of a journal-less session says not journal null"
grep -q 'journal of absent' "$tmp/out2/manifest.json" || fail "the manifest names not the missing journal"

if [ "$failures" -ne 0 ]; then
  exit 1
fi
echo "postmortem: the bundle holds the journal, spool, service-log and a dated journal-query summary; no journal is blocked"
exit 0

#!/usr/bin/env bash
# check-the-orchestrator-is-not-shown-the-nudge.sh — canary for the claim
# `the-orchestrator-is-not-shown-the-nudge'.
#
# The gap: the orchestrator's timeline showed a card of every nudge of the
# harness, and the card carried the whole text of the supervision — in the
# live run of the 30th of November 2026 that was 3 083 characters of the list
# of the tools the run had not called yet, in the feed of the events of a run
# that was doing its work.  The nudge is the supervision of the harness, and
# the person at the timeline need not know about it: the journal of the run
# holds the nudge and its text.
#
# This check runs the plugin's own test of the outcome of a run: the plugin
# does not translate the nudge into a notice of the orchestrator, and it
# translates the other two outcomes.
#
# Exit codes: 0 — the orchestrator is not shown the nudge; 1 — it is;
# 2 — the tools are missing.

set -u

cd "$(dirname "$0")/../.." || exit 2
[ -d lib ] || exit 2
[ -d plugin/yeah-provider ] || exit 2

failures=0
fail() {
  echo "nudge-notice: $1" >&2
  failures=1
}

node_bin="$(command -v node 2>/dev/null || true)"
if [ -z "$node_bin" ]; then
  echo "nudge-notice: no node on this host" >&2
  exit 2
fi

node_major="$("$node_bin" -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
if [ "$node_major" -lt 22 ]; then
  echo "nudge-notice: node 22 or newer is needed to run the plugin's TypeScript" >&2
  exit 2
fi

if [ ! -d plugin/yeah-provider/node_modules ]; then
  echo "nudge-notice: the dependencies of the plugin are not installed" >&2
  exit 2
fi

# The plugin is TypeScript, and the check runs it as it is written: node
# strips the types itself since 22.6, and the resolver of the check adds the
# extension to the relative imports.
report="$(mktemp 2>/dev/null)" || exit 2
err="$(mktemp 2>/dev/null)" || exit 2
"$node_bin" --disable-warning=MODULE_TYPELESS_PACKAGE_JSON \
  --import ./tests/support/yeah-ts-resolve.mjs \
  ./tests/support/yeah-nudge-notice-driver.ts >"$report" 2>"$err"
rc=$?

if [ "$rc" -ne 0 ]; then
  fail "the plugin showed the nudge to the orchestrator:"
  sed -n '1,20p' "$err" >&2
fi

if ! grep -q '"nudgeNotShown":true' "$report"; then
  fail "the driver did not prove that the nudge is not shown"
fi

if ! grep -q '"unfinishedShown":true' "$report"; then
  fail "the run without a result is not shown to the orchestrator"
fi

if ! grep -q '"errorShown":true' "$report"; then
  fail "the failed run is not shown to the orchestrator"
fi

# The promise of the claim, read in the source of the plugin: the nudge is
# not among the outcomes the orchestrator is shown.
if ! grep -q 'OUTCOMES_NOT_SHOWN' plugin/yeah-provider/server/yeah.ts; then
  fail "the plugin does not name the outcomes the orchestrator is not shown"
fi

rm -f "$report" "$err"
if [ "$failures" -ne 0 ]; then
  exit 1
fi
exit 0

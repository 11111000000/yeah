#!/usr/bin/env bash
# check-the-close-of-the-owner-spares-a-service-with-clients.sh — canary
# for the claim `the-close-of-the-owner-spares-a-service-with-clients`.
#
# The service of the orchestrator is one Emacs for all the agents, and the
# clients of the socket are the plugin processes of the other agents.  The
# close of the owner that raised the service used to kill the shared Emacs
# unconditionally: the exit log of the data home counted 289 deaths of the
# class "killed: a signal stopped the service while a client was
# connected" between 2026-12-15 and 2026-12-19.
#
# The driver raises a fake service with the plugin's own `ensureService'
# and checks both legs: with a client count above zero the close leaves
# the process alone; without clients the close stops it, as it always
# did.
#
# Exit codes: 0 — the close spares a service with clients; 1 — it does
# not; 2 — the tree is not where we think, or node is missing.

set -u

cd "$(dirname "$0")/../.." || exit 2
[ -d lib ] || exit 2
[ -d plugin/yeah-provider ] || exit 2

node_bin="$(command -v node 2>/dev/null || true)"
if [ -z "$node_bin" ]; then
  echo "close: no node on this host" >&2
  exit 2
fi

node_major="$("$node_bin" -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
if [ "$node_major" -lt 22 ]; then
  echo "close: node 22 or newer is needed to run the plugin's TypeScript" >&2
  exit 2
fi

report="$(mktemp 2>/dev/null)" || exit 2

"$node_bin" --disable-warning=MODULE_TYPELESS_PACKAGE_JSON \
  --import ./tests/support/yeah-ts-resolve.mjs \
  ./tests/support/yeah-close-driver.ts >"$report" 2>/tmp/yeah-close-check.err
rc=$?

failures=0
if [ "$rc" -ne 0 ]; then
  sed -n '1,20p' /tmp/yeah-close-check.err >&2
  failures=1
fi
if ! grep -q '"spared":true' "$report"; then
  echo "close: the report does not say the service with clients was spared" >&2
  failures=1
fi
if ! grep -q '"stopped":true' "$report"; then
  echo "close: the report does not say the clientless service was stopped" >&2
  failures=1
fi

rm -f "$report" /tmp/yeah-close-check.err
if [ "$failures" -ne 0 ]; then
  exit 1
fi
exit 0

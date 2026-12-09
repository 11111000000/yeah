#!/usr/bin/env bash
# check-the-plugin-raises-a-dead-service.sh — canary for the claim
# `the-plugin-raises-a-dead-service`.
#
# The merge of 2026-12-09 17:08 killed the service mid-turn, and the
# plugin raised a new one only 16 minutes later, when the next prompt
# arrived: the raise was lazy, tied to the request path.  Since this
# wave the plugin supervises the service it owns: an unexpected death
# is scheduled for a re-raise (2 s, 8 s, 30 s), and a stop the plugin
# made itself never re-raises.
#
# The check runs the plugin's service tests with node's own test
# runner, the way the canary of the socket claim runs the plugin's
# TypeScript: node strips the types itself since 22.6, and the
# resolver adds the extension to the relative imports.
#
# Exit codes: 0 — the watchdog raises the dead service and a clean
# stop stays stopped; 1 — it does not; 2 — the tree is not where we
# think, or node is missing or too old.

set -u

cd "$(dirname "$0")/../.." || exit 2
[ -d plugin/yeah-provider ] || exit 2

node_bin="$(command -v node 2>/dev/null || true)"
if [ -z "$node_bin" ]; then
  echo "plugin-watchdog: no node on this host" >&2
  exit 2
fi
node_major="$("$node_bin" -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
if [ "$node_major" -lt 22 ]; then
  echo "plugin-watchdog: node 22 or newer is needed to run the plugin's TypeScript" >&2
  exit 2
fi

"$node_bin" --disable-warning=MODULE_TYPELESS_PACKAGE_JSON \
  --experimental-strip-types \
  --import ./tests/support/yeah-ts-resolve.mjs \
  --test plugin/yeah-provider/test/watchdog.test.ts
rc=$?

if [ "$rc" -ne 0 ]; then
  echo "plugin-watchdog: the service tests do not hold" >&2
  exit 1
fi
exit 0

#!/usr/bin/env bash
# check-one-run-of-the-method-at-a-time.sh — the runners serialize
#
# Two runs of the method copy the tree in parallel and the copies
# collide: the red map of 2026-12-03 and the race of 2026-12-08 (a
# changed gate that ran beside a full gate) were both two runs sharing
# one root.  The lock of the run is the answer, and this check holds it
# to its promise: a second run waits for the first.
#
# Exit codes: 0 — the second run waited; 1 — it did not.

set -u

root="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=scripts/lib/method.sh
. "$root/scripts/lib/method.sh"

fail() {
  echo "one-run: $1" >&2
  exit 1
}

command -v flock >/dev/null 2>&1 || fail "flock is not on PATH"

cd "$root"

# The holder keeps the lock for three seconds.
method_exclusive sleep 3 &
holder=$!
sleep 0.4

start_ns=$(date +%s%N)
method_exclusive true
elapsed_ms=$(( ($(date +%s%N) - start_ns) / 1000000 ))
wait "$holder"

if [ "$elapsed_ms" -lt 1500 ]; then
  fail "the second run did not wait for the first (${elapsed_ms} ms)"
fi

echo "one-run: the second run waited ${elapsed_ms} ms for the first"
exit 0

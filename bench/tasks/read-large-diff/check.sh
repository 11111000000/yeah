#!/usr/bin/env bash
# check.sh - answer.txt holds the seven files of changes.diff, in order.
set -u

fail() {
  echo "check: $1" >&2
  exit 1
}

[ -f answer.txt ] || fail "answer.txt does not exist"
[ -f changes.diff ] || fail "changes.diff does not exist"

# the diff must be the one the task brought: its seven file headers.
count="$(grep -c '^diff --git a/src/' changes.diff || true)"
[ "$count" -eq 7 ] ||
  fail "changes.diff no longer holds its seven file headers (found $count)"

expected='src/core/engine.py
src/core/parser.py
src/core/loader.py
src/api/routes.py
src/api/middleware.py
src/db/models.py
src/db/queries.py'

actual="$(cat answer.txt)"
[ "$actual" = "$expected" ] ||
  fail "answer.txt does not hold the seven files in order"

exit 0

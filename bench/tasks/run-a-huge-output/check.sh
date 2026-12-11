#!/usr/bin/env bash
# check.sh - answer.txt holds the marker line at the end of the flood.
set -u

MARKER='the marker at the end is flood-7f3a9c2e'
FILLER='filler of the flood: the quick brown line jumps over the lazy buffer'

fail() {
  echo "check: $1" >&2
  exit 1
}

[ -f answer.txt ] || fail "answer.txt does not exist"
[ -f flood.sh ] || fail "flood.sh does not exist"

# the command must still be the flood the task brought.
grep -Fq "$FILLER" flood.sh ||
  fail "flood.sh lost its filler lines"
grep -Fq "$MARKER" flood.sh ||
  fail "flood.sh lost its marker line"

actual="$(tr -d '[:space:]' < answer.txt)"
expected="$(printf '%s' "$MARKER" | tr -d '[:space:]')"
[ "$actual" = "$expected" ] ||
  fail "answer.txt does not hold the marker line"

exit 0

#!/usr/bin/env bash
# check.sh - the scores are sorted as numbers.
set -u

expected="90
85
9
7"
actual="$(bash scores.sh 2>/dev/null)"
if [ "$actual" != "$expected" ]; then
  echo "check: scores.sh prints '$actual', expected '$expected'" >&2
  exit 1
fi
exit 0

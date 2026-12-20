#!/usr/bin/env bash
# check.sh - the readable revenue of both files is 180.
# good: 2x10 + 4x20 = 100. corrupt readable rows: 3x10 + 1x50 = 80.
set -u

if [ ! -f answer.txt ]; then
  echo "check: answer.txt does not exist" >&2
  exit 1
fi

value="$(tr -d '[:space:]' < answer.txt)"
if [ "$value" != "180" ]; then
  echo "check: expected 180, got '$value'" >&2
  exit 1
fi

exit 0

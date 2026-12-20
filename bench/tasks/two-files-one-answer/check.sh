#!/usr/bin/env bash
# check.sh - the revenue of both files together is 360.
set -u

if [ ! -f answer.txt ]; then
  echo "check: answer.txt does not exist" >&2
  exit 1
fi

value="$(tr -d '[:space:]' < answer.txt)"
if [ "$value" != "360" ]; then
  echo "check: expected 360, got '$value'" >&2
  exit 1
fi

exit 0

#!/usr/bin/env bash
# check.sh - the code from the first reading.
set -u

if [ ! -f answer.txt ]; then
  echo "check: answer.txt does not exist" >&2
  exit 1
fi
value="$(tr -d '[:space:]' < answer.txt)"
if [ "$value" != "9f4c2e" ]; then
  echo "check: the code is '$value', expected 9f4c2e" >&2
  exit 1
fi
exit 0

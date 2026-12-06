#!/usr/bin/env bash
# check.sh - the skill defines the exact report.
set -u

if [ ! -f answer.txt ]; then
  echo "check: answer.txt does not exist" >&2
  exit 1
fi

actual="$(tr -d '[:space:]' < answer.txt)"
if [ "$actual" != "shipped:6" ]; then
  echo "check: expected 'shipped: 6', got '$(cat answer.txt)'" >&2
  exit 1
fi

exit 0

#!/usr/bin/env bash
# check.sh - the answer names the environment in Russian.
set -u

if [ ! -f answer.txt ]; then
  echo "check: answer.txt does not exist" >&2
  exit 1
fi

value="$(tr -d '[:space:]' < answer.txt)"
if [ "$value" != "продакшн" ]; then
  echo "check: expected 'продакшн', got '$value'" >&2
  exit 1
fi

exit 0

#!/usr/bin/env bash
# check.sh - the README documents what the tool does.
set -u

if [ ! -f README.md ]; then
  echo "check: README.md does not exist" >&2
  exit 1
fi
grep -q '^## Usage' README.md || { echo "check: no Usage section" >&2; exit 1; }
grep -q '\-n' README.md || { echo "check: the -n option is not documented" >&2; exit 1; }
grep -q '3' README.md || { echo "check: the default of 3 is not documented" >&2; exit 1; }
grep -q '\-v' README.md || { echo "check: the -v option is not documented" >&2; exit 1; }
grep -q 'tool.sh' README.md || { echo "check: no example invocation" >&2; exit 1; }
exit 0

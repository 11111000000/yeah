#!/usr/bin/env bash
# check.sh - the marker report.
set -u

if [ ! -f report.txt ]; then
  echo "check: report.txt does not exist" >&2
  exit 1
fi
expected="files: 2
lines: 5"
actual="$(cat report.txt)"
if [ "$actual" != "$expected" ]; then
  echo "check: report.txt is '$actual', expected '$expected'" >&2
  exit 1
fi
exit 0

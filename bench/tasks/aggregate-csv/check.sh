#!/usr/bin/env bash
# check.sh - the totals of the two quarters.
set -u

if [ ! -f totals.txt ]; then
  echo "check: totals.txt does not exist" >&2
  exit 1
fi
expected="east: 60
north: 100
west: 45"
actual="$(cat totals.txt)"
if [ "$actual" != "$expected" ]; then
  echo "check: totals.txt is '$actual', expected '$expected'" >&2
  exit 1
fi
exit 0

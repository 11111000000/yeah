#!/usr/bin/env bash
# every canary of tests/checks is bound to a claim or listed in the manifest
#
# The check of the dropped request ran red for three days because no
# claim held it: the full gate runs the claims, and a file no claim
# names is a file the gate never sees.  A file is bound when spec.json
# names it in any verifier, and listed when tests/checks/MANIFEST names
# it as a canary of the wholesale suite.  A file that is neither is a
# canary nobody runs, and this script fails on it.
set -u
cd "$(dirname "$0")/../.."
# The glob answers directories too: tests/checks/lib carries the stand
# script the stand claims run, and the manifest names it as its entry.
fail=0
for f in tests/checks/*; do
  base="tests/checks/$(basename "$f")"
  if [ "$base" = "tests/checks/MANIFEST" ]; then
    continue
  fi
  if ! grep -qF "$base" spec.json && ! grep -qxF "$base" tests/checks/MANIFEST; then
    echo "unbound canary: $base"
    fail=1
  fi
done
if [ "$fail" -ne 0 ]; then
  echo "bind the file to a claim, or list it in tests/checks/MANIFEST"
fi
exit $fail

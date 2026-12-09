#!/usr/bin/env bash
# check-the-demo-ships-its-own-kernel.sh -- canary for the claim
# `the-demo-drives-the-emacs-it-started'.
#
# The claim: `scripts/demo-session-screenshots.sh' photographs the Emacs
# it started, running the lib the tree ships -- and refuses to shoot
# anything else.  The frames of 2026-12-08 were taken from an Emacs that
# did not run the lib of the tree, and the site showed a visual the code
# had already replaced: a demonstration that answers nobody, or answers
# from another Emacs, or answers from an older kernel, is the same
# defect in three shapes.
#
# The verification lives in one place, `scripts/lib/demo-verify.sh'; the
# demo sources it and the canary drives it directly.  The control bites
# by construction: every refusal below is produced by running the real
# verifier against a hostile fixture, and the canary fails if the
# verifier accepts what it must refuse, refuses what it must accept, or
# if the demo stops carrying the one implementation.
#
# Exit codes: 0 -- the verifier bites every way; 1 -- it does not.

set -u
cd "$(dirname "$0")/../.." || exit 2
. scripts/lib/demo-verify.sh

failures=0
note() { echo "demo-verify: $1"; failures=$((failures + 1)); }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# 1. the happy case: own pid, own lib, the current kernel -- accepted.
printf '%s\t%s\t%s' "$PWD/lib/yeah-journal.el" t 42 > "$TMP/ok"
demo-verify "$TMP/ok" 42 "$PWD/lib" || note "the verifier refused its own Emacs"

# 2. no answer at all: refused, and named.
rm -f "$TMP/empty"
demo-verify "$TMP/empty" 42 "$PWD/lib" > "$TMP/out" 2>&1
[ $? -eq 2 ] || note "a missing answer was not refused"
grep -q "answered nothing" "$TMP/out" || note "a missing answer refused without its cause"

# 3. another emacs answered the server: refused, and named.
printf '%s\t%s\t%s' "$PWD/lib/yeah-journal.el" t 999 > "$TMP/foreign"
demo-verify "$TMP/foreign" 42 "$PWD/lib" > "$TMP/out" 2>&1
[ $? -eq 2 ] || note "a foreign emacs was not refused"
grep -q "another emacs" "$TMP/out" || note "a foreign emacs refused without its cause"

# 4. own pid, but the lib of somewhere else: refused, and named.
printf '%s\t%s\t%s' "/elsewhere/yeah-journal.el" t 42 > "$TMP/foreign-lib"
demo-verify "$TMP/foreign-lib" 42 "$PWD/lib" > "$TMP/out" 2>&1
[ $? -eq 2 ] || note "a foreign lib was not refused"
grep -q "loads the journal from" "$TMP/out" || note "a foreign lib refused without its cause"

# 5. an older kernel: the clock of the visual language is missing.
printf '%s\t%s\t%s' "$PWD/lib/yeah-journal.el" nil 42 > "$TMP/stale"
demo-verify "$TMP/stale" 42 "$PWD/lib" > "$TMP/out" 2>&1
[ $? -eq 2 ] || note "a stale kernel was not refused"
grep -q "older kernel" "$TMP/out" || note "a stale kernel refused without its cause"

# 6. the demo carries the one implementation and no copy of its own.
grep -q "source \"\$REPO_ROOT/scripts/lib/demo-verify.sh\"" scripts/demo-session-screenshots.sh \
  || note "the demo does not source the one verification"
grep -q "demo-verify \"\$DEMO/verify\"" scripts/demo-session-screenshots.sh \
  || note "the demo does not call the verification"
[ "$(grep -c 'the server answered another emacs' scripts/demo-session-screenshots.sh)" -eq 0 ] \
  || note "the demo carries a copy of the refusal it should source"

if [ "$failures" -eq 0 ]; then
  echo "demo-verify: the verifier bites every way it must"
  exit 0
fi
exit 1

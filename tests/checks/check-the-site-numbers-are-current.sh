#!/usr/bin/env bash
# check-the-site-numbers-are-current.sh — canary for the claim
# `the-site-numbers-are-current`.
#
# The claim promises that the numbers of the site are the numbers of the
# tree: the fixed-point share, the count of the claims and the count of
# the unit tests are rewritten out of the checkout into the marked
# regions of the pages by `scripts/site-numbers` — the author runs it
# through `./scripts/dev site-numbers`, and the build of the site
# (`.github/workflows/pages.yml`) runs the same script before the
# upload, so every deploy computes the numbers out of the tree it
# deploys.
#
# The promise is measured in four parts:
#
#   1. the rewrite runs and answers pass: the script re-derives the
#      numbers out of the tree and rewrites the regions it owns;
#   2. the pages carry what the tree carries: the check re-derives the
#      numbers a second way — `sh scripts/fixed-point-share` for the
#      share (the one implementation of the metric, called and parsed
#      again), `jq` for the claims of `spec.json`, `grep -c` for the
#      ERT definitions of `tests/unit/` — and asserts that the regions
#      of the pages carry exactly those numbers;
#   3. the regions are the regions the script owns: every page carries
#      its begin and end markers in pairs, and the build of the site
#      runs the script, so the deploy cannot publish a stale number
#      behind the author's back;
#   4. a page that loses a marker is not a page the script passes: the
#      control of the claim removes the begin marker of the hero region
#      and the script must refuse (exit 1), which makes this check red —
#      a refusal is an assertion, not a crash.
#
# Exit codes: 0 — the pages carry the numbers of the tree and the build
# recomputes them; 1 — a number of the pages disagrees with the tree, a
# region is broken, or the build does not run the script; 2 — the inputs
# are wrong; 3 — an instrument is missing.

set -u
LC_ALL=C
export LC_ALL

cd "$(dirname "$0")/../.." || exit 2

# --- 0. the inputs ----------------------------------------------------------

for needed in \
  scripts/site-numbers \
  scripts/fixed-point-share \
  spec.json \
  site/index.html \
  site/why-emacs/index.html \
  site/evidence/index.html \
  .github/workflows/pages.yml; do
  [ -f "$needed" ] || {
    echo "site-numbers: $needed is not there: the tree of the repository is not where we think" >&2
    exit 2
  }
done
[ -d tests/unit ] || {
  echo "site-numbers: tests/unit is not there: the tree of the repository is not where we think" >&2
  exit 2
}

# --- 1. the instruments -----------------------------------------------------

command -v jq >/dev/null 2>&1 || {
  echo "site-numbers: jq is not on PATH: the count of the claims cannot be read" >&2
  exit 3
}

# --- 2. the rewrite runs ----------------------------------------------------

sh scripts/site-numbers
rc=$?
case "$rc" in
  0) ;;
  1)
    echo "site-numbers: the rewrite of the site answered 1: a region is broken or a number cannot be derived" >&2
    exit 1
    ;;
  *)
    echo "site-numbers: the rewrite of the site answered $rc: the check cannot tell pass from failure" >&2
    exit 3
    ;;
esac

# --- 3. the numbers are the numbers of the tree ------------------------------

share_out="$(sh scripts/fixed-point-share)" || {
  echo "site-numbers: fixed-point-share failed: the share cannot be derived" >&2
  exit 1
}
fixed_total="$(printf '%s\n' "$share_out" | sed -n 's/^waves since i12: \([0-9][0-9]*\); through yeah: [0-9][0-9]*; share: [0-9][0-9.]*%$/\1/p')"
fixed_through="$(printf '%s\n' "$share_out" | sed -n 's/^waves since i12: [0-9][0-9]*; through yeah: \([0-9][0-9]*\); share: [0-9][0-9.]*%$/\1/p')"
fixed_share="$(printf '%s\n' "$share_out" | sed -n 's/^waves since i12: [0-9][0-9]*; through yeah: [0-9][0-9]*; share: \([0-9][0-9.]*\)%$/\1/p')"
if [ -z "$fixed_total" ] || [ -z "$fixed_through" ] || [ -z "$fixed_share" ]; then
  echo "site-numbers: the report of fixed-point-share has an unknown shape: $share_out" >&2
  exit 1
fi

claims="$(jq '.claims | length' spec.json)" || {
  echo "site-numbers: spec.json is not readable JSON" >&2
  exit 1
}
tests="$(grep -hE '^[[:space:]]*\(ert-deftest' tests/unit/*.el | wc -l | tr -d ' ')"

fail=0
carries() {
  file="$1"
  needle="$2"
  if ! grep -qF -- "$needle" "$file"; then
    echo "site-numbers: $file does not carry: $needle" >&2
    fail=1
  fi
}

# The fixed-point share, on the three pages that carry it, with the
# command and a date beside it — a number without them is a memory.
carries site/index.html "$fixed_through of $fixed_total waves since i12"
carries site/index.html ">$fixed_share% self-made<"
carries site/index.html "sh scripts/fixed-point-share"
carries site/why-emacs/index.html "$fixed_through of $fixed_total marked waves since i12 — $fixed_share%"
carries site/why-emacs/index.html "sh scripts/fixed-point-share"
carries site/index.html "measured 20"

# The counts of the checkout, on the evidence page, with the command.
carries site/evidence/index.html "<strong>$tests</strong> ERT unit tests"
carries site/evidence/index.html "<strong>$claims</strong> machine-checked claims"
carries site/evidence/index.html "sh scripts/site-numbers"

# --- 4. the regions are paired, and the build runs the script ---------------

for f in site/index.html site/why-emacs/index.html site/evidence/index.html; do
  begins="$(grep -c 'numbers:.*:begin -->' "$f")"
  ends="$(grep -c 'numbers:.*:end -->' "$f")"
  if [ "$begins" -ne "$ends" ] || [ "$begins" -eq 0 ]; then
    echo "site-numbers: $f carries $begins begin marker(s) and $ends end marker(s): the regions are not paired" >&2
    fail=1
  fi
done

if ! grep -q 'sh scripts/site-numbers' .github/workflows/pages.yml; then
  echo "site-numbers: the build of the site does not run scripts/site-numbers: the deploy would publish the numbers of the author's last commit" >&2
  fail=1
fi
if ! grep -q '"waves/\*\*"' .github/workflows/pages.yml; then
  echo "site-numbers: the build of the site does not run when the waves move: a wave that lands without touching site/ would leave the share stale until the next touch" >&2
  fail=1
fi

# --- 5. the verdict ---------------------------------------------------------

echo "site-numbers: $fixed_through of $fixed_total waves since i12 are made through Yeah ($fixed_share%); $claims claims; $tests unit tests; the regions of 3 pages carry the tree"

if [ "$fail" -ne 0 ]; then
  exit 1
fi
exit 0

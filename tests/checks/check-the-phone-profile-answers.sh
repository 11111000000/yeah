#!/usr/bin/env bash
# check-the-phone-profile-answers.sh — the phone profile leg of the stand.
#
# The phone clothes live in yeah-mobile (the routing rule of
# AGENTS-MOBILE.md); this leg is the stand's thin reach into that
# repository: it runs `scripts/check-phone-emacs.sh 31' there, the
# canary of the claim `the-phone-clothes-answer-on-the-emacs-of-the-phone'.
# It asserts nothing of its own — the proof stays with the mobile claim.
#
# The repository is named by YEAH_MOBILE_REPO, or found at the sibling
# checkout ../yeah-mobile, or at /home/az/Projects/yeah-mobile. Without
# it the leg is blocked (2), never pass: a phone profile nobody can run
# is not a green phone profile.
#
# Exit codes: 0 — the phone clothes answer; 1 — they do not; 2 — blocked
# (the yeah-mobile checkout is not here).

set -u

repo="${YEAH_MOBILE_REPO:-}"
if [ -z "$repo" ]; then
  for cand in "$(cd "$(dirname "$0")/../../.." 2>/dev/null && pwd)/../yeah-mobile" \
              "/home/az/Projects/yeah-mobile"; do
    if [ -x "$cand/scripts/check-phone-emacs.sh" ]; then
      repo="$cand"
      break
    fi
  done
fi

if [ -z "$repo" ] || [ ! -x "$repo/scripts/check-phone-emacs.sh" ]; then
  echo "phone-profile: the yeah-mobile checkout is not here (YEAH_MOBILE_REPO, ../yeah-mobile) — blocked" >&2
  exit 2
fi

cd "$repo" || exit 2
./scripts/check-phone-emacs.sh 31
rc=$?
exit "$rc"

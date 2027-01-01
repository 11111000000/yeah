#!/usr/bin/env bash
# check-the-wave-allocator-skips-claimed-numbers.sh --- the allocator skips numbers claimed off-tree -*- no-byte-compile -*-
#
# Wave i334: two collisions of 2027-01-01 -- the changelog of v0.24.0
# claimed i326 with no wave file anywhere (the allocator answered 326),
# and a worktree that had branched before i332 landed answered i332
# still free.  The allocator now counts five sources: the working
# tree, the stubs of every local branch, origin/main's tree, the main
# working tree, and the numbers CHANGELOG.md claims (a range claims
# every number in it).
#
# The fixture: a sandbox repo whose working tree holds i320 only,
# whose origin/main's tree holds i326, and whose CHANGELOG claims
# "Waves i313-i326" -- the allocator must answer 327, past every
# claim.  The branch that held i326 is deleted after its commit
# entered the origin ref: the scenario is a branch pushed and
# deleted, whose claim survives in the origin tree.
#
# Control (must answer exit 1, executed by hand and recorded in
# waves/wave-i334.json): blind the changelog scan and the origin scan
# with
#   sed -i 's/grep -oiE/false: #/; s/ls-tree -r --name-only origin.main/false: #/' \
#     scripts/lib/wave-next.sh
# -- the allocator then answers a taken number (321), and the check
# fails by its own assertion.  Restore from git after the run.
#
# Exit codes: 0 -- the allocator skips every claim; 1 -- it answered
# a taken number.

set -u
failures=""
here="$(cd "$(dirname "$0")" && pwd)"
script="$here/../../scripts/lib/wave-next.sh"

root="$(mktemp -d)"
git -C "$root" init -q
mkdir -p "$root/waves"
echo '{}' > "$root/waves/wave-i320.json"
printf '## v0.24.0\n\n- the gate repairs before the release (waves i313-i326)\n' > "$root/CHANGELOG.md"
git -C "$root" add -A
git -C "$root" -c user.email=check@yeah -c user.name=check commit -qm "fixture: i320 and the changelog claim"
base="$(git -C "$root" symbolic-ref --short HEAD 2>/dev/null || echo main)"
git -C "$root" checkout -qb gone
echo '{}' > "$root/waves/wave-i326.json"
git -C "$root" add -A
git -C "$root" -c user.email=check@yeah -c user.name=check commit -qm "fixture: i326 on the origin tree"
git -C "$root" update-ref refs/remotes/origin/main HEAD
git -C "$root" checkout -q "$base"
git -C "$root" branch -qD gone

next="$(sh "$script" "$root" 2>/dev/null)"
if [ "$next" != "327" ]; then
  failures="the allocator answered '$next', not 327: the changelog range and the origin claim were not skipped$failures"
fi

rm -rf "$root"

if [ -n "$failures" ]; then
  printf 'skips-claimed: %s\n' "$failures"
  exit 1
fi
echo "skips-claimed: the allocator skips the changelog range, the origin claim, and the working tree"

#!/usr/bin/env bash
# check-worktree-seed-carries-evidence.sh — a fresh worktree inherits the evidence
#
# `.math/' is gitignored, so `git worktree add' writes no evidence and the
# map step of the gate answers 3 ("claims need a fresh check") until a
# coordinator copies the trail by hand — verified 2026-12-29, and wave
# i291 made the copy the command `scripts/dev worktree-seed'.  This check
# walks the road of the wave on a real fresh worktree of the repository:
# the evidence is absent there, the command seeds it byte-identical to
# the main checkout's, a second seeding keeps a file the worktree holds
# on its own, and --force replaces it as told.
#
# Exit codes: 0 — the seed carried the evidence; 1 — it did not (a real
# assertion, never a crash); 2 — blocked: no git, no temporary directory,
# or the main checkout holds no evidence to seed from.

set -u

root="$(cd "$(dirname "$0")/../.." && pwd)"

fail() {
  echo "worktree-seed: $1" >&2
  exit 1
}

block() {
  echo "worktree-seed: $1" >&2
  exit 2
}

command -v git >/dev/null 2>&1 || block "git is not on PATH"
common_dir="$(git -C "$root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" ||
  block "git cannot name the common directory of $root"
main_checkout="${common_dir%/.git}"
src="$main_checkout/.math/v7"
[ -f "$src/evidence.jsonl" ] || block "the main checkout holds no evidence to seed from ($src)"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/yeah-seed-check.XXXXXX")" || block "cannot make a temporary directory"
wt="$tmp/wt"
sweep() {
  # The worktree leaves the tree even on failure: a registered ghost of
  # a temporary directory is a second tree every later wave-next and
  # every gate walk would see.
  git -C "$root" worktree remove --force "$wt" 2>/dev/null
  git -C "$root" worktree prune 2>/dev/null
  rm -rf "$tmp"
}
trap sweep EXIT

git -C "$root" worktree add --detach "$wt" HEAD >/dev/null 2>&1 ||
  block "cannot add a temporary worktree at $wt"

# The premise of the wave: a fresh worktree holds no evidence.  Without
# it the check would measure nothing and pass on the worktree's own.
[ ! -e "$wt/.math/v7/evidence.jsonl" ] ||
  fail "the fresh worktree already holds evidence: the premise of the check is gone"

# The command runs as a worktree would run it: from the worktree's own
# root.  The implementation under test is scripts/dev of this tree —
# the worktree copy of it may be a commit that predates the command.
( cd "$wt" && "$root/scripts/dev" worktree-seed ) >"$tmp/seed.log" 2>&1 ||
  fail "scripts/dev worktree-seed exited non-zero: $(cat "$tmp/seed.log")"

for name in evidence.jsonl runs.jsonl; do
  [ -f "$wt/.math/v7/$name" ] ||
    fail "worktree-seed did not seed $name into the fresh worktree"
  cmp -s "$src/$name" "$wt/.math/v7/$name" ||
    fail "$name is not byte-identical to the main checkout's"
done

# The refusal to overwrite: a stale file the worktree holds on its own
# stays stale, because a silent overwrite would rewrite evidence this
# tree has bound.  --force names the replacement and does it.
printf 'stale\n' >>"$wt/.math/v7/runs.jsonl"
( cd "$wt" && "$root/scripts/dev" worktree-seed ) >"$tmp/again.log" 2>&1 ||
  fail "the second seeding exited non-zero: $(cat "$tmp/again.log")"
if cmp -s "$src/runs.jsonl" "$wt/.math/v7/runs.jsonl"; then
  fail "the second seeding overwrote the file it was told to keep"
fi
( cd "$wt" && "$root/scripts/dev" worktree-seed --force ) >"$tmp/force.log" 2>&1 ||
  fail "the forced seeding exited non-zero: $(cat "$tmp/force.log")"
cmp -s "$src/runs.jsonl" "$wt/.math/v7/runs.jsonl" ||
  fail "--force did not replace runs.jsonl with the main checkout's"

echo "worktree-seed: a fresh worktree inherits the evidence byte-identical; the reseed keeps, --force replaces"
exit 0

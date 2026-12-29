#!/usr/bin/env bash
# check-the-system-stand-composes-every-surface.sh — canary for the claim
# `the-system-stand-composes-every-surface`.
#
# The subject is the COMPOSITION, not the legs: every leg is an existing
# check with its own claim. This canary proves the machinery of the stand
# with cheap controlled legs, in under two seconds (the speed contract):
#
#   1. the default leg table names every required surface (--list);
#   2. a leg's verdict propagates to the stand's verdict (red leg -> red
#      stand, unknown leg -> unknown stand, never pass);
#   3. every leg prices itself (wall and RSS land in the manifest);
#   4. the manifest holds the record (tree, started, legs).
#
# The control of the claim drops a surface from the default table; the
# --list assertion then fails by a real assertion, not by a crash.
#
# Exit codes: 0 — the composition holds; 1 — it does not; 2 — blocked.

set -u

cd "$(dirname "$0")/../.." || exit 2
[ -x scripts/dev ] || exit 2

failures=0
fail() { echo "system-stand: $1" >&2; failures=1; }

tmp="$(mktemp -d "${TMPDIR:-/tmp}/yeah-system-stand-XXXXXX")" || exit 2
trap 'rm -rf "$tmp"' EXIT

# --- 1. the default table names every surface ------------------------------

list="$(./scripts/dev system --list 2>"$tmp/list.err")"
list_rc=$?
if [ "$list_rc" -ne 0 ]; then
  fail "--list answered $list_rc: $(cat "$tmp/list.err")"
fi
for s in screens plugin acp mcp bridge pixel; do
  printf '%s\n' "$list" | awk -F'\t' -v s="$s" '$2==s{found=1} END{exit !found}' ||
    fail "the default table names no leg of the surface $s"
done

# --- controlled legs --------------------------------------------------------

mkdir -p "$tmp/legs"
printf '#!/usr/bin/env bash\nexit 0\n' > "$tmp/legs/good.sh"
printf '#!/usr/bin/env bash\nexit 1\n' > "$tmp/legs/bad.sh"
printf '#!/usr/bin/env bash\nexit 3\n' > "$tmp/legs/unk.sh"
printf 'good\tscreens\t%s/legs/good.sh\n' "$tmp" > "$tmp/table.tsv"
printf 'bad\tplugin\t%s/legs/bad.sh\n' "$tmp" >> "$tmp/table.tsv"
printf 'unk\tacp\t%s/legs/unk.sh\n' "$tmp" >> "$tmp/table.tsv"

run_stand() {
  YEAH_SYSTEM_LEGS_FILE="$tmp/table.tsv" ./scripts/dev system "$@"
}

# --- 2. verdict propagation -------------------------------------------------

run_stand --legs good,bad --out "$tmp/red" >"$tmp/red.out" 2>&1
rc=$?
[ "$rc" -eq 1 ] || fail "a red leg gave the stand verdict $rc, not 1"
grep -q '"verdict": 1' "$tmp/red/manifest.json" || fail "the manifest of a red run says not verdict 1"
grep -q '"name":"bad"[^}]*"exit":1' "$tmp/red/manifest.json" || fail "the manifest names not the red leg with exit 1"
grep -q '"name":"good"[^}]*"exit":0' "$tmp/red/manifest.json" || fail "the manifest names not the green leg with exit 0"

run_stand --legs good --out "$tmp/green" >"$tmp/green.out" 2>&1
rc=$?
[ "$rc" -eq 0 ] || fail "a green leg gave the stand verdict $rc, not 0"
grep -q '"verdict": 0' "$tmp/green/manifest.json" || fail "the manifest of a green run says not verdict 0"

run_stand --legs unk --out "$tmp/unk" >"$tmp/unk.out" 2>&1
rc=$?
[ "$rc" -eq 3 ] || fail "an unknown leg gave the stand verdict $rc, not 3 (unknown is not pass)"
grep -q '"verdict": 3' "$tmp/unk/manifest.json" || fail "the manifest of an unknown run says not verdict 3"

# --- 3. self-pricing --------------------------------------------------------

grep -q '"name":"good"[^}]*"wall_s":[0-9]' "$tmp/green/manifest.json" ||
  fail "the manifest carries no wall time of the leg"
grep -q '"name":"good"[^}]*"max_rss_kb":[0-9]' "$tmp/green/manifest.json" ||
  fail "the manifest carries no RSS of the leg (the stand prices itself)"

# --- 4. the record ----------------------------------------------------------

grep -q '"tree":' "$tmp/green/manifest.json" || fail "the manifest names not the tree"
grep -q '"started":' "$tmp/green/manifest.json" || fail "the manifest names not the start"
[ -f "$tmp/green/legs/good.log" ] || fail "the leg log is not in the artifact directory"

if [ "$failures" -ne 0 ]; then
  exit 1
fi
echo "system-stand: the composition names every surface, propagates verdicts, prices every leg"
exit 0

#!/usr/bin/env bash
# scripts/lib/system.sh — the system stand: one command, every surface.
#
#   scripts/dev system [--out DIR] [--legs a,b,c] [--quick] [--live] [--list]
#
# The stand composes the existing checks of every surface into one run
# and one artifact directory. It is not a second engine: every leg is a
# check that already owns its claim, run through `scripts/dev check`
# (the same timeout, life socket and configuration isolation as any
# other check). The new code is the composition: the leg table, the
# propagation of verdicts, the self-pricing of every leg, the manifest.
#
# It is an on-demand instrument (the speed contract, DEBUG-LOOP-DESIGN
# §16): run it to debug an incident or before a release, never per
# merge. The merge gate stays gate-fast; a claim pays only when touched.
#
# Modes:
#   --list        print the leg table and assert it names every required
#                 surface; run nothing.
#   --legs a,b,c  run only the named legs.
#   --quick       skip the heavy legs (mcp, pixel) for interactive work.
#   --live        add the live service-path leg (needs YEAH_TEST_KEY,
#                 YEAH_TEST_HOST, YEAH_TEST_MODEL and gptel; without them
#                 the leg is blocked and the stand answers unknown).
#   --out DIR     the artifact directory (default tests/artifacts/system-<ts>).
#
# The leg table can be overridden with YEAH_SYSTEM_LEGS_FILE (a TSV of
# name<TAB>surface<TAB>checkfile) so the canary of the composition can
# drive cheap controlled legs through the same machinery.
#
# Verdict: 0 every leg green; 1 a leg red or the table incomplete;
# 2 usage; 3 a leg blocked/unknown/over its limit. Unknown is not pass.

set -u

system_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
root_dir="$(cd "$system_dir/.." && pwd)"

# The surfaces a full stand must name. A table that drops one is a
# broken composition, and --list says so.
REQUIRED_SURFACES="screens plugin acp mcp bridge pixel"

# name<TAB>surface<TAB>checkfile
default_legs() {
  printf 'screens\tscreens\ttests/checks/check-every-screen-opens.el\n'
  printf 'plugin\tplugin\ttests/checks/check-the-plugin-talks-to-the-core-over-the-socket.sh\n'
  printf 'acp\tacp\ttests/checks/check-wire-permission.el\n'
  printf 'mcp\tmcp\ttests/checks/check-the-mcp-servers-of-a-session-speak-http.el\n'
  printf 'bridge\tbridge\ttests/checks/check-bridge-live-server.el\n'
  printf 'pixel\tpixel\ttests/pixel/check-interface-is-seen.sh\n'
}

leg_table() {
  if [ -n "${YEAH_SYSTEM_LEGS_FILE:-}" ]; then
    cat "$YEAH_SYSTEM_LEGS_FILE"
  else
    default_legs
  fi
}

usage() {
  echo "scripts/dev system: usage: system [--out DIR] [--legs a,b,c] [--quick] [--live] [--profile desktop|phone] [--list]" >&2
  exit 2
}

out=""
legs=""
quick=0
live=0
list=0
profile=desktop
while [ $# -gt 0 ]; do
  case "$1" in
    --out) [ $# -ge 2 ] || usage; out="$2"; shift 2 ;;
    --legs) [ $# -ge 2 ] || usage; legs="$2"; shift 2 ;;
    --quick) quick=1; shift ;;
    --live) live=1; shift ;;
    --profile) [ $# -ge 2 ] || usage; profile="$2"; shift 2 ;;
    --list) list=1; shift ;;
    *) usage ;;
  esac
done

case "$profile" in
  desktop|phone) ;;
  *) echo "system: unknown profile: $profile (desktop or phone)" >&2; exit 2 ;;
esac

cd "$root_dir" || exit 2

# --- the table and its completeness ----------------------------------------

table="$(leg_table)"
if [ -z "$table" ]; then
  echo "system: the leg table is empty" >&2
  exit 1
fi

surfaces="$(printf '%s\n' "$table" | awk -F'\t' '{print $2}' | sort -u | tr '\n' ' ')"
missing=""
for s in $REQUIRED_SURFACES; do
  case " $surfaces " in
    *" $s "*) ;;
    *) missing="$missing $s" ;;
  esac
done

if [ "$list" -eq 1 ]; then
  printf '%s\n' "$table"
  if [ -n "$missing" ]; then
    echo "system: the table names not every surface:$missing" >&2
    exit 1
  fi
  # The override table of a canary need not name every surface; the
  # default table must. Completeness is asserted on the default table.
  if [ -n "${YEAH_SYSTEM_LEGS_FILE:-}" ]; then
    exit 0
  fi
  exit 0
fi

if [ -z "${YEAH_SYSTEM_LEGS_FILE:-}" ] && [ -z "$legs" ] && [ "$quick" -eq 0 ] && [ -n "$missing" ]; then
  echo "system: the table names not every surface:$missing" >&2
  exit 1
fi

# --- select the legs --------------------------------------------------------

selected=""
while IFS="$(printf '\t')" read -r name surface file; do
  [ -n "$name" ] || continue
  if [ -n "$legs" ]; then
    case ",$legs," in
      *",$name,"*) ;;
      *) continue ;;
    esac
  fi
  if [ "$quick" -eq 1 ]; then
    case "$name" in mcp|pixel) continue ;; esac
  fi
  selected="$selected$name"$'\t'"$surface"$'\t'"$file"$'\n'
done <<EOF
$table
EOF

if [ "$live" -eq 1 ]; then
  selected="$selected""live"$'\t'"live"$'\t'"tests/live/live-service-path.el"$'\n'
fi

if [ "$profile" = phone ]; then
  selected="$selected""phone"$'\t'"phone"$'\t'"tests/checks/check-the-phone-profile-answers.sh"$'\n'
fi

if [ -z "$selected" ]; then
  echo "system: no leg selected" >&2
  exit 2
fi

# --- the artifact directory -------------------------------------------------

if [ -z "$out" ]; then
  out="tests/artifacts/system-$(date -u +%Y%m%d-%H%M%S)"
fi
mkdir -p "$out/legs" || exit 2

time_bin="$(command -v time 2>/dev/null || true)"
limit="${YEAH_CHECK_TIMEOUT:-120}"
sha="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

manifest_legs=""
verdict=0
red=0
unknown=0

while IFS="$(printf '\t')" read -r name surface file; do
  [ -n "$name" ] || continue
  log="$out/legs/$name.log"
  pricing="$out/legs/$name.time"
  before="$(date +%s.%N)"
  if [ -n "$time_bin" ]; then
    "$time_bin" -v -o "$pricing" "$system_dir/dev" check "$file" >"$log" 2>&1
    rc=$?
    rss="$(awk '/Maximum resident set size/{print $6}' "$pricing" 2>/dev/null || true)"
  else
    "$system_dir/dev" check "$file" >"$log" 2>&1
    rc=$?
    rss=""
  fi
  after="$(date +%s.%N)"
  wall="$(awk -v s="$before" -v e="$after" 'BEGIN{printf "%.1f", e-s}')"
  [ -n "$rss" ] || rss="null"
  case "$rc" in
    0) status=green ;;
    1) status=red; red=1 ;;
    *) status=unknown; unknown=1 ;;
  esac
  echo "system: $name ($surface) $status exit=$rc wall=${wall}s rss=${rss}kB"
  entry="$(printf '{"name":"%s","surface":"%s","file":"%s","exit":%d,"status":"%s","wall_s":%s,"max_rss_kb":%s,"log":"legs/%s.log"}' \
    "$name" "$surface" "$file" "$rc" "$status" "$wall" "$rss" "$name")"
  if [ -n "$manifest_legs" ]; then
    manifest_legs="$manifest_legs,$entry"
  else
    manifest_legs="$entry"
  fi
done <<EOF
$selected
EOF

if [ "$red" -eq 1 ]; then
  verdict=1
elif [ "$unknown" -eq 1 ]; then
  verdict=3
fi

cat > "$out/manifest.json" <<EOF
{
  "started": "$started",
  "tree": "$sha",
  "mode": "$([ -n "$legs" ] && echo legs || ([ "$quick" -eq 1 ] && echo quick || echo full))",
  "live": $([ "$live" -eq 1 ] && echo true || echo false),
  "profile": "$profile",
  "verdict": $verdict,
  "legs": [$manifest_legs]
}
EOF

echo "system: verdict $verdict, manifest $out/manifest.json"
exit "$verdict"

#!/usr/bin/env bash
# check-the-station-tmp-is-protected.sh — a runner checks the station's tmp
#
# The sandbox of the station leaves an empty /tmp/.git beside /tmp/.agents
# (born 2026-12-24 19:44:34, the same millisecond as the .agents and .codex
# of the workspace).  A temporary directory under /tmp is then a repository
# of its own: `project-current' answers (vc Git "/tmp/") for any temporary
# directory and yeah-compose-completion-offers-files-and-buffers-after-at
# answers red on main itself.
#
# The runner checks the station before its children run: TMPDIR that is
# unset or under /tmp is replaced by a private directory of the person's
# cache (`scripts/lib/station.sh'), and a TMPDIR the caller chose outside
# /tmp is kept.
#
# Control: the sed that deletes the `/tmp' branch of station_tmp turns this
# check red -- a runner would send its children into the stray repository.

set -u
cd "$(dirname "$0")/../.."
lib=scripts/lib/station.sh
[ -f "$lib" ] || { echo "the station lib is missing: $lib"; exit 1; }

# The work area of this check lives outside /tmp on purpose: the paths it
# passes as "a TMPDIR the caller chose" must not be under /tmp themselves,
# and the private directory the function builds must be out of the reach of
# the stray repository.
work="$(mktemp -d "${YEAH_STATION_TMPDIR:-${HOME:-/tmp}}/.cache/yeah-station-tmp-check-XXXXXX")"
mkdir -p "$work/home"
cleanup() { rm -rf "$work"; }
trap cleanup EXIT

# Run station_tmp with HOME inside the work area and the given TMPDIR;
# print the TMPDIR the function leaves behind.
leave_tmp() {
  local home="$1" tmpdir="$2"
  if [ -n "$tmpdir" ]; then
    env HOME="$home" TMPDIR="$tmpdir" bash -c \
      '. scripts/lib/station.sh; station_tmp; printf "%s" "${TMPDIR:-}"'
  else
    env -u TMPDIR HOME="$home" bash -c \
      '. scripts/lib/station.sh; station_tmp; printf "%s" "${TMPDIR:-}"'
  fi
}

fail=0

# Unset, /tmp and anything under /tmp are replaced by the private
# directory of the person's cache.
kept="$(leave_tmp "$work/home" "")"
case "$kept" in
  "$work/home"/.cache/yeah/tmp) ;;
  *) echo "an unset TMPDIR stayed '$kept'"; fail=1 ;;
esac
kept="$(leave_tmp "$work/home" /tmp)"
case "$kept" in
  "$work/home"/.cache/yeah/tmp) ;;
  *) echo "TMPDIR=/tmp stayed '$kept'"; fail=1 ;;
esac
kept="$(leave_tmp "$work/home" /tmp/yeah-deep)"
case "$kept" in
  "$work/home"/.cache/yeah/tmp) ;;
  *) echo "TMPDIR=/tmp/yeah-deep stayed '$kept'"; fail=1 ;;
esac

# A TMPDIR the caller chose outside /tmp is the caller's.
kept="$(leave_tmp "$work/home" "$work/elsewhere")"
[ "$kept" = "$work/elsewhere" ] || { echo "a chosen TMPDIR was replaced: $kept"; fail=1; }

# When the private directory cannot be created, the caller's TMPDIR stays:
# a silent failure would send the children into a directory nobody made.
kept="$(env -u YEAH_STATION_TMPDIR TMPDIR=/tmp/yeah-deep bash -c \
         'HOME=/no/such/place; export HOME;
          . scripts/lib/station.sh; station_tmp; printf "%s" "${TMPDIR:-}"')"
[ "$kept" = "/tmp/yeah-deep" ] || { echo "a failed replacement invented '$kept'"; fail=1; }

# The end to end: with the stray repository on the station, the compose
# suite runs green through a runner that protects the station, although the
# caller asked for TMPDIR=/tmp.
if [ -e /tmp/.git ]; then
  if TMPDIR=/tmp ./scripts/dev ert tests/unit/test-yeah-compose.el \
       > "$work/compose.out" 2>&1; then
    :
  else
    sed -n '1,8p' "$work/compose.out"
    echo "the compose suite is red with TMPDIR=/tmp: the runner did not protect the station"
    fail=1
  fi
else
  echo "no stray /tmp/.git on this station: the end to end is advisory here"
fi

if [ "$fail" -ne 0 ]; then
  echo "bind: a runner must check the station before its children run"
fi
exit "$fail"

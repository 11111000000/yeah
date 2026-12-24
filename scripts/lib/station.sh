# scripts/lib/station.sh — the type of the station's temporary directory.
#
# The sandbox of this station leaves an empty /tmp/.git beside /tmp/.agents
# (born 2026-12-24 19:44:34, the same millisecond as the .agents and .codex
# of the workspace).  A temporary directory under /tmp is then inside a
# repository of its own: `project-current' answers (vc Git "/tmp/") for any
# temporary directory, `git ls-files' exits 128 in it, and the unit suite
# answered 986 of 987 on a green tree -- the one red being
# yeah-compose-completion-offers-files-and-buffers-after-at, reproduced on
# main itself before this diff.
#
# A runner that sources this file checks the station before its children
# run: TMPDIR that is unset or under /tmp is replaced by a private
# directory of the person's cache, outside the reach of the stray
# repository, and a TMPDIR the caller chose outside /tmp is kept.  When the
# private directory cannot be created, the caller's TMPDIR stays: the
# station's default is worse only when the replacement is real.
#
# YEAH_STATION_TMPDIR names a private directory instead of the default
# $HOME/.cache/yeah/tmp.

station_tmp() {
  case "${TMPDIR:-}" in
    ""|/tmp|/tmp/|/tmp/*)
      local candidate="${YEAH_STATION_TMPDIR:-${HOME:+$HOME/.cache/yeah/tmp}}"
      if [ -n "$candidate" ] && mkdir -p "$candidate" 2>/dev/null; then
        TMPDIR="$candidate"
        export TMPDIR
      fi
      ;;
  esac
}

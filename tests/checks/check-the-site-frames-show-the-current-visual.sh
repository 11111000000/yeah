#!/usr/bin/env bash
# check-the-site-frames-show-the-current-visual.sh -- canary for the claim
# `the-site-frames-show-the-current-visual'.
#
# The claim: the frames of the site are not older than the code that
# renders what they show.  The visual language of the transcript lives in
# `lib/yeah-journal.el', `lib/yeah-approval-ui.el', `lib/yeah-faces.el'
# and `lib/yeah-compose.el'; a commit that touches any of them makes the
# frames of the site a picture of a visual the code no longer carries.
# The honest verdict is the pair of clocks: the time of the last commit
# that touched the rendering, and the newest mtime of the frames
# (`site/assets/screenshots/0[1-8]*.png', written by
# `scripts/demo-session-screenshots.sh').
#
# The control bites by construction: the canary copies a frame to a
# temporary directory, stamps it older than the rendering, and requires
# the same verdict to call the defect by name.  A comparison that cannot
# see an old frame is a comment.
#
# Exit codes: 0 -- the frames are at least as new as the rendering; 1 --
# they are not, or the verdict cannot be computed.

set -u
cd "$(dirname "$0")/../.." || exit 2

RENDER_FILES=(lib/yeah-journal.el lib/yeah-approval-ui.el lib/yeah-faces.el lib/yeah-compose.el)

render-time() {
  git log -1 --format=%ct -- "${RENDER_FILES[@]}"
}

verdict() {
  # verdict RENDER_TIME FRAMES_DIR -- 0 when the newest frame in the
  # directory is at least as new as RENDER_TIME.
  local render_time="$1" dir="$2" frame newest=0 mtime
  for frame in "$dir"/0[1-8]*.png; do
    [ -e "$frame" ] || continue
    mtime=$(stat -c %Y "$frame")
    [ "$mtime" -gt "$newest" ] && newest=$mtime
  done
  [ "$newest" -eq 0 ] && return 1
  [ "$render_time" -le "$newest" ]
}

render_time=$(render-time)
case "$render_time" in
  ''|*[!0-9]*) echo "frames: the time of the rendering cannot be read from git"; exit 1 ;;
esac

# --- the control: an artificially old frame must be called by name ---
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/site"
cp site/assets/screenshots/01-clean-emacs.png "$TMP/site/" 2>/dev/null
touch -d "@$((render_time - 3600))" "$TMP/site/01-clean-emacs.png"
if verdict "$render_time" "$TMP/site" 2>/dev/null; then
  echo "frames: the control did not bite -- an old frame passed"
  exit 1
fi

# --- the real verdict ---
if verdict "$render_time" site/assets/screenshots; then
  echo "frames: the frames of the site are as new as the rendering"
  exit 0
fi
echo "frames: the frames of the site are older than the rendering -- re-run scripts/demo-session-screenshots.sh"
exit 1

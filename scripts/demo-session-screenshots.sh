#!/usr/bin/env bash
# Demonstration: a "typical user" following the site instructions, opening
# Yeah inside a fresh project, and asking it to build a simple website.
# Every stage is captured as a screenshot from Xvfb.
#
# What it needs on the host:
#   Xvfb, ImageMagick `import`, chromium (headless, for the last frame),
#   emacs 30.2 with gptel and yeah on the load path, an API key the
#   backend of gptel can use (read from the environment).
#
# What it writes into $DEMO:
#   home/    a throwaway HOME with the init.el of a "typical user"
#   project/ the project the agent builds the site in
#   screens/ the captured frames
#
# The frames that land on the site live in site/assets/screenshots/; this
# script writes them into $DEMO/screens and a person copies the useful ones.
set -euo pipefail

# The tools the demo needs.  A missing tool must say which one, not die
# with the silent 127 of a name the PATH of this shell does not carry.
EMACS_BIN=${EMACS:-}
if [ -z "$EMACS_BIN" ]; then
  if command -v emacs >/dev/null 2>&1; then
    EMACS_BIN=emacs
  elif [ -x "$HOME/.nix-profile/bin/emacs" ]; then
    # The same resolution lib/yeah-service.el does: a profile store keeps the
    # editor out of the PATH of a plain shell, and the service still finds it.
    EMACS_BIN=$HOME/.nix-profile/bin/emacs
  else
    EMACS_BIN=emacs
  fi
fi
EMACSCLIENT=$(
  if command -v emacsclient >/dev/null 2>&1; then
    command -v emacsclient
  else
    # emacsclient usually ships beside emacs; a profile store keeps it there
    # when PATH only carries the profile's bin of the editor itself.
    for candidate in "$(command -v "$EMACS_BIN" 2>/dev/null || true)"/../emacsclient \
                      "$HOME/.nix-profile/bin/emacsclient" \
                      /run/current-system/sw/bin/emacsclient; do
      if [ -n "$candidate" ] && [ -x "$candidate" ]; then
        echo "$candidate"
        break
      fi
    done
  fi
)
need() {
  command -v "$1" >/dev/null 2>&1 || { echo "missing tool: $1 (needed by the demo)"; exit 2; }
}
need Xvfb
need import
need chromium
[ -x "$(command -v "$EMACS_BIN" 2>/dev/null || true)" ] \
  || { echo "missing tool: emacs (looked in PATH, \$EMACS, ~/.nix-profile/bin)"; exit 2; }
[ -n "$EMACSCLIENT" ] && [ -x "$EMACSCLIENT" ] \
  || { echo "missing tool: emacsclient (looked beside $EMACS_BIN, ~/.nix-profile/bin, /run/current-system/sw/bin)"; exit 2; }

DEMO=/tmp/yeah-demo
HOME_DIR=$DEMO/home
PROJECT=$DEMO/project
SHOTS=$DEMO/screens
DISPLAY_NUM=:99

mkdir -p "$HOME_DIR" "$PROJECT" "$SHOTS"
find "$SHOTS" -name "*.png" -delete 2>/dev/null || true

# A run starts where a person starts: the project holds only the seed
# files, and Yeah keeps no sessions of earlier runs.  Without this the
# agent finds last run's files on disk, verifies them and finishes
# without ever writing -- and the approval frame never happens.
find "$PROJECT" -type f -not -name README.md -delete 2>/dev/null || true
find "$HOME_DIR/.local/share/yeah" -type f -delete 2>/dev/null || true
find "$HOME_DIR/.emacs.d/server" -type f -delete 2>/dev/null || true

export ZAI_API_KEY

# A small project tree the agent can build on.
cat > "$PROJECT/README.md" <<'EOF'
# Tiny site

A tiny landing page for the demo of the Yeah Emacs agent harness.
EOF

shot() {
  import -display $DISPLAY_NUM -window root "$SHOTS/$1.png"
  echo "shot: $1"
}

# --- 1. Xvfb ---
find /tmp/.X11-unix -name "X99" -delete 2>/dev/null || true
test -f /tmp/.X99-lock && python3 -c "
import os, sys
try:
    os.unlink('/tmp/.X99-lock')
except OSError:
    pass" || true
Xvfb $DISPLAY_NUM -screen 0 1440x900x24 -nolisten tcp > "$DEMO/xvfb.log" 2>&1 &
XVFB_PID=$!
sleep 4
if ! kill -0 $XVFB_PID 2>/dev/null; then
  echo "Xvfb failed to start:"; cat "$DEMO/xvfb.log"; exit 1
fi
trap 'kill $XVFB_PID 2>/dev/null || true' EXIT

# --- 2. Emacs on the virtual display ---
HOME=$HOME_DIR DISPLAY=$DISPLAY_NUM \
  "$EMACS_BIN" -Q -l "$HOME_DIR/init.el" \
        --eval "(progn (server-start) (setq default-directory \"$PROJECT\") (find-file \"$PROJECT/README.md\"))" \
  > "$DEMO/emacs.log" 2>&1 &
EMACS_PID=$!
sleep 5

# --- 3. Clean Emacs with the project open ---
shot "01-clean-emacs"

# --- 4. Open Yeah (attached placement, "build" profile) ---
# A fresh session opens the composer first (yeah-product-compose-on-open):
# frame 02 is the input affordance, not an empty transcript.
cat > "$DEMO/open-yeah.el" <<'EL'
(progn
  (let ((default-directory "/tmp/yeah-demo/project"))
    (yeah-product-open "/tmp/yeah-demo/project"
                       nil nil nil nil nil "build" nil))
  nil)
EL
HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/open-yeah.el")" >/dev/null 2>&1
sleep 5
shot "02-yeah-open"

# --- 5. Ask for a website ---
# The person would type this into the composer; the demo queues it
# through the same path the composer's send uses.
cat > "$DEMO/ask-switch.el" <<'EL'
(progn
  (let ((buffer (get-buffer "*Yeah: project*")))
    (when buffer
      (delete-other-windows)
      (switch-to-buffer buffer)))
  (let ((compose (get-buffer "*Yeah Compose*")))
    (when compose (kill-buffer compose)))
  nil)
EL
HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/ask-switch.el")" >/dev/null 2>&1
sleep 1
cat > "$DEMO/ask-yeah.el" <<'EL'
(progn
  (let ((buffer (get-buffer "*Yeah: project*"))
        (prompt (with-temp-buffer
                  (insert-file-contents "/tmp/yeah-demo/prompt.txt")
                  (buffer-string))))
    (when buffer
      (with-current-buffer buffer
        (yeah-product-ask prompt)
        (goto-char (point-max)))))
  nil)
EL
HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/ask-yeah.el")" >/dev/null 2>&1
sleep 3
shot "03-yeah-prompt"

# --- 6. Wait for the first write approval and capture it ---
# The turn of a fast model can reach the write in 10 s or in 60 s; the
# frame waits for a request the person has not answered yet -- an
# approval buffer whose `yeah-approval--decided' is still nil -- instead
# of guessing a moment.
# The state goes through a file: an eval result is echoed in the echo
# area of the frame, and a poll that answers every two seconds would
# paint "nonono..." across the picture.
cat > "$DEMO/pending.el" <<'EL'
(let ((a (get-buffer "*Yeah Approval*")))
  (with-temp-file "/tmp/yeah-demo/pending-state"
    (insert (if (and a (boundp 'yeah-approval--decided)
                     (not (buffer-local-value 'yeah-approval--decided a)))
                "pending"
              "no"))))
EL
approval_pending=false
for _ in $(seq 1 150); do
  sleep 2
  HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/pending.el")" >/dev/null 2>&1 || true
  state=$(cat "$DEMO/pending-state" 2>/dev/null || echo no)
  if [ "$state" = "pending" ]; then approval_pending=true; break; fi
done
cat > "$DEMO/approval-view.el" <<'EL'
(progn
  ;; One window with the session, then the approval beside it: the layout
  ;; a person sees when the harness asks for permission.
  (let ((b (get-buffer "*Yeah: project*")))
    (when b
      (delete-other-windows)
      (switch-to-buffer b)
      (goto-char (point-max))))
  (let ((a (get-buffer "*Yeah Approval*")))
    (when a
      (switch-to-buffer-other-window a)
      (goto-char (point-min)))))
EL
HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "
$(cat "$DEMO/approval-view.el")" >/dev/null 2>&1
sleep 2
shot "04-yeah-approval"
$approval_pending || echo "warning: no pending approval appeared; frame 04 shows the session as it is"

# Approve for the session (what a person does by pressing `s').
HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "
  (let ((a (get-buffer \"*Yeah Approval*\")))
    (when a
      (with-current-buffer a
        (yeah-approval-allow-session))))" >/dev/null 2>&1
sleep 2
shot "05-yeah-approved"

# --- 7. Snapshots while the turn keeps working ---
# One window only: the session buffer, at the end.  A second window left
# behind by the approval would duplicate the same buffer in both windows.
cat > "$DEMO/work-view.el" <<'EL'
(progn
  (let ((a (get-buffer "*Yeah Approval*")))
    (when a
      (with-current-buffer a
        (yeah-approval-allow-session))))
  (let ((b (get-buffer "*Yeah: project*")))
    (when b
      (delete-other-windows)
      (with-current-buffer b (goto-char (point-max)))
      (switch-to-buffer b))))
EL
for i in 06 07 08 09 10 11 12; do
  sleep 12
  HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/work-view.el")" >/dev/null 2>&1
  sleep 1
  shot "$i-yeah-work"
done

# --- 8. Side-by-side: Yeah buffer + the produced index.html ---
cat > "$DEMO/final-view.el" <<'EL'
(progn
  (let ((yeah (get-buffer "*Yeah: project*"))
        (html (ignore-errors (find-file-noselect "/tmp/yeah-demo/project/index.html"))))
    (when yeah (switch-to-buffer yeah))
    (delete-other-windows)
    (when html
      (split-window-right)
      (other-window 1)
      (switch-to-buffer html)
      (html-mode)
      (goto-char (point-min)))
    (when yeah
      (other-window 1)
      (switch-to-buffer yeah)
      (goto-char (point-max)))))
EL
HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/final-view.el")" >/dev/null 2>&1
sleep 3
shot "13-final"

# --- 9. The rendered site (Chromium, headless) ---
chromium --headless --disable-gpu --no-sandbox --window-size=1280,900 \
  --screenshot="$SHOTS/14-site-preview.png" \
  "file://$PROJECT/index.html" >/dev/null 2>&1
echo "shot: 14-site-preview"

kill $EMACS_PID 2>/dev/null || true
echo "done"

#!/usr/bin/env bash
# Demonstration: a "typical user" following the site instructions, opening
# Yeah inside a fresh project, and asking it to build an interactive page --
# a Conway's Game of Life in a single file.  Every stage is captured as a
# screenshot from Xvfb.
#
# What it needs on the host:
#   Xvfb, ImageMagick `import`, chromium (headless, for the last frame),
#   emacs 30.2 with gptel on the load path (the nix profile of the host
#   carries a compatible set), and ZAI_API_KEY in the environment.
#
# What it writes into $DEMO:
#   home/    a throwaway HOME with the init.el of a "typical user"
#   project/ the project the agent builds the page in
#   screens/ the captured frames
#
# The frames that land on the site live in site/assets/screenshots/; this
# script writes them into $DEMO/screens and a person copies the useful ones.
#
# The rule of the set: a frame shows two windows only when the two windows
# are two different things a person looks at together -- the composer and
# the session, the session and the approval, the journal and the produced
# file -- and one frame shows the whole layout the surfaces keep since
# wave i192: the sidebar, the journal and the composer of one screen.
# No frame splits one buffer into two windows.
set -euo pipefail

# The checkout under demonstration: the lib this script ships with, so the
# frames always show the code of the tree they were shot from.
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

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

# The throwaway tree of the demo is unique per run, so two runs -- or two
# agents -- cannot write into the same HOME, server or state files; the
# root is overrideable, because a person may want the same path twice.
DEMO="${YEAH_DEMO_ROOT:-$(mktemp -d /tmp/yeah-demo-XXXXXX)}"
export DEMO
HOME_DIR=$DEMO/home
PROJECT=$DEMO/project
SHOTS=$DEMO/screens
DISPLAY_NUM=:99
ELPA_DIR=$HOME/.nix-profile/share/emacs/site-lisp/elpa
# The gptel the service itself runs on: the newest gptel of the editor's
# elpa directory, the one that names its `gptel-version'.  Its directory
# alone goes on the load-path -- never the whole elpa tree, whose newest
# transient is compiled for Emacs 31 and dies on this editor.
GPTEL_DIR=$(ls -d "$HOME"/.emacs.d/elpa/gptel-* 2>/dev/null | sort | tail -1)
if [ -z "$GPTEL_DIR" ]; then
  echo "missing package: gptel (looked in ~/.emacs.d/elpa/gptel-*)"; exit 2
fi

mkdir -p "$HOME_DIR" "$PROJECT" "$SHOTS"
find "$SHOTS" -name "*.png" -delete 2>/dev/null || true

# A run starts where a person starts: the project holds only the seed
# file, and Yeah keeps no sessions of earlier runs.  Without this the
# agent finds last run's files on disk, verifies them and finishes
# without ever writing -- and the approval frame never happens.
find "$PROJECT" -type f -not -name README.md -delete 2>/dev/null || true
find "$HOME_DIR/.local/share/yeah" -type f -delete 2>/dev/null || true
find "$HOME_DIR/.emacs.d/server" -type f -delete 2>/dev/null || true

export ZAI_API_KEY

# A small project tree the agent can build on.
cat > "$PROJECT/README.md" <<'EOF'
# Tiny site

A playground for the demo of the Yeah Emacs agent harness.
EOF

# The task a person types into the composer: interesting enough to fill a
# journal (a plan, a write, a verification) and visual enough for the
# rendered frame to be worth looking at.
cat > "$DEMO/prompt.txt" <<'EOF'
Build an interactive Conway's Game of Life as a single index.html file in
this project. Dark background, a canvas grid of cells; click or drag on
the grid to toggle cells; buttons for Step, Run, Pause, Clear and Random;
a generation counter. Seed the grid with a glider so the page is alive on
load. No external libraries, no build step; keep the file small and
readable.
EOF

# The init of a "typical user": the packages (the compatible transient and
# friends of the profile of the editor, the newest gptel of the elpa
# directory -- -Q skips the site-start that would put them on the
# load-path, so the demo names the directories itself), then the checkout
# under demonstration, the model backend and a dark theme, nothing else.
# The key travels through the environment, never into the file.
cat > "$HOME_DIR/init.el" <<EL
(dolist (dir (directory-files "$ELPA_DIR" t "^[^.]+"))
  (when (file-directory-p dir)
    (add-to-list 'load-path dir)))
(add-to-list 'load-path "$GPTEL_DIR")
(add-to-list 'load-path "$REPO_ROOT/lib")
(require 'gptel)
(require 'gptel-openai)
(require 'yeah)
(load-theme 'modus-vivendi t)
(tool-bar-mode -1)
(push '(fullscreen . fullboth) default-frame-alist)
(setq gptel-backend
      (gptel-make-openai "Zai"
        :host "api.z.ai"
        :endpoint "/api/coding/paas/v4/chat/completions"
        :key (getenv "ZAI_API_KEY")
        :models '(glm-5.3-flash)))
(setq gptel-model 'glm-5.3-flash)
EL

shot() {
  # A moment before the frame: clear the echo area of the demo driver's
  # own noise (a person's next keystroke would do the same), then take
  # the whole screen.
  HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval '(message "")' >/dev/null 2>&1 || true
  sleep 1
  import -display $DISPLAY_NUM -window root "$SHOTS/$1.png"
  echo "shot: $1"
}

# --- 1. Xvfb ---
find /tmp/.X11-unix -name "X99" -delete 2>/dev/null || true
rm -f /tmp/.X99-lock || true
Xvfb $DISPLAY_NUM -screen 0 1440x900x24 -nolisten tcp > "$DEMO/xvfb.log" 2>&1 &
XVFB_PID=$!
# Wait for the display to be connectable, not merely started: a slowed
# Xvfb (a nice, a busy host) opens its socket late, and an editor born
# too early dies of "Cannot connect to X server" before the first frame.
for _ in $(seq 1 20); do
  [ -e "/tmp/.X11-unix/X99" ] && break
  sleep 1
done
[ -e "/tmp/.X11-unix/X99" ] || { echo "Xvfb never opened its socket:"; cat "$DEMO/xvfb.log"; exit 2; }
sleep 1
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

# --- 2b. The Emacs this script drives is the one it started ---
# A server that answers from another Emacs is a demonstration of the
# kernel of another day: the frames of 2026-12-08 were shot exactly so,
# from an Emacs that no longer ran the lib this script ships.  The
# verifier is the one implementation, in `scripts/lib/demo-verify.sh';
# the canary of the claim drives it with hostile fixtures.
source "$REPO_ROOT/scripts/lib/demo-verify.sh"
cat > "$DEMO/verify.el" <<EL
(progn
  (with-temp-file "$DEMO/verify"
    (insert (format "%s\t%s\t%s"
                    (locate-library "yeah-journal")
                    (and (fboundp 'yeah-journal--clock) t)
                    (emacs-pid))))
  nil)
EL
rm -f "$DEMO/verify"
for _ in $(seq 1 20); do
  HOME=$HOME_DIR "$EMACSCLIENT" --eval "$(cat "$DEMO/verify.el")" >/dev/null 2>&1 || true
  [ -s "$DEMO/verify" ] && break
  sleep 3
done
demo-verify "$DEMO/verify" "$EMACS_PID" "$REPO_ROOT/lib" || exit $?

# --- 3. Clean Emacs with the project open ---
shot "01-clean-emacs"

# --- 4. Open Yeah (attached placement, "build" profile) ---
# A fresh session opens the composer first (yeah-product-compose-on-open):
# frame 02 is the input affordance, not an empty transcript.
cat > "$DEMO/open-yeah.el" <<EL
(progn
  (let ((default-directory "$DEMO/project"))
    (yeah-product-open "$DEMO/project"
                       nil nil nil nil nil "build" nil))
  nil)
EL
HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/open-yeah.el")" >/dev/null 2>&1
sleep 5

# The person types into the composer: the text of the task, at the end of
# the empty draft, the way typed text lands.  The state goes through a
# file: an eval result is echoed in the echo area of the frame.
# The composer of a session is named by its id since wave i192
# (`*Yeah Compose: <id>*'), so the frame finds it by its mode, not by a
# name the layout outgrew.
cat > "$DEMO/type.el" <<EL
(progn
  (let ((c nil))
    (dolist (b (buffer-list))
      (when (and (null c)
                 (buffer-live-p b)
                 (with-current-buffer b
                   (derived-mode-p 'yeah-compose-mode)))
        (setq c b)))
    (if (not c)
        (with-temp-file "$DEMO/composer-state" (insert "none"))
      (with-current-buffer c
        (goto-char (point-max))
        (insert (with-temp-buffer
                  (insert-file-contents "$DEMO/prompt.txt")
                  (buffer-string)))
        (goto-char (point-max)))
      (with-temp-file "$DEMO/composer-state" (insert "open"))))
  nil)
EL
HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/type.el")" >/dev/null 2>&1
composer_state=$(cat "$DEMO/composer-state" 2>/dev/null || echo none)
if [ "$composer_state" = "open" ]; then
  # The composer beside the session: two different things on one screen.
  sleep 1
  shot "02-yeah-open"
else
  echo "warning: no composer appeared; frame 02 skipped"
fi

# --- 5. Send (what a person does with C-c C-c in the composer) ---
cat > "$DEMO/send.el" <<EL
(progn
  (let ((buffer (get-buffer "*Yeah: project*"))
        (compose nil))
    (dolist (b (buffer-list))
      (when (and (null compose)
                 (buffer-live-p b)
                 (with-current-buffer b
                   (derived-mode-p 'yeah-compose-mode)))
        (setq compose b)))
    (if compose
        (with-current-buffer compose (yeah-compose-send))
      ;; A composer that never opened: the ask command of the journal is
      ;; the path a person falls back to.
      (when buffer
        (with-current-buffer buffer
          (yeah-product-ask
           (with-temp-buffer
             (insert-file-contents "$DEMO/prompt.txt")
             (buffer-string)))
          (goto-char (point-max))))))
  ;; One window after the send: the composer is gone, and a window left
  ;; behind would only repeat the session buffer.
  (let ((buffer (get-buffer "*Yeah: project*")))
    (when buffer
      (delete-other-windows)
      (switch-to-buffer buffer)
      (goto-char (point-max))))
  ;; The bottom window of the sent composer goes with the send: the
  ;; journal is the whole screen again (the one owner of the geometry).
  (when (fboundp 'yeah-layout-hide-composer)
    (ignore-errors (yeah-layout-hide-composer)))
  nil)
EL
HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/send.el")" >/dev/null 2>&1
sleep 3
shot "03-yeah-prompt"

# --- 6. Wait for the first write approval and capture it ---
# The turn of a fast model can reach the write in 10 s or in 60 s; the
# frame waits for a request the person has not answered yet -- an
# approval buffer whose `yeah-approval--decided' is still nil -- instead
# of guessing a moment.
cat > "$DEMO/pending.el" <<EL
(let ((a (get-buffer "*Yeah Approval*")))
  (with-temp-file "$DEMO/pending-state"
    (insert (if (and a (boundp 'yeah-approval--decided)
                     (not (buffer-local-value 'yeah-approval--decided a)))
                "pending"
              "no"))))
EL
approval_pending=false
for _ in $(seq 1 270); do
  sleep 2
  HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/pending.el")" >/dev/null 2>&1 || true
  state=$(cat "$DEMO/pending-state" 2>/dev/null || echo no)
  if [ "$state" = "pending" ]; then approval_pending=true; break; fi
done
cat > "$DEMO/approval-view.el" <<EL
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
if ! $approval_pending; then
  echo "no pending approval appeared in nine minutes; the frames would lie -- stopping"
  exit 3
fi

# Approve for the session (what a person does by pressing `s').
HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "
  (let ((a (get-buffer \"*Yeah Approval*\")))
    (when a
      (with-current-buffer a
        (yeah-approval-allow-session))))" >/dev/null 2>&1

# The phase of the run travels through a file: the marker lives in the
# header line of the journal, and a poll that echoes its answer would
# paint itself into the picture.  The same eval also keeps one window:
# a window a tool leaves behind would split the frame for nothing.
cat > "$DEMO/poll.el" <<EL
(progn
  (let ((buffer (get-buffer "*Yeah: project*")))
    (when buffer
      (delete-other-windows)
      (switch-to-buffer buffer)
      (goto-char (point-max))))
  (let ((b (get-buffer "*Yeah: project*"))
        (a (get-buffer "*Yeah Approval*")))
    (with-temp-file "$DEMO/run-state"
      (insert
       (cond
        ((and a (boundp 'yeah-approval--decided)
              (not (buffer-local-value 'yeah-approval--decided a)))
         "pending-approval")
        ((not b) "no-session")
        (t
         ;; The state of the run is the state of the projection, not the
         ;; unevaluated :eval form of the header line: a format string
         ;; never says completed, and a poll that cannot see the end of
         ;; a run waits its whole timeout beside a finished session.
         ;; The projection carries the state as a symbol -- running,
         ;; completed -- and a symbol that meets string-match-p
         ;; answers "Wrong type argument: stringp" on every poll tick
         ;; -- the burst of errors the person watched in *Messages*.
         ;; The name of the state is the string the matches need.
         (let* ((state
                 (with-current-buffer b
                   (plist-get (plist-get (yeah-journal-view
                                          yeah-journal--current)
                                         :status)
                              :state)))
                (name (and state (format "%s" state))))
           (cond
            ((and name (string-match-p "running" name)) "running")
            ((and name (string-match-p "completed" name)) "completed")
            ((and name (string-match-p "failed" name)) "failed")
            ((and name (string-match-p "pending" name)) "running")
            (t "unknown"))))))))
  nil)
EL

# The person sits at the keyboard: every approval the harness asks for
# while the frames are being made, the person answers with `s' -- allow
# for the session -- the way frame 04 was answered.
answer_approval() {
  HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "
    (let ((a (get-buffer \"*Yeah Approval*\")))
      (when (and a (boundp 'yeah-approval--decided)
                 (not (buffer-local-value 'yeah-approval--decided a)))
        (with-current-buffer a
          (yeah-approval-allow-session))))" >/dev/null 2>&1 || true
}

# --- 7. After the approval: the run goes back to work ---
# The person answered frame 04, but the very next approval may already be
# waiting (a bash command right after the write): the person answers it
# the same way.  Frame 05 is the first moment the header says running
# again -- one window, the session only.
after_approval=false
for i in $(seq 1 90); do
  sleep 2
  HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/poll.el")" >/dev/null 2>&1 || true
  state=$(cat "$DEMO/run-state" 2>/dev/null || echo unknown)
  if [ "$state" = "pending-approval" ]; then answer_approval; fi
  if [ "$state" = "running" ] && [ "$i" -ge 3 ]; then
    sleep 1
    shot "05-yeah-approved"
    after_approval=true
    break
  fi
  if [ "$state" = "completed" ] || [ "$state" = "failed" ]; then
    break
  fi
done
$after_approval || echo "warning: no running moment after the approval; frame 05 skipped"

# --- 8. The turn ends: wait for it, not guess it ---
for _ in $(seq 1 300); do
  HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/poll.el")" >/dev/null 2>&1 || true
  state=$(cat "$DEMO/run-state" 2>/dev/null || echo unknown)
  if [ "$state" = "pending-approval" ]; then answer_approval; fi
  if [ "$state" = "completed" ] || [ "$state" = "failed" ]; then
    break
  fi
  sleep 2
done

# --- 9. The journal view: the same session, every block ---
# The `v' key flips the journal between the chat view (the bookkeeping of
# the run folded into quiet lines) and the journal view (every block).
# The frame shows the full journal of the finished run, then flips the
# view back for the frame that follows.
cat > "$DEMO/journal-view.el" <<EL
(progn
  (let ((buffer (get-buffer "*Yeah: project*")))
    (when buffer
      (delete-other-windows)
      (switch-to-buffer buffer)
      (goto-char (point-max))
      (yeah-journal-toggle-view)))
  nil)
EL
HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/journal-view.el")" >/dev/null 2>&1
sleep 3
shot "06-yeah-work"
HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/journal-view.el")" >/dev/null 2>&1
sleep 2

cat > "$DEMO/final-view.el" <<EL
(progn
  (let ((yeah (get-buffer "*Yeah: project*"))
        (html (ignore-errors (find-file-noselect "$DEMO/project/index.html"))))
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
shot "07-yeah-final"

# --- 10. The whole layout: the sidebar, the journal, the composer ---
# The sidebar is the navigation surface the waves i103 and i105 gave the
# session: a side window that lists the sessions of the project, marks
# the one this journal reads and opens one on RET.  Wave i192 gave the
# surfaces one owner of geometry, and the frame shows the whole of it:
# the sidebar on the left, the journal in the main window, the composer
# of the current session in the narrow bottom window with its Send
# button -- three surfaces a person uses together, one screen.
cat > "$DEMO/sidebar.el" <<EL
(progn
  (let ((buffer (get-buffer "*Yeah: project*")))
    (when buffer
      (delete-other-windows)
      (switch-to-buffer buffer)
      (goto-char (point-max))
      (yeah-sidebar-toggle "$DEMO/project")))
  (let ((buffer (get-buffer "*Yeah: project*")))
    (when buffer
      (with-current-buffer buffer
        (yeah-journal-ask-command))))
  nil)
EL
HOME=$HOME_DIR "$EMACSCLIENT" --no-wait --eval "$(cat "$DEMO/sidebar.el")" >/dev/null 2>&1
sleep 2
shot "08-yeah-sidebar"

# --- 11. The rendered page (Chromium, headless) ---
chromium --headless --disable-gpu --no-sandbox --hide-scrollbars --window-size=1440,900 \
  --screenshot="$SHOTS/09-site-preview.png" \
  "file://$PROJECT/index.html" >/dev/null 2>&1
echo "shot: 09-site-preview"

kill $EMACS_PID 2>/dev/null || true
echo "done"

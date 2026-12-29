#!/usr/bin/env bash
# check-default-emacs-carries-xwidgets.sh — the claim
# `default-emacs-carries-xwidgets`.
#
# The default development shell names one Emacs: the one built with
# xwidgets.  A batch check observes the feature and then a real GUI Emacs
# under Xvfb loads a data: page through xwidget and changes its title with
# execute-script.  The callback writes the visible title to a file, so a
# process that dies or silently fails to run the script cannot pass.
#
# Exit codes: 0 — the default Emacs carries working xwidgets;
# 1 — the feature or the GUI smoke failed;
# 2 — Nix or the smoke input is blocked.

set -u

cd "$(dirname "$0")/../.." || exit 2
command -v nix >/dev/null 2>&1 || {
  echo "xwidgets: nix is not on PATH; the flake build cannot be measured" >&2
  exit 2
}
command -v Xvfb >/dev/null 2>&1 || {
  echo "xwidgets: Xvfb is not on PATH; the GUI smoke is blocked" >&2
  exit 2
}

tmp="$(mktemp -d "${TMPDIR:-/tmp}/yeah-xwidgets-XXXXXX")" || exit 2
trap 'rm -rf "$tmp"' EXIT

emacs_bin="$(
  timeout "${YEAH_XWIDGETS_TIMEOUT:-120}" \
    nix --extra-experimental-features "nix-command flakes" \
    build --no-link --print-out-paths .#emacs-xwidgets \
    2>"$tmp/nix.log"
)" || {
  cat "$tmp/nix.log" >&2
  exit 2
}
[ -x "$emacs_bin/bin/emacs" ] || {
  echo "xwidgets: the flake package holds no Emacs binary: $emacs_bin" >&2
  exit 1
}

timeout 30 "$emacs_bin/bin/emacs" -Q --batch --eval '(progn
  (require (quote xwidget))
  (unless (string-match-p "--with-xwidgets" system-configuration-options)
    (princ "xwidgets: the flake Emacs was not configured with xwidgets\n")
    (kill-emacs 1))
  (unless (and (fboundp (quote xwidget-webkit-execute-script))
               (fboundp (quote xwidget-webkit-set-cookie-storage-file)))
    (princ "xwidgets: the WebKit capability functions are absent\n")
    (kill-emacs 1)))' >"$tmp/batch.log" 2>&1
batch_rc=$?
if [ "$batch_rc" -ne 0 ]; then
  cat "$tmp/batch.log" >&2
  exit 1
fi

result="$tmp/result"
export YEAH_XWIDGETS_RESULT="$result"
export WEBKIT_DISABLE_DMABUF_RENDERER=1
export WEBKIT_DISABLE_COMPOSITING_MODE=1
n=97
while [ -e "/tmp/.X11-unix/X$n" ] || [ -e "/tmp/.X$n-lock" ]; do
  n=$((n + 1))
done
Xvfb ":$n" -screen 0 1280x800x24 -nolisten tcp >"$result.xvfb.log" 2>&1 &
xp=$!
trap 'kill "$xp" 2>/dev/null || true; wait "$xp" 2>/dev/null || true; rm -rf "$tmp"' EXIT
for _ in $(seq 1 50); do
  [ -S "/tmp/.X11-unix/X$n" ] && break
  sleep 0.1
done
[ -S "/tmp/.X11-unix/X$n" ] || exit 2

DISPLAY=":$n" timeout "${YEAH_XWIDGETS_TIMEOUT:-120}" \
  "$emacs_bin/bin/emacs" -Q --eval '(progn
    (require (quote xwidget))
    (unless (string-match-p "--with-xwidgets" system-configuration-options)
      (princ "xwidgets: the default Emacs was not configured with xwidgets\n")
      (kill-emacs 1))
    (let ((result (getenv "YEAH_XWIDGETS_RESULT")))
      (unless result (kill-emacs 2))
      (xwidget-webkit-browse-url "data:text/html,%3Ctitle%3Ebefore%3C/title%3E")
      (run-at-time 2 nil
        (lambda ()
          (xwidget-webkit-execute-script
           (xwidget-webkit-current-session)
           "document.title=\u0027yeah-xw-ok\u0027; document.title"
           (lambda (value)
             (with-temp-file result
               (insert (if (stringp value) value (format "%S" value))))
             (kill-emacs (if (equal value "yeah-xw-ok") 0 1))))))
      (run-at-time 20 nil (lambda () (kill-emacs 2)))))' \
  >"$result.emacs.log" 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then
  cat "$result.emacs.log" >&2 || true
  cat "$result" >&2 || true
  exit "$rc"
fi

if [ "$(cat "$result" 2>/dev/null || true)" != "yeah-xw-ok" ]; then
  echo "xwidgets: the GUI smoke did not observe the changed document title" >&2
  exit 1
fi

echo "xwidgets: the flake's Emacs loaded WebKit and execute-script returned yeah-xw-ok"
exit 0

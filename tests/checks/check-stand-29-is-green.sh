#!/usr/bin/env bash
# check-stand-29-is-green.sh --- the claim the-harness-runs-on-the-emacs-29-stand.
exec bash "$(cd "$(dirname "$0")" && pwd)/lib/stand-green.sh" 29

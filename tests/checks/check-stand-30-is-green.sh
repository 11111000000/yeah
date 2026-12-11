#!/usr/bin/env bash
# check-stand-30-is-green.sh --- the claim the-harness-runs-on-the-emacs-30-stand.
exec bash "$(cd "$(dirname "$0")" && pwd)/lib/stand-green.sh" 30

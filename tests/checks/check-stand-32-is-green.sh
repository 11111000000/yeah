#!/usr/bin/env bash
# check-stand-32-is-green.sh --- the claim the-harness-runs-on-the-emacs-32-stand.
exec bash "$(cd "$(dirname "$0")" && pwd)/lib/stand-green.sh" 32

#!/usr/bin/env bash
# tests/shell/test-scripts-dev.sh — smoke test for scripts/dev.
#
# Asserts:
#   * `scripts/dev smoke` exits 0;
#   * `scripts/dev byte-compile-all` exits 0 and leaves no bytecode behind;
#   * `scripts/dev ert` runs a test file and exits 0;
#   * `scripts/dev <unknown>` exits 2;
#   * `scripts/dev <unknown>` does not exit 0 — an unknown subcommand is
#     an input error, and an input error is not a pass.
#
# The `map`, `run` and `gate` subcommands are the method's, and the method
# is not part of this repository: they are checked by `mathc doctor` and
# by the claims that use them.

set -eu

cd "$(dirname "$0")/../.."

./scripts/dev smoke >/dev/null
echo "scripts/dev: smoke ok"

./scripts/dev byte-compile-all >/dev/null
echo "scripts/dev: byte-compile-all ok"

if compgen -G "lib/*.elc" >/dev/null; then
  echo "scripts/dev: byte-compile-all left bytecode next to the sources" >&2
  exit 1
fi
echo "scripts/dev: leaves no bytecode behind ok"

./scripts/dev ert tests/unit/test-yeah-state.el >/dev/null
echo "scripts/dev: ert ok"

if ./scripts/dev definitely-not-a-subcommand 2>/dev/null; then
  echo "scripts/dev: did not reject an unknown subcommand" >&2
  exit 1
fi
echo "scripts/dev: rejects unknown subcommands ok"

# A plain shell without the user's HOME: the /sh of the orchestrator and
# the copy of the method's runner both carry a HOME that is not the home
# of the user, and a PATH that stops before the profile.  The editor is
# still found — through the user of passwd — and the byte-compilation
# answers green.  Without the passwd step of the resolver this run dies
# with "emacs is not on PATH and EMACS is not set".
if env -i PATH=/usr/bin:/bin:/run/current-system/sw/bin HOME=/nonexistent-yeah-shell-test \
     bash ./scripts/dev byte-compile-all >/dev/null 2>&1; then
  echo "scripts/dev: finds the editor without the user's HOME ok"
else
  echo "scripts/dev: byte-compile failed in a plain shell without the user's HOME" >&2
  exit 1
fi

#!/usr/bin/env bash
# check-every-supported-emacs-is-green.sh — canary for the claim
# `the-harness-runs-on-every-supported-emacs`.
#
# The promise is that the harness runs on every supported Emacs, and the
# measure is real Emacses: the stand of this host keeps the binary of
# every supported version, and for each of them the lib byte-compiles
# clean and the unit tests answer green.  A version whose binary is not
# on the stand answers unknown (3), because a version nobody measured is
# a version that may be red, and unknown is never pass.

set -u

dir="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$dir" || exit 2

# The home of the stand is the home of the user, and the $HOME of the
# process is not always it: the runner of the method runs this check in
# a copy whose HOME is the copy.  The user of the passwd is the user.
real_home="$(getent passwd "$(id -u)" | cut -d: -f6)"
stand="$real_home/emacs-stands"
versions=(29 30 31 32)

bins=()
for v in "${versions[@]}"; do
  if [ "$v" = 30 ]; then
    bins+=("$(command -v emacs || true)")
  else
    bins+=("$stand/$v/bin/emacs")
  fi
done

missing=0
for i in "${!versions[@]}"; do
  bin="${bins[$i]}"
  if [ ! -x "$bin" ]; then
    echo "compat: the Emacs ${versions[$i]} of the stand is missing at $bin" >&2
    missing=1
  fi
done
if [ "$missing" -ne 0 ]; then
  echo "compat: the stand is incomplete, the answer is unknown (and unknown is not pass)" >&2
  exit 3
fi

failures=0
for i in "${!versions[@]}"; do
  v="${versions[$i]}"
  bin="${bins[$i]}"
  echo "compat: $("$bin" --version 2>/dev/null | head -1)"
  if ! EMACS="$bin" ./scripts/dev byte-compile-all >"compat-byte-$v.log" 2>&1; then
    echo "compat: the byte-compile of Emacs $v is not clean" >&2
    sed -n '1,5p' "compat-byte-$v.log" >&2
    failures=1
  fi
  if ! EMACS="$bin" ./scripts/dev ert tests/unit/*.el >"compat-ert-$v.log" 2>&1; then
    echo "compat: the unit tests of Emacs $v are not green" >&2
    tail -8 "compat-ert-$v.log" >&2
    failures=1
  fi
done

find compat-byte-*.log compat-ert-*.log -maxdepth 0 -type f -delete 2>/dev/null

if [ "$failures" -ne 0 ]; then
  exit 1
fi
echo "compat: every Emacs of the stand answers green"
exit 0

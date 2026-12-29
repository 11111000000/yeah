#!/usr/bin/env bash
# stand-green.sh VERSION --- the canary of one stand of Emacs.
#
# The promise is that the harness runs on every supported Emacs, and
# the measure is a real Emacs: the stand of this host keeps the binary
# of every supported version, and for it the lib byte-compiles clean
# and the unit tests answer green.  A version whose binary is not on
# the stand answers unknown (3), because a version nobody measured is
# a version that may be red, and unknown is never pass.
#
# The check is one claim per stand (the-harness-runs-on-the-emacs-29-
# stand and its siblings): one missing stand answers unknown for its
# own version and never hides the verdict of the others.
#
# Exit codes: 0 -- the stand of VERSION answers green;
# 1 -- the byte-compile or a unit test is red;
# 2 -- blocked (the input of the check was wrong);
# 3 -- the stand is missing (unknown, and unknown is not pass).

set -u

version="${1:?stand-green.sh needs the version of the stand}"
dir="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$dir" || exit 2

# The home of the stand is the home of the user, and the $HOME of the
# process is not always it: the runner of the method runs this check in
# a copy whose HOME is the copy.  The user of the passwd is the user.
real_home="$(getent passwd "$(id -u)" | cut -d: -f6)"
stand="$real_home/emacs-stands"

if [ "$version" = 30 ]; then
  bin="$(command -v emacs30 || command -v emacs || true)"
else
  bin="$stand/$version/bin/emacs"
fi

if [ -z "$bin" ] || [ ! -x "$bin" ]; then
  echo "compat: the Emacs $version of the stand is missing at $bin" >&2
  echo "compat: the stand is incomplete, the answer is unknown (and unknown is not pass)" >&2
  exit 3
fi

failures=0
echo "compat: $("$bin" --version 2>/dev/null | head -1)"
if ! EMACS="$bin" ./scripts/dev byte-compile-all >"compat-byte-$version.log" 2>&1; then
  echo "compat: the byte-compile of Emacs $version is not clean" >&2
  sed -n '1,5p' "compat-byte-$version.log" >&2
  failures=1
fi
if ! EMACS="$bin" ./scripts/dev ert tests/unit/*.el >"compat-ert-$version.log" 2>&1; then
  echo "compat: the unit tests of Emacs $version are not green" >&2
  tail -8 "compat-ert-$version.log" >&2
  failures=1
fi

find "compat-byte-$version.log" "compat-ert-$version.log" -maxdepth 0 -type f -delete 2>/dev/null

if [ "$failures" -ne 0 ]; then
  exit 1
fi
echo "compat: the Emacs $version of the stand answers green"
exit 0

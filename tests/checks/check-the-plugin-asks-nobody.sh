#!/usr/bin/env bash
# check-the-plugin-asks-nobody.sh — canary for the claim
# `the-plugin-asks-nobody`.
#
# The orchestrator runs the agent without a person at the keyboard: a question
# that nobody answers is a question that stops the run.  The owner decided on
# 2026-11-19 that the mode of the session of the orchestrator is the mode
# that allows the tools that change the world (docs/ARCHITECTURE.md D9), and
# the plugin of Paseo starts the core with the profile of its settings.
#
# The check reads the two places that name the profile and proves that the
# one that answers for a person who is not there is the one that is the
# default: the schema of the settings and the defaults of the plugin.
#
# Exit codes: 0 — the plugin asks nobody by default; 1 — it does not;
# 2 — the tree is not where we think.

set -u

cd "$(dirname "$0")/../.." || exit 2
[ -d plugin/yeah-provider ] || exit 2

failures=0
fail() {
  echo "plugin-asks-nobody: $1" >&2
  failures=1
}

schema="plugin/yeah-provider/shared/settings.ts"
defaults="plugin/yeah-provider/index.server.ts"
[ -f "$schema" ] || exit 2
[ -f "$defaults" ] || exit 2

# The schema of the settings: the profile of a fresh installation.
if ! grep -q '\.default("auto")' "$schema"; then
  fail "the profile of the settings does not default to auto"
fi

# The defaults of the plugin: the values of a fresh installation.
if ! grep -q 'profile: "auto"' "$defaults"; then
  fail "the defaults of the plugin do not carry the profile auto"
fi

# The profile reaches the core: the launch carries the profile of the settings.
if ! grep -q 'profile: values.profile' "$defaults"; then
  fail "the launch does not carry the profile of the settings"
fi

if [ "$failures" -ne 0 ]; then
  exit 1
fi
exit 0

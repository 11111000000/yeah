#!/usr/bin/env bash
# check-print-command-prints-the-service-raise.sh — the road is printable
#
# The fixed-point run of 2026-12-17 needed a service raised by hand, and
# the only printer answered with the stdio form: the road had to be
# assembled by editing the form itself.  The printer now names both
# roads: without arguments the stdio server, with --socket the raise of
# the service, and --life carries the socket of the owner the service
# watches.  The check runs the printer in both modes and reads its JSON
# with node, the runtime the printer itself needs.
#
# Control: the sed that swaps serviceCommand for acpCommand in the
# printer turns this check red -- the socket mode would print the stdio
# form.
set -u

cd "$(dirname "$0")/../.."
fail=0

node_bin="$(command -v node 2>/dev/null || true)"
if [ -z "$node_bin" ]; then
  echo "print-command-raise: no node on this host" >&2
  exit 2
fi
node_major="$("$node_bin" -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
if [ "$node_major" -lt 22 ]; then
  echo "print-command-raise: node 22 or newer is needed to run the plugin's TypeScript" >&2
  exit 2
fi

run_printer() {
  "$node_bin" --disable-warning=MODULE_TYPELESS_PACKAGE_JSON \
    --import ./tests/support/yeah-ts-resolve.mjs \
    plugin/yeah-provider/scripts/print-command.ts "$@"
}

assert_json() {
  # assert_json FILE MODE-FORM SOCKET LIFE
  "$node_bin" -e '
    const d = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const form = d.command[d.command.length - 1];
    const want = process.argv[2];
    const socket = process.argv[3];
    const life = process.argv[4];
    const failures = [];
    if (!form.includes(want)) failures.push("the form does not name " + want);
    if (socket && d.env.YEAH_ACP_SOCKET !== socket) failures.push("the socket did not reach the env");
    if (life && d.env.YEAH_LIFE_SOCKET !== life) failures.push("the life socket did not reach the env");
    for (const f of failures) console.error("print-command-raise: " + f);
    process.exit(failures.length ? 1 : 0);
  ' "$@"
}

work="$(mktemp -d /tmp/yeah-print-command-XXXXXX)"
trap 'rm -rf "$work"' EXIT

if ! run_printer --socket /tmp/yeah-print-command-sock --life /tmp/yeah-print-command-life \
      > "$work/service.json" 2> "$work/service.err"; then
  echo "print-command-raise: the printer failed in socket mode" >&2
  cat "$work/service.err" >&2
  fail=1
elif ! assert_json "$work/service.json" "yeah-acp-serve-socket" \
      /tmp/yeah-print-command-sock /tmp/yeah-print-command-life; then
  fail=1
fi

if ! run_printer > "$work/stdio.json" 2> "$work/stdio.err"; then
  echo "print-command-raise: the printer failed in stdio mode" >&2
  cat "$work/stdio.err" >&2
  fail=1
elif ! assert_json "$work/stdio.json" "(yeah-acp-serve))" "" ""; then
  fail=1
fi

if [ "$fail" -ne 0 ]; then
  echo "bind: print-command must print both roads, stdio and the service raise" >&2
fi
exit "$fail"

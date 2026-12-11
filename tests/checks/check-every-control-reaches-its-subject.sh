#!/usr/bin/env bash
# check-every-control-reaches-its-subject.sh — every control changes something
#
# A control whose pattern matches nothing reaches nothing: the run of the
# method answers inconclusive, and inconclusive is not pass.  The race of
# 2026-12-08 recorded one (the first control of the claim
# the-model-is-told-a-quiet-command-may-be-working replaced one sentence
# while the word appeared twice, and the telling survived the mutation).
# The second case arrived on 2026-12-11: the first control of the claim
# the-buffer-of-a-job-holds-its-tail named three closing parentheses where
# the subject held two, the sed matched nothing, and this check named the
# control that reached nothing before the merge took the broken claim in.
#
# This check applies every control of every active claim to a copy of the
# files the control names (spec.json is always among them) and requires
# the control to change at least one of them.  Each control runs against
# a restored copy, so one control's changes never cover another's.
#
# Exit codes: 0 — every control reaches its subject; 1 — a control
# reaches nothing, or names no file, or has no control at all, or the
# floor of the claims is not met.

set -u

root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root"

python3 - "$root" << 'PYEOF'
import json, os, re, shutil, subprocess, sys

root = sys.argv[1]
failures = []
spec_path = os.path.join(root, 'spec.json')
spec = json.load(open(spec_path))
controls = []
for claim in spec['claims']:
    if claim.get('archived'):
        continue
    control = claim.get('control')
    if not control:
        failures.append(f"the claim {claim['id']} has no control")
        continue
    controls.append((claim['id'], control))

if len(controls) < 30:
    failures.append(f"only {len(controls)} controls found; the reader of the spec is broken")
    for cid, _ in controls[:5]:
        print(f"control-reach: saw {cid}")
    for f in failures:
        print(f"control-reach: {f}")
    sys.exit(1)

# The files every control may touch: everything any control names that
# exists in the tree, plus spec.json itself (a control may rewrite it).
named = {'spec.json'}
run_re = re.compile(r'[A-Za-z0-9._/-]+')
for _, control in controls:
    for m in run_re.finditer(control):
        candidate = m.group(0)
        if '..' in candidate:
            continue
        if '/' not in candidate and not candidate.endswith(('.md', '.json')):
            continue
        full = os.path.join(root, candidate)
        if os.path.isfile(full):
            named.add(candidate)

tmp = os.path.join(root, '.math', 'control-reach-check')
shutil.rmtree(tmp, ignore_errors=True)
for p in sorted(named):
    dst = os.path.join(tmp, p)
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    shutil.copy2(os.path.join(root, p), dst)

pristine = {}
for p in sorted(named):
    full = os.path.join(tmp, p)
    pristine[p] = open(full, 'rb').read()

for cid, control in controls:
    # restore the pristine copy: one control's changes never cover
    # another's answer
    for p in sorted(named):
        full = os.path.join(tmp, p)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, 'wb') as f:
            f.write(pristine[p])
    before = {p: pristine[p] for p in named}
    run = subprocess.run(['sh', '-c', control], cwd=tmp,
                         capture_output=True, text=True)
    changed = [p for p in sorted(named)
               if open(os.path.join(tmp, p), 'rb').read() != before[p]]
    if not changed:
        failures.append(f"the control of {cid} reaches nothing (exit {run.returncode})")

shutil.rmtree(tmp, ignore_errors=True)

if failures:
    for f in failures:
        print(f"control-reach: {f}")
    sys.exit(1)
print(f"control-reach: {len(controls)} controls, every one reaches its subject "
      f"({len(named)} files in the copy)")
sys.exit(0)
PYEOF

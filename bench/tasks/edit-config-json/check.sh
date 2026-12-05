#!/usr/bin/env bash
# check.sh - the port moved and the file stayed JSON.
set -u

python3 - <<'EOF' || exit 1
import json
with open('config.json') as f:
    config = json.load(f)
assert config['services']['api']['port'] == 9090, 'api port is not 9090'
assert config['services']['web']['port'] == 3000, 'web port changed'
assert config['services']['api']['workers'] == 4, 'workers changed'
assert config['name'] == 'sample', 'name changed'
EOF
exit 0

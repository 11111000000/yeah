#!/usr/bin/env bash
# check-a-plugin-carries-the-second-account.sh -- canary for the claim
# `a-plugin-carries-the-second-account`.
#
# The plugin of the orchestrator carried one account of the provider: one
# backend of gptel, one host, one key.  The second account (GLM, Z.ai) lives
# beside it: the launch builds a backend per account, and the routes of the
# core tell it which backend runs the model the client named with the
# prefix of its account (glm/glm-5.3-flash).
#
# This check runs the plugin's own launch form in a real Emacs, with the
# environment of two accounts, and asserts:
#
#   1. the backend of the service carries the models of the first account;
#   2. the launch wrote a route per model of the second account, and every
#      route names the backend of that account and the bare model name it
#      knows there;
#   3. an account without a key is no account: the launch of an environment
#      without the GLM key writes no route at all.
#
# The keys are fakes, and no network is touched: the form only builds the
# backends, and the serve call of the form is the one sexp the check takes
# out -- a form that served would wait for a client that never comes.
#
# Exit codes: 0 -- the plugin carries the second account; 1 -- it does not;
# 2 -- the tree is not where we think, or the tools are missing.

set -u

cd "$(dirname "$0")/../.." || exit 2
[ -d lib ] || exit 2
[ -d plugin/yeah-provider ] || exit 2

failures=0
fail() {
  echo "plugin-second-account: $1" >&2
  failures=1
}

# --- the tools -------------------------------------------------------------

emacs_bin="${EMACS:-}"
if [ -z "$emacs_bin" ]; then
  if command -v emacs >/dev/null 2>&1; then
    emacs_bin="$(command -v emacs)"
  elif [ -x "$HOME/.nix-profile/bin/emacs" ]; then
    emacs_bin="$HOME/.nix-profile/bin/emacs"
  else
    echo "plugin-second-account: no Emacs on this host" >&2
    exit 2
  fi
fi

node_bin="$(command -v node 2>/dev/null || true)"
if [ -z "$node_bin" ]; then
  echo "plugin-second-account: no node on this host" >&2
  exit 2
fi

# The newest build of gptel in elpa, the same one the plugin finds: the form
# requires gptel, and the check runs the form as the service runs it.
gptel_dir="$(ls -d "$HOME/.emacs.d/elpa/"gptel-* 2>/dev/null | sort | tail -1)"
if [ -z "$gptel_dir" ]; then
  echo "plugin-second-account: no gptel in elpa" >&2
  exit 2
fi

# --- the form of the plugin ------------------------------------------------

# The plugin is TypeScript, and the check runs it as it is written: node
# strips the types itself since 22.6, and the resolver of the check adds the
# extension to the relative imports.
node_major="$("$node_bin" -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
if [ "$node_major" -lt 22 ]; then
  echo "plugin-second-account: node 22 or newer is needed to run the plugin's TypeScript" >&2
  exit 2
fi

forms="$("$node_bin" --disable-warning=MODULE_TYPELESS_PACKAGE_JSON \
  --import ./tests/support/yeah-ts-resolve.mjs \
  ./tests/support/yeah-launch-forms.ts 2>/dev/null)" || {
  echo "plugin-second-account: the plugin did not print its launch form" >&2
  exit 2
}
service_form="$(FORMS_JSON="$forms" emacs -Q --batch --eval '
(princ (plist-get (json-parse-string (getenv "FORMS_JSON")
                                   :object-type (quote plist))
                  :service))')"
[ -n "$service_form" ] || { echo "plugin-second-account: the form is empty" >&2; exit 2; }

# The serve call is the one sexp the check takes out; what stays is the
# whole setup of the service, including the accounts, and the state of the
# backends goes in where the server would have started: `--eval' reads the
# first sexp of its argument and no more, so the state of the check rides
# inside the progn of the launch.
state_elisp="$(cat <<'ELISP'
(princ (format "backend %s models %s\n"
               (gptel-backend-name gptel-backend)
               (mapconcat #'symbol-name (gptel-backend-models gptel-backend) ",")))
(princ (format "model %s\n" gptel-model))
(dolist (route yeah-model-backends)
  (princ (format "route %s %s %s\n"
                 (plist-get route :name)
                 (gptel-backend-name (plist-get route :backend))
                 (plist-get route :model))))
ELISP
)"
combined_form="$(SERVICE_FORM="$service_form" STATE_ELISP="$state_elisp" emacs -Q --batch --eval '
(with-temp-buffer
  (insert (getenv "SERVICE_FORM"))
  (goto-char (point-min))
  (let ((last nil))
    (while (search-forward "(yeah-acp-serve-socket" nil t)
      (setq last (match-beginning 0)))
    (unless last
      (message "the form does not serve")
      (kill-emacs 1))
    ;; The stripped serve call leaves the progn open: the state of the
    ;; check closes it, from inside.
    (delete-region last (point-max))
    (goto-char (point-max))
    (insert (getenv "STATE_ELISP"))
    (insert ")"))
  (princ (buffer-string)))')" || {
  echo "plugin-second-account: the serve call did not come out of the form" >&2
  exit 2
}

# --- the run ---------------------------------------------------------------

run_form() {
  # The form reads its configuration from the environment, never from the
  # command line; the keys of the check are fakes.
  local glm_key="$1"
  local report
  report="$(mktemp 2>/dev/null)" || exit 2
  env -i \
    HOME="$HOME" \
    PATH="$PATH" \
    YEAH_ACP_LIB="$PWD/lib" \
    YEAH_ACP_GPTEL="$gptel_dir" \
    YEAH_ACP_ACCOUNTS="glm,glm2" \
    YEAH_ACP_DEFAULT_ACCOUNT=glm \
    YEAH_ACP_ACCOUNT_GLM_HOST=api.z.ai \
    YEAH_ACP_ACCOUNT_GLM_ENDPOINT=/api/v1/responses \
    YEAH_ACP_ACCOUNT_GLM_MODELS="glm-5.3-flash,glm-5.3" \
    YEAH_ACP_ACCOUNT_GLM_KEY="$glm_key" \
    YEAH_ACP_ACCOUNT_GLM2_HOST=api.z.ai \
    YEAH_ACP_ACCOUNT_GLM2_ENDPOINT=/api/v1/responses \
    YEAH_ACP_ACCOUNT_GLM2_MODELS="glm-5.3-flash" \
    YEAH_ACP_ACCOUNT_GLM2_KEY=sk-check-fake-key \
    YEAH_ACP_PROFILE=build \
    YEAH_ACP_DATA_HOME= \
    "$emacs_bin" -Q --batch --eval "$combined_form" >"$report" 2>/tmp/yeah-plugin-account.err
  local rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "plugin-second-account: the form did not run (exit $rc):" >&2
    sed -n '1,15p' /tmp/yeah-plugin-account.err >&2
    rm -f "$report" /tmp/yeah-plugin-account.err
    failures=1
    return 1
  fi
  cat "$report"
  rm -f "$report" /tmp/yeah-plugin-account.err
}

state="$(run_form sk-check-fake-glm)" || failures=1
if [ "$failures" -eq 0 ]; then
  # 1. The backend of the service carries the models of the first account.
  echo "$state" | grep -q "^backend paseo-glm models glm-5.3-flash,glm-5.3$" ||
    fail "the backend of the service does not carry the models of the first account: $(echo "$state" | grep '^backend' || echo 'no backend line')"
  # 2. A route per model of the second account, on the backend of that
  #    account, under the bare name the account knows.
  echo "$state" | grep -q "^route glm/glm-5.3-flash paseo-glm glm-5.3-flash$" ||
    fail "the launch wrote no route for glm/glm-5.3-flash"
  echo "$state" | grep -q "^route glm/glm-5.3 paseo-glm glm-5.3$" ||
    fail "the launch wrote no route for glm/glm-5.3"
  echo "$state" | grep -q "^route glm2/glm-5.3-flash paseo-glm2 glm-5.3-flash$" ||
    fail "the launch wrote no route for glm2/glm-5.3-flash"
  # 3. The key of the account rides in the environment, never in the form.
  if printf '%s' "$service_form" | grep -q 'sk-check-fake'; then
    fail "the form carries the key in its text"
  fi
fi

# An account without a key is no account: it contributes no route,
# while the keyed account beside it still does.
state="$(run_form "")" || failures=1
if [ "$failures" -eq 0 ]; then
  if echo "$state" | grep -q '^route glm/'; then
    fail "the launch wrote routes for an account that has no key"
  fi
  if ! echo "$state" | grep -q '^route glm2/'; then
    fail "the launch wrote no route for the keyed account"
  fi
fi

rm -f /tmp/yeah-plugin-account.err
if [ "$failures" -ne 0 ]; then
  exit 1
fi
echo "plugin-second-account: two accounts, two backends, one route per model of the second; an account without a key is no account"
exit 0

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- which usage the screens read --------------------------------------------
# The overview leads with the tokens saved across every repo, then shows the
# usage of this repo unless g asked for the global view; the models tab always
# reads every repo's runs.
scope_lines() { # <mode> <state json> <repo or ""> <delegated_runs> -> lines, unstyled
  MODE="$1" STATE="$2" REPO="$3" DELEGATED="$4" LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.style import plain
from tui.views import view_overview, view_models

group = {"runs": 1, "passed": 1, "pass_rate": 100}
doc = {
    "repo": os.environ["REPO"] or None,
    "usage": {"groups": [dict(group, model="vibe:repo-model")]},
    "usage_global": {
        "groups": [dict(group, model="vibe:glob-model")],
        "repos": 2,
        "savings": {"tokens": {"delegated": 12000, "sent_to_claude": 0,
                               "delegated_runs": int(os.environ["DELEGATED"]),
                               "claude_runs": 0}},
    },
}
state = json.loads(os.environ["STATE"])
view = view_models if os.environ["MODE"] == "models" else view_overview
for line in view(doc, state=state, width=100):
    print(plain(line))
PYEOF
}

repo_out="$(scope_lines overview '{}' /r 3 2>&1)"
if grep -qF 'TOKENS SAVED' <<<"$repo_out" &&
  grep -qF '12.0K tokens saved across 2 repos' <<<"$repo_out" &&
  grep -qF '3 runs done by cheaper workers' <<<"$repo_out" &&
  grep -qF 'USAGE IN THIS REPO' <<<"$repo_out" &&
  grep -qF 'g shows usage globally' <<<"$repo_out" &&
  grep -qF 'repo-model' <<<"$repo_out" && ! grep -qF 'glob-model' <<<"$repo_out"; then
  printf 'ok   %s\n' "overview leads with the global tally and shows this repo's usage"
  PASS=$((PASS + 1))
else
  printf 'FAIL overview leads with the global tally and shows this repo%s usage\n' "'"
  sed 's/^/    /' <<<"$repo_out"
  FAIL=$((FAIL + 1))
fi

global_out="$(scope_lines overview '{"scope": "global"}' /r 3 2>&1)"
if grep -qF 'USAGE GLOBALLY' <<<"$global_out" &&
  grep -qF 'glob-model' <<<"$global_out" &&
  grep -qF 'g shows usage in this repo' <<<"$global_out"; then
  printf 'ok   %s\n' "g switches the overview to every repo's usage"
  PASS=$((PASS + 1))
else
  printf 'FAIL g switches the overview to every repo%s usage\n' "'"
  sed 's/^/    /' <<<"$global_out"
  FAIL=$((FAIL + 1))
fi

outside_out="$(scope_lines overview '{}' "" 3 2>&1)"
if grep -qF 'not in a repo' <<<"$outside_out" && ! grep -qF 'repo-model' <<<"$outside_out"; then
  printf 'ok   %s\n' "outside a repo the overview says the usage is all of them"
  PASS=$((PASS + 1))
else
  printf 'FAIL outside a repo the overview says the usage is all of them\n'
  sed 's/^/    /' <<<"$outside_out"
  FAIL=$((FAIL + 1))
fi

unsaved_out="$(scope_lines overview '{}' /r 0 2>&1)"
if grep -qF 'nothing saved yet' <<<"$unsaved_out"; then
  printf 'ok   %s\n' "nothing saved yet says what would count"
  PASS=$((PASS + 1))
else
  printf 'FAIL nothing saved yet says what would count\n'
  sed 's/^/    /' <<<"$unsaved_out"
  FAIL=$((FAIL + 1))
fi

models_out="$(scope_lines models '{}' /r 3 2>&1)"
if grep -qF 'glob-model' <<<"$models_out" &&
  grep -qF '(2 repos)' <<<"$models_out" && ! grep -qF 'repo-model' <<<"$models_out"; then
  printf 'ok   %s\n' "models reads every repo's runs"
  PASS=$((PASS + 1))
else
  printf 'FAIL models reads every repo%s runs\n' "'"
  sed 's/^/    /' <<<"$models_out"
  FAIL=$((FAIL + 1))
fi

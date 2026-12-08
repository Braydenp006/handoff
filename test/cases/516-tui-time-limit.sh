# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the Workers tab's time limit: `l` turns a model's limit off and back ----
# The limit lives on the model, not the worker, so the tab shows the selected
# worker's default model and what its limit is before `l` touches it.
workers_time_limit() { # <doc-json> <state-json> -> lines, unstyled
  DOC="$1" STATE="$2" LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.style import plain
from tui.views import view_workers

doc = json.loads(os.environ["DOC"])
state = json.loads(os.environ["STATE"])
for line in view_workers(doc, state, width=100):
    print(plain(line))
PYEOF
}

limit_helper() { # <doc-json> <model> -> the helper's answer, one line
  DOC="$1" MODEL="$2" LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.views import model_time_limit

print(repr(model_time_limit(json.loads(os.environ["DOC"]), os.environ["MODEL"])))
PYEOF
}

check_limit() { # <description> <doc-json> <model> <expected-repr>
  local got
  got="$(limit_helper "$2" "$3" 2>&1)"
  if [[ "$got" == "$4" ]]; then
    printf 'ok   %s\n' "$1"
    PASS=$((PASS + 1))
  else
    printf 'FAIL %s (got %s, want %s)\n' "$1" "$got" "$4"
    FAIL=$((FAIL + 1))
  fi
}

check_limit 'a 0 in timeouts.models reads as no limit' \
  '{"config": {"timeouts": {"models": {"strata/q": 0}}}}' 'strata/q' "'none'"
check_limit 'a model with its own limit reads as seconds' \
  '{"config": {"timeouts": {"models": {"m": 600}}}}' 'm' "'600s'"
check_limit 'a model with no entry of its own reads as empty' \
  '{"config": {"timeouts": {"models": {"m": 600}}}}' 'other' "''"
check_limit 'a doc with no timeouts at all reads as empty' '{}' 'x' "''"
check_limit 'an empty model reads as empty' \
  '{"config": {"timeouts": {"models": {"m": 600}}}}' '' "''"

WORKER='{"name": "opencode", "default_model": "strata/q", "installed": true, "ready": true}'
NO_MODEL='{"name": "opencode", "installed": true, "ready": true}'

# The tab: a worker whose model has no limit says so, and says how to restore it.
off_out="$(workers_time_limit \
  "{\"workers\": [$WORKER], \"config\": {\"timeouts\": {\"models\": {\"strata/q\": 0}}}}" \
  '{"worker": 0}' 2>&1)"
missing=""
for want in 'time limit' 'none — l restores' 'l time limit on/off'; do
  grep -qF -- "$want" <<<"$off_out" || missing+="'$want' "
done
if [[ -z "$missing" ]]; then
  printf 'ok   %s\n' 'a worker whose model has no limit shows it, and the l hint is there'
  PASS=$((PASS + 1))
else
  printf 'FAIL the time limit line is missing %s\n' "$missing"
  sed 's/^/    /' <<<"$off_out"
  FAIL=$((FAIL + 1))
fi

# No entry at all: the model runs on the normal limit, and l turns it off.
normal_out="$(workers_time_limit "{\"workers\": [$WORKER]}" '{"worker": 0}' 2>&1)"
if grep -qF 'normal — l turns it off' <<<"$normal_out"; then
  printf 'ok   %s\n' 'a worker whose model has no limit of its own says normal'
  PASS=$((PASS + 1))
else
  printf 'FAIL a worker with no limit of its own does not say normal\n'
  sed 's/^/    /' <<<"$normal_out"
  FAIL=$((FAIL + 1))
fi

# A model of its own: the number is shown as the model's own limit.
own_out="$(workers_time_limit \
  "{\"workers\": [$WORKER], \"config\": {\"timeouts\": {\"models\": {\"strata/q\": 600}}}}" \
  '{"worker": 0}' 2>&1)"
if grep -qF "600s (this model's own)" <<<"$own_out"; then
  printf 'ok   %s\n' "a model's own limit is shown as its own"
  PASS=$((PASS + 1))
else
  printf 'FAIL a model with its own limit does not show it\n'
  sed 's/^/    /' <<<"$own_out"
  FAIL=$((FAIL + 1))
fi

# No default model: there is nothing the key could set a limit for.
none_out="$(workers_time_limit "{\"workers\": [$NO_MODEL]}" '{"worker": 0}' 2>&1)"
if grep -qF 'pick a model first' <<<"$none_out"; then
  printf 'ok   %s\n' 'a worker with no default model asks for one first'
  PASS=$((PASS + 1))
else
  printf 'FAIL a worker with no default model does not ask for one\n'
  sed 's/^/    /' <<<"$none_out"
  FAIL=$((FAIL + 1))
fi

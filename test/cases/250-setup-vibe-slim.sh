# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the setup screen's vibe slim toggle -------------------------------------
# Execution shows `vibe: slim session` only when vibe is configured (writing the
# key would otherwise add vibe to the config); space flips it, and the plan
# writes workers.vibe.slim through the core like every other setting.
slim_form() { # <workers json> <vibe_slim true|false> -> the rows, then the plan
  WORKERS="$1" SLIM="$2" LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.setup import Setup

doc = {"workers": json.loads(os.environ["WORKERS"]),
       "config": {"default_worker": "agy", "vibe_slim": os.environ["SLIM"] == "true"}}
form = Setup(doc, lambda *a: (0, "", ""), lambda label: "")
form.go(3, wait=True)
print("rows:", " ".join(name for _kind, name, _v in form.rows))
if any(name == "vibe_slim" for _k, name, _v in form.rows):
    form.index = [i for i, r in enumerate(form.rows) if r[1] == "vibe_slim"][0]
    print("shown:", form.facts["vibe_slim"])
    form.key(ord(" "))
print("plan:", "; ".join(label for _args, label in form.planned()))
PYEOF
}

agy='{"name": "agy", "enabled": true, "installed": true, "configured": true, "models": [], "default_model": ""}'
vibe='{"name": "vibe", "enabled": true, "installed": true, "configured": true, "models": [], "default_model": ""}'

with_vibe="$(slim_form "[$agy, $vibe]" false 2>&1)"
on_already="$(slim_form "[$agy, $vibe]" true 2>&1)"
no_vibe="$(slim_form "[$agy]" false 2>&1)"
if grep -qF 'shown: off' <<<"$with_vibe" &&
  grep -qF 'plan: workers.vibe.slim = true' <<<"$with_vibe" &&
  grep -qF 'shown: on' <<<"$on_already" &&
  grep -qF 'workers.vibe.slim = false' <<<"$on_already" &&
  ! grep -qF 'vibe_slim' <<<"$no_vibe" && ! grep -qF 'workers.vibe' <<<"$no_vibe"; then
  printf 'ok   %s\n' "setup toggles vibe slim, and only offers it when vibe is configured"
  PASS=$((PASS + 1))
else
  printf 'FAIL setup toggles vibe slim, and only offers it when vibe is configured\n'
  printf '%s\n---\n%s\n---\n%s\n' "$with_vibe" "$on_already" "$no_vibe" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# status carries the setting, so the screen reads it rather than the file.
dir="$(new_repo)"
(cd "$dir" && "$HANDOFF" config set workers.vibe.slim true >/dev/null 2>&1)
if (cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json 2>/dev/null) |
  jq -e '.config.vibe_slim == true' >/dev/null 2>&1; then
  printf 'ok   %s\n' "status reports workers.vibe.slim as config.vibe_slim"
  PASS=$((PASS + 1))
else
  printf 'FAIL status reports workers.vibe.slim as config.vibe_slim\n'
  FAIL=$((FAIL + 1))
fi

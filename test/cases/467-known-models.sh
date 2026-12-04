# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# A CLI that cannot be asked for its models still offers the ids its adapter
# knows, marked as a built-in list that may be out of date. Codex keeps its own
# model cache on disk, so its list is read from there when it exists.
km_home="$(mktemp -d)"
km_empty="$(mktemp -d)"
TMPDIRS+=("$km_home" "$km_empty")
printf '%s\n' '{"models":[{"slug":"gpt-x","display_name":"GPT-X"},{"slug":"codex-auto-review"}]}' \
  >"$km_home/models_cache.json"
km_cached="$(CODEX_HOME="$km_home" bash -c 'source "$1/share/workers/codex.sh"; adapter_known_models' _ "$ROOT")"
km_builtin="$(CODEX_HOME="$km_empty" bash -c 'source "$1/share/workers/codex.sh"; adapter_known_models' _ "$ROOT")"
if [[ "$km_cached" == $'gpt-x\tGPT-X' ]] && grep -q '^gpt-6-luna' <<<"$km_builtin"; then
  printf 'ok   %s\n' "codex models come from its cache"
  PASS=$((PASS + 1))
else
  printf 'FAIL codex models come from its cache\n'
  printf '%s\n---\n%s\n' "$km_cached" "$km_builtin" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

km_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.setup import Setup

doc = {"workers": [{"name": "claude", "enabled": True, "installed": True,
                    "configured": True, "models": ["custom-x"], "default_model": "custom-x"}],
       "config": {"default_worker": "claude"}}


def run(*args):
    if args[0] == "models":
        return 0, json.dumps({"workers": [{"source": "known", "instructions": "name an id",
                                           "models": [{"id": "opus"}, {"id": "sonnet"}]}]}), ""
    return 0, "", ""


form = Setup(doc, run, lambda label: "")
form.go(2, wait=True)
print("ROWS", form.rows)
print("\n".join(form.lines(120)))
PYEOF
)"
if grep -qF "('model', 'claude', 'opus')" <<<"$km_out" &&
  grep -qF "('model', 'claude', 'sonnet')" <<<"$km_out" &&
  grep -qF "('model', 'claude', 'custom-x')" <<<"$km_out" &&
  grep -qF "('ids', 'claude', '')" <<<"$km_out" &&
  grep -qF "may be out of date" <<<"$km_out"; then
  printf 'ok   %s\n' "setup lists known models with the warning"
  PASS=$((PASS + 1))
else
  printf 'FAIL setup lists known models with the warning\n'
  printf '%s\n' "$km_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

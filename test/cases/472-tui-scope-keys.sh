# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Workers and History: this repo by default, every repo after g -----------
# Inside a repo both views read .usage and say so; with state.scope "global"
# they read .usage_global, and History adds a repo column and refuses v.
scope_view() { # <view> <state json> [repo] -> the view's lines, unstyled
  VIEW="$1" STATE="$2" REPO="${3-/r}" LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.style import plain
from tui import views

def usage(model, branch, repo):
    return {"groups": [{"model": "vibe:" + model, "runs": 1, "passed": 1, "pass_rate": 100}],
            "recent": [{"timestamp": "2026-12-04T00:00:00Z", "branch": branch,
                        "model": "vibe:" + model, "acceptance": "PASS", "repo": repo}]}

doc = {"repo": os.environ["REPO"] or None,
       "usage": usage("repo-model", "handoff/alpha", "/r"),
       "usage_global": usage("glob-model", "handoff/beta", "/elsewhere/proj"),
       "workers": [{"name": "vibe", "installed": True}]}
view = getattr(views, "view_" + os.environ["VIEW"])
for line in view(doc, json.loads(os.environ["STATE"]), 120):
    print(plain(line))
PYEOF
}

scope_check() { # <name> <output> <must contain...> [-- <must not contain...>]
  local name="$1" out="$2" bad=0 negate=0 s
  shift 2
  for s in "$@"; do
    if [[ "$s" == "--" ]]; then negate=1; continue; fi
    if [[ "$negate" -eq 0 ]] && ! grep -qF -- "$s" <<<"$out"; then bad=1; fi
    if [[ "$negate" -eq 1 ]] && grep -qF -- "$s" <<<"$out"; then bad=1; fi
  done
  if [[ "$bad" -eq 0 ]]; then
    printf 'ok   %s\n' "$name"
    PASS=$((PASS + 1))
  else
    printf 'FAIL %s\n' "$name"
    sed 's/^/    /' <<<"$out"
    FAIL=$((FAIL + 1))
  fi
}

scope_check "history shows this repo's runs by default" \
  "$(HANDOFF_ASCII=1 scope_view history '{}' 2>&1)" \
  "HISTORY IN THIS REPO" "history in this repo - g shows history globally" "alpha" -- "beta"
scope_check "history after g shows every repo, with a repo column" \
  "$(HANDOFF_ASCII=1 scope_view history '{"scope": "global"}' 2>&1)" \
  "HISTORY GLOBALLY" "beta" "proj" "v reviews runs of this repo only" -- "alpha"
scope_check "history outside a repo says it is global" \
  "$(HANDOFF_ASCII=1 scope_view history '{}' '' 2>&1)" \
  "not in a repo" "beta"
scope_check "workers say whose stats they show" \
  "$(HANDOFF_ASCII=1 scope_view workers '{}' 2>&1)" \
  "stats in this repo - g shows stats globally"

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the Models tab: usage.csv per worker:model, and the picks it supports ---
# A pick needs 3 runs of the same pair and "passes" means 80%+: one lucky run
# is never a recommendation, and a pair under 50% is named as one to avoid.
models_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import views
from tui.bench import recommend

groups = [
    {"model": "a:x", "runs": 5, "passed": 5, "pass_rate": 100, "median_s": 30.0,
     "median_tokens": 900, "cost": 0.5, "cost_known": True},
    {"model": "b:y", "runs": 4, "passed": 4, "pass_rate": 80, "median_s": 10.0,
     "median_tokens": 100, "cost": 0.0, "cost_known": False},
    {"model": "c:z", "runs": 4, "passed": 1, "pass_rate": 25, "median_s": 1.0,
     "median_tokens": 1, "cost": 0, "cost_known": True},
    {"model": "d:w", "runs": 1, "passed": 1, "pass_rate": 100},
]
print("PICKS", [(label, g["model"]) for label, g, _why in recommend(groups)])
doc = {"usage": {"groups": groups},
       "workers": [{"name": "d", "default_model": "w", "models": ["v"]}]}
print("\n".join(views.render(doc, "models", 110, {"bench": {"at": 1.0}})))
PYEOF
)"
picks="PICKS [('most reliable', 'a:x'), ('fastest that passes', 'b:y'), ('fewest tokens', 'b:y'), ('cheapest per run', 'a:x'), ('avoid', 'c:z')]"
if grep -qF "$picks" <<<"$models_out" &&
  grep -qE 'most reliable +a:x +100% of 5 runs' <<<"$models_out" &&
  grep -qE 'd +w +1 ' <<<"$models_out" &&
  grep -qF "d:v" <<<"$models_out" &&
  grep -qF "no sweeps yet" <<<"$models_out"; then
  printf 'ok   %s\n' "models tab recommends only from 3+ runs and lists the unmeasured"
  PASS=$((PASS + 1))
else
  printf 'FAIL models tab recommends only from 3+ runs and lists the unmeasured\n'
  printf '%s\n' "$models_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

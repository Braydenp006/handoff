# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the Models tab: `m` on a model row plans what that model still lacks ---
# `m` is a plan, not a write: the core's dry run says whether the worker:model
# has any sample left to take, and the confirmation screen only opens when it
# does. The dry run is stubbed here so no core process starts.
missing_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import views
import tui.screen as scr
from tui.screen import Screen

doc = {
    "usage": {
        "groups": [
            {"model": "vibe:a", "runs": 4, "passed": 3, "pass_rate": 75},
            {"model": "vibe:b", "runs": 3, "passed": 3, "pass_rate": 100},
        ],
        "categories": [
            {"category": "ui", "model": "vibe:a", "runs": 4, "passed": 3, "pass_rate": 75},
            {"category": "ui", "model": "vibe:b", "runs": 3, "passed": 3, "pass_rate": 100},
        ],
        "picks": [{"category": "ui", "model": "vibe:b", "runs": 3, "pass_rate": 100,
                   "cost_per_pass": None, "median_s": 50, "reason": "100% of 3 runs"}],
        "history": [],
    },
    "config": {"routing": {"ui": "vibe:a"}},
    "workers": [],
}
def screen_for(plan):
    scr.suite_plan = lambda *a, **k: plan
    screen = Screen()
    screen.state["doc"] = doc
    return screen


rows = views.models_rows(doc)
model_row = next(i for i, r in enumerate(rows) if r["kind"] == "model" and r["model"] == "vibe:a")
category_row = next(i for i, r in enumerate(rows) if r.get("kind") == "category")

planned = screen_for((["suite all", "  2 benchmark(s), 6 run(s)"], None))
planned.state["models"] = {"row": model_row}
planned.models_keys(ord("m"))

nothing = screen_for((["nothing missing for vibe:a"], None))
nothing.state["models"] = {"row": model_row}
nothing.models_keys(ord("m"))

category_out = screen_for((["suite all", "  2 benchmark(s), 6 run(s)"], None))
category_out.state["models"] = {"row": category_row}
category_hit = category_out.models_keys(ord("m"))

print("STAGE", planned.state["bench"]["stage"])
print("ARGV", planned.state["bench"]["multi"][0]["argv"])
print("VIEWOK", planned.state["view"] == views.VIEWS.index("Run"))
print("NOTHING", nothing.state["bench"]["stage"], "|", nothing.state["message"])
print("CATEGORY", category_hit, category_out.state["bench"]["stage"])
PYEOF
)"
if grep -qF "STAGE suite_confirm" <<<"$missing_out" &&
  grep -qF "ARGV ['benchmark', '--suite', 'all', '--workers', 'vibe', '--models', 'a', '--missing', '--jobs', '3']" <<<"$missing_out" &&
  grep -qF "VIEWOK True" <<<"$missing_out"; then
  printf 'ok   %s\n' "m on a model row plans its missing samples"
  PASS=$((PASS + 1))
else
  printf 'FAIL m on a model row plans its missing samples\n'
  printf '%s\n' "$missing_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if grep -qF "NOTHING browse | nothing missing for vibe:a" <<<"$missing_out"; then
  printf 'ok   %s\n' "nothing missing says so and starts nothing"
  PASS=$((PASS + 1))
else
  printf 'FAIL nothing missing says so and starts nothing\n'
  printf '%s\n' "$missing_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if grep -qF "CATEGORY False browse" <<<"$missing_out"; then
  printf 'ok   %s\n' "m on a category row is not a missing-samples plan"
  PASS=$((PASS + 1))
else
  printf 'FAIL m on a category row is not a missing-samples plan\n'
  printf '%s\n' "$missing_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A model's detail says how to see what it has not run yet.
hint_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import views

doc = {"usage": {"groups": [{"model": "vibe:a", "runs": 4, "passed": 3, "pass_rate": 75}],
                 "categories": [], "picks": [], "history": []},
       "config": {}, "workers": []}
rows = views.models_rows(doc)
row = next(i for i, r in enumerate(rows) if r["kind"] == "model")
print("\n".join(views.render(doc, "models", 110, {"models": {"row": row}})))
PYEOF
)"
if grep -qF "press m: the fixtures this model has not run" <<<"$hint_out"; then
  printf 'ok   %s\n' "a model's detail names the m key for the fixtures it has not run"
  PASS=$((PASS + 1))
else
  printf 'FAIL a model'"'"'s detail names the m key for the fixtures it has not run\n'
  printf '%s\n' "$hint_out" | sed 's/^/    /' | head -20
  FAIL=$((FAIL + 1))
fi

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the Models tab: a model per category, and a model's record over weeks ---
# The categories are picked the same way the pairs are: a pick needs 3 runs of
# one worker:model in that category, and `s` writes it into the routing so the
# core sends that category's briefs there.
categories_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import views

doc = {
    "usage": {
        "groups": [
            {"model": "vibe:a", "runs": 4, "passed": 3, "pass_rate": 75},
            {"model": "vibe:b", "runs": 3, "passed": 3, "pass_rate": 100},
        ],
        "categories": [
            {"category": "ui", "model": "vibe:a", "runs": 4, "passed": 3, "pass_rate": 75},
            {"category": "ui", "model": "vibe:b", "runs": 3, "passed": 3, "pass_rate": 100},
            {"category": "tests", "model": "vibe:a", "runs": 2, "passed": 1, "pass_rate": 50},
        ],
        "picks": [{"category": "ui", "model": "vibe:b", "runs": 3, "pass_rate": 100,
                   "cost_per_pass": None, "median_s": 50, "reason": "100% of 3 runs"}],
        "history": [
            {"model": "vibe:a", "week": "2026-11-30", "runs": 2, "passed": 2},
            {"model": "vibe:a", "week": "2026-12-07", "runs": 2, "passed": 1},
        ],
    },
    "config": {"routing": {"ui": "vibe:a"}},
    "workers": [],
}
print("\n".join(views.render(doc, "models", 110, {"models": {"row": 0}})))
PYEOF
)"
if grep -qF "BEST PER CATEGORY" <<<"$categories_out" &&
  grep -qE 'ui +vibe:b +100% of 3 runs +vibe:a' <<<"$categories_out" &&
  grep -qE 'tests +not enough runs +2 of 3 runs +-' <<<"$categories_out" &&
  grep -qE 'vibe +b +3 +3 +100% +.* +ui$' <<<"$categories_out"; then
  printf 'ok   %s\n' "models tab shows the best model per category"
  PASS=$((PASS + 1))
else
  printf 'FAIL models tab shows the best model per category\n'
  printf '%s\n' "$categories_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A model row is the model's long-term record: its best categories, then each
# week's pass ratio as a bar, then its own per-category numbers.
history_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import views

doc = {
    "usage": {
        "groups": [
            {"model": "vibe:a", "runs": 4, "passed": 3, "pass_rate": 75},
            {"model": "vibe:b", "runs": 3, "passed": 3, "pass_rate": 100},
        ],
        "categories": [
            {"category": "ui", "model": "vibe:a", "runs": 4, "passed": 3, "pass_rate": 75},
            {"category": "ui", "model": "vibe:b", "runs": 3, "passed": 3, "pass_rate": 100},
            {"category": "tests", "model": "vibe:a", "runs": 2, "passed": 1, "pass_rate": 50},
        ],
        "picks": [{"category": "ui", "model": "vibe:b", "runs": 3, "pass_rate": 100,
                   "cost_per_pass": None, "median_s": 50, "reason": "100% of 3 runs"}],
        "history": [
            {"model": "vibe:a", "week": "2026-11-30", "runs": 2, "passed": 2},
            {"model": "vibe:a", "week": "2026-12-07", "runs": 2, "passed": 1},
        ],
    },
    "config": {"routing": {"ui": "vibe:a"}},
    "workers": [],
}
rows = views.models_rows(doc)
row = next(i for i, r in enumerate(rows) if r["kind"] == "model" and r["model"] == "vibe:a")
print("\n".join(views.render(doc, "models", 110, {"models": {"row": row}})))
PYEOF
)"
if grep -qE '2026-11-30 +[^ ]+ +2/2 passed' <<<"$history_out" &&
  grep -qE '2026-12-07 +[^ ]+ +1/2 passed' <<<"$history_out" &&
  grep -qF "best for     -" <<<"$history_out"; then
  printf 'ok   %s\n' "models tab shows a model's weekly record"
  PASS=$((PASS + 1))
else
  printf 'FAIL models tab shows a model'"'"'s weekly record\n'
  printf '%s\n' "$history_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# `s` writes the pick into the routing and `x` clears it: both are core writes,
# so the test records the argv instead of running it.
keys_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import views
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
            {"category": "tests", "model": "vibe:a", "runs": 2, "passed": 1, "pass_rate": 50},
        ],
        "picks": [{"category": "ui", "model": "vibe:b", "runs": 3, "pass_rate": 100,
                   "cost_per_pass": None, "median_s": 50, "reason": "100% of 3 runs"}],
        "history": [],
    },
    "config": {"routing": {"ui": "vibe:a"}},
    "workers": [],
}
screen = Screen()
screen.state["doc"] = doc
seen = []
screen.config_action = lambda *args: seen.append(args)
rows = views.models_rows(doc)
ui = next(i for i, r in enumerate(rows) if r.get("category") == "ui")
screen.state["models"] = {"row": ui}
screen.models_keys(ord("s"))
screen.models_keys(ord("x"))
screen.models_keys(ord("j"))
print("UI", ui, "KEYS", seen, "ROW", screen.state["models"]["row"])
PYEOF
)"
keys="UI 1 KEYS [('set', 'routing.ui', 'vibe:b'), ('set', 'routing.ui', '')] ROW 2"
if grep -qF "$keys" <<<"$keys_out"; then
  printf 'ok   %s\n' "s routes a category to its pick"
  PASS=$((PASS + 1))
else
  printf 'FAIL s routes a category to its pick\n'
  printf '%s\n' "$keys_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

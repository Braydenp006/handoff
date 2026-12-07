# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the Models tab: a model whose latest week fell behind its earlier weeks ---
# A worker that got worse is invisible in the weekly bars alone, so the detail
# says so in words when the drop is large enough to mean anything.

# 100% over five earlier runs, then 1/3 in the latest week: a 67 point fall.
regression_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import views

doc = {
    "usage": {
        "groups": [
            {"model": "vibe:a", "runs": 8, "passed": 6, "pass_rate": 75},
        ],
        "categories": [
            {"category": "ui", "model": "vibe:a", "runs": 4, "passed": 3, "pass_rate": 75},
        ],
        "picks": [{"category": "ui", "model": "vibe:a", "runs": 3, "pass_rate": 75,
                   "cost_per_pass": None, "median_s": 50, "reason": "75% of 4 runs"}],
        "history": [
            {"model": "vibe:a", "week": "2026-11-23", "runs": 3, "passed": 3},
            {"model": "vibe:a", "week": "2026-11-30", "runs": 2, "passed": 2},
            {"model": "vibe:a", "week": "2026-12-07", "runs": 3, "passed": 1},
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
if grep -qF "regression   pass rate fell from 100% (5 runs before) to 33% (2026-12-07, 3 runs)" <<<"$regression_out"; then
  printf 'ok   %s\n' "models tab says when a model's latest week got worse"
  PASS=$((PASS + 1))
else
  printf 'FAIL models tab says when a model'"'"'s latest week got worse\n'
  printf '%s\n' "$regression_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A steady model says nothing: 100% every week.
steady_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import views

doc = {
    "usage": {
        "groups": [
            {"model": "vibe:a", "runs": 6, "passed": 6, "pass_rate": 100},
        ],
        "categories": [
            {"category": "ui", "model": "vibe:a", "runs": 4, "passed": 4, "pass_rate": 100},
        ],
        "picks": [{"category": "ui", "model": "vibe:a", "runs": 3, "pass_rate": 100,
                   "cost_per_pass": None, "median_s": 50, "reason": "100% of 6 runs"}],
        "history": [
            {"model": "vibe:a", "week": "2026-11-30", "runs": 3, "passed": 3},
            {"model": "vibe:a", "week": "2026-12-07", "runs": 3, "passed": 3},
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
if ! grep -qF "regression" <<<"$steady_out"; then
  printf 'ok   %s\n' "models tab keeps quiet about a steady model"
  PASS=$((PASS + 1))
else
  printf 'FAIL models tab keeps quiet about a steady model\n'
  printf '%s\n' "$steady_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The latest week has only two runs, so there is nothing to conclude.
few_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import views

doc = {
    "usage": {
        "groups": [
            {"model": "vibe:a", "runs": 5, "passed": 3, "pass_rate": 60},
        ],
        "categories": [
            {"category": "ui", "model": "vibe:a", "runs": 4, "passed": 2, "pass_rate": 50},
        ],
        "picks": [{"category": "ui", "model": "vibe:a", "runs": 3, "pass_rate": 60,
                   "cost_per_pass": None, "median_s": 50, "reason": "60% of 5 runs"}],
        "history": [
            {"model": "vibe:a", "week": "2026-11-30", "runs": 3, "passed": 3},
            {"model": "vibe:a", "week": "2026-12-07", "runs": 2, "passed": 0},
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
if ! grep -qF "regression" <<<"$few_out"; then
  printf 'ok   %s\n' "models tab needs 3 runs in a week to call it a regression"
  PASS=$((PASS + 1))
else
  printf 'FAIL models tab needs 3 runs in a week to call it a regression\n'
  printf '%s\n' "$few_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the Models tab in plain words: pass ranges, cost per success, stops ---#
# A pass rate is a measurement, not a fact: 29 runs at 86% still leave the
# true rate somewhere in a range, and a success's cost includes the runs that
# failed before it.
quality_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import views
from tui.bench import recommend

groups = [
    {"model": "vibe:a", "runs": 29, "passed": 25, "pass_rate": 86,
     "pass_low": 69, "pass_high": 95, "tokens_per_pass": 140000,
     "seconds_per_pass": 52, "median_tokens": 170000, "median_s": 37,
     "stops": {"passed": 25, "turn_limit": 3, "failed_check": 1},
     "marks": {"clean": 5, "fixed": 2, "rejected": 1, "reviewed": 8}},
    {"model": "vibe:b", "runs": 4, "passed": 0, "pass_rate": 0,
     "pass_low": 0, "pass_high": 49, "tokens_per_pass": None,
     "seconds_per_pass": None, "stops": {"error": 4}},
]
print("PICKS", [(label, g["model"], why) for label, g, why in recommend(groups)])
doc = {"usage": {"groups": groups}, "workers": []}
print("\n".join(views.render(doc, "models", 120, {"bench": {"at": 1.0}})))
detail = {"usage": {"groups": groups}, "workers": []}
print("DETAIL")
print("\n".join(views.render(detail, "models", 120, {"models": {"row": 0}})))
PYEOF
)"
picks="PICKS [('most reliable', 'vibe:a', '86% of 29 runs (likely 69–95%)')"
if grep -qF "$picks" <<<"$quality_out" &&
  grep -qF "'avoid', 'vibe:b'" <<<"$quality_out" &&
  grep -qF "86% (69–95)" <<<"$quality_out" &&
  grep -qF "140.0K · 52s" <<<"$quality_out" &&
  grep -qF "3 turn limit, 1 check" <<<"$quality_out" &&
  grep -qF "5/8 clean" <<<"$quality_out" &&
  grep -qF "no passes yet" <<<"$quality_out" &&
  grep -qF "4 error" <<<"$quality_out" &&
  grep -qF "not reviewed" <<<"$quality_out"; then
  printf 'ok   %s\n' "models table reads in plain words"
  PASS=$((PASS + 1))
else
  printf 'FAIL models table reads in plain words\n'
  printf '%s\n' "$quality_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if grep -qF "likely between 69% and 95%" <<<"$quality_out" &&
  grep -qF "costs 140.0K tokens and 52s" <<<"$quality_out" &&
  grep -qF "3 hit the turn limit" <<<"$quality_out" &&
  grep -qF "1 failed its check" <<<"$quality_out" &&
  grep -qF "2 needed fixes" <<<"$quality_out"; then
  printf 'ok   %s\n' "a model's detail explains its numbers"
  PASS=$((PASS + 1))
else
  printf 'FAIL a model'"'"'s detail explains its numbers\n'
  printf '%s\n' "$quality_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

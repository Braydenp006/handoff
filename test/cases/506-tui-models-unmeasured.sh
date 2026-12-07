# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the Models tab: a configured pair nothing measured is still a row ---
# A model the config offers but no run touched has no numbers, so it never
# reached the MODELS table. It becomes a row anyway, so `m` on it plans the
# samples it still lacks.
unmeasured_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import views
import tui.screen as scr
from tui.screen import Screen

doc = {
    "usage": {
        "groups": [
            {"model": "vibe:a", "runs": 4, "passed": 3, "pass_rate": 75},
        ],
        "categories": [],
        "picks": [],
        "history": [],
    },
    "config": {"routing": {}},
    "workers": [{"name": "vibe", "default_model": "c", "models": ["c", "d"]}],
}

rows = views.models_rows(doc)
print("TAIL", [r["model"] for r in rows[-2:]],
      [r.get("unmeasured") for r in rows[-2:]])
measured = next(r for r in rows if r.get("model") == "vibe:a")
print("MEASURED", measured)

frame = views.render(doc, "models", 110, {"models": {"row": len(rows) - 1}})
# The section headers are drawn in capitals: compare the plain text of each line.
frame = [line[1:] if line[:1] in views.MARKS else line for line in frame]
at = next(i for i, line in enumerate(frame)
          if "CONFIGURED, NOT MEASURED YET" in line)
print("AFTER", frame[at + 1:at + 4])
print("JOINED", any("vibe:c, vibe:d" in line for line in frame))

scr.suite_plan = lambda *a, **k: (["suite all", "  2 benchmark(s), 6 run(s)"], None)
screen = Screen()
screen.state["doc"] = doc
screen.state["models"] = {"row": len(rows) - 1}
screen.models_keys(ord("m"))
print("STAGE", screen.state["bench"]["stage"])
print("ARGV", screen.state["bench"]["multi"][0]["argv"])
PYEOF
)"
if grep -qF "TAIL ['vibe:c', 'vibe:d'] [True, True]" <<<"$unmeasured_out"; then
  printf 'ok   %s\n' "configured pairs nothing measured end the rows"
  PASS=$((PASS + 1))
else
  printf 'FAIL configured pairs nothing measured end the rows\n'
  printf '%s\n' "$unmeasured_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if grep -qF "MEASURED {'kind': 'model', 'model': 'vibe:a'}" <<<"$unmeasured_out"; then
  printf 'ok   %s\n' "a measured model row carries no unmeasured mark"
  PASS=$((PASS + 1))
else
  printf 'FAIL a measured model row carries no unmeasured mark\n'
  printf '%s\n' "$unmeasured_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if grep -qF "AFTER ['    m plans every fixture for it (asks first)', '    vibe:c', '    vibe:d']" <<<"$unmeasured_out" &&
  grep -qF "JOINED False" <<<"$unmeasured_out"; then
  printf 'ok   %s\n' "the section lists them one per line, not comma-joined"
  PASS=$((PASS + 1))
else
  printf 'FAIL the section lists them one per line, not comma-joined\n'
  printf '%s\n' "$unmeasured_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if grep -qF "STAGE suite_confirm" <<<"$unmeasured_out" &&
  grep -qF "'--models', 'd'" <<<"$unmeasured_out" &&
  grep -qF "'--missing'" <<<"$unmeasured_out"; then
  printf 'ok   %s\n' "m on an unmeasured row plans its missing samples"
  PASS=$((PASS + 1))
else
  printf 'FAIL m on an unmeasured row plans its missing samples\n'
  printf '%s\n' "$unmeasured_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

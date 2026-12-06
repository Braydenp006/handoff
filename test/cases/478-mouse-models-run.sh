# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the mouse: a click picks a row in Models and in Run --------------------
# The Models tables and the two Run columns record what a click can pick, with
# the x range each pick covers, so two columns on one line pick their own row.
mouse_models_run_checks() {
  LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys, types
sys.path.insert(0, os.environ["LIB"])
from tui.mouse import on_mouse
from tui import views
from tui.run import new_defaults, new_run

c = types.SimpleNamespace(BUTTON4_PRESSED=0x80000, BUTTON5_PRESSED=0x200000,
                          BUTTON1_CLICKED=4, BUTTON1_PRESSED=2, BUTTON1_RELEASED=1)
names = ["Overview", "Workers", "History"]
height = 30


def check(name, got, want):
    if got == want:
        print("ok   " + name)
    else:
        print("FAIL " + name + f": got {got!r}, want {want!r}")


group = lambda model: {"model": model, "runs": 3, "passed": 3, "pass_rate": 100,
                       "stops": {"passed": 3}, "marks": {}}
doc = {"repo": "/r",
       "usage_global": {
           "repos": 2,
           "categories": [{"category": "bugfix", "model": "vibe:a", "runs": 3,
                           "passed": 3, "pass_rate": 100}],
           "groups": [group("vibe:a"), group("vibe:b")]}}

# --- models: one hit per category row, then one per model row ---------------
state = {}
views.render(doc, "models", 120, state)
hits = [hit for hit in state["hits"] if hit.get("kind") == "models"]
check("models records a hit per category and per model",
      [hit["value"] for hit in hits], [0, 1, 2])
check("the model rows are one line apart",
      [hit["line"] for hit in hits[1:]], [hits[1]["line"] + 0, hits[1]["line"] + 1])
check("models selects the row the cursor is on", state["selected_line"],
      hits[0]["line"] if hits else None)
on_mouse(state, 5, hits[2]["line"] + 2, c.BUTTON1_CLICKED, height, names, c)
check("a click on the second model picks it", state["models"]["row"], 2)

# --- run: run_column says which row each line draws ------------------------
run_state = {"run": new_run(), "rows": 30, "defaults": new_defaults()}
lines, picks = views.run_column(run_state, 0, 48, 22)
check("run_column returns one pick per line", len(picks), len(lines))
check("every line above the count line picks a row",
      all(isinstance(p, int) or p is None for p in picks), True)

# --- run: side by side, one span list per line, none overlapping -----------
lines, spans = views.run_columns({"run": new_run(), "rows": 30,
                                  "defaults": new_defaults()}, 120)
check("run_columns returns one span list per line", len(spans), len(lines))
left_w = 120 * 2 // 5
overlap = []
for span in spans:
    ordered = sorted(span)
    for a, b in zip(ordered, ordered[1:]):
        if a[1] > b[0]:
            overlap.append((a, b))
check("no two spans of one line overlap", overlap, [])
check("both columns are pickable",
      sorted({s[2] for line in spans for s in line}), [0, 1])

# --- run: a click picks the column it lands in -----------------------------
state = {"run": new_run(), "rows": 30, "defaults": new_defaults()}
views.render(doc, "run", 120, state)
hits = [hit for hit in state["hits"] if hit.get("kind") == "run"]
right = next((hit for hit in hits if hit["x0"] == left_w), None)
check("the right column has a hit on its own span", right is not None, True)
if right:
    y = right["line"] + 2
    check("a click in the right column returns that hit",
          on_mouse(state, left_w + 3, y, c.BUTTON1_CLICKED, height, names, c),
          right)
    left = next((hit for hit in hits
                 if hit["line"] == right["line"] and hit["x0"] == 0), None)
    check("the same line at x = 3 is the left column's hit",
          on_mouse(state, 3, y, c.BUTTON1_CLICKED, height, names, c), left)
PYEOF
}

mouse_models_run_out="$(mouse_models_run_checks 2>&1)"
while IFS= read -r mouse_models_run_line; do
  case "$mouse_models_run_line" in
    "ok "*) printf '%s\n' "$mouse_models_run_line"; PASS=$((PASS + 1)) ;;
    *) printf '%s\n' "$mouse_models_run_line"; FAIL=$((FAIL + 1)) ;;
  esac
done <<<"$mouse_models_run_out"

# --- Run is drawn unscrolled: a scrolled log must not shift where a click lands
run_click="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys, types
sys.path.insert(0, os.environ["LIB"])
from tui import mouse
c = types.SimpleNamespace(BUTTON4_PRESSED=0x10000, BUTTON5_PRESSED=0x200000,
                          BUTTON1_CLICKED=4, BUTTON1_PRESSED=2, BUTTON1_RELEASED=1)
state = {"view": 1, "offset": 7, "hits": [{"line": 3, "kind": "run", "value": [0, 2]}]}
hit = mouse.on_mouse(state, 5, 5, 2, 40, ["Overview", "Run"], c)
print("run-hit" if hit and hit["value"] == [0, 2] else f"missed {hit}")
PYEOF
)"
if [[ "$run_click" == run-hit ]]; then
  printf 'ok   %s\n' "a click in Run ignores the log's scroll offset"
  PASS=$((PASS + 1))
else
  printf 'FAIL a click in Run ignores the log scroll offset: %s\n' "$run_click"
  FAIL=$((FAIL + 1))
fi

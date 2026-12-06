# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the mouse: the wheel scrolls, a click picks a row or a tab --------------
# The views record what a click can pick, and mouse.py reads it back: the wheel
# moves the offset, a click in the body picks the row drawn on that line, and a
# click on the tab row switches view.
mouse_checks() {
  LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys, types
sys.path.insert(0, os.environ["LIB"])
from tui.mouse import body_line, on_mouse, pick, tab_at, WHEEL_STEP
from tui import views

c = types.SimpleNamespace(BUTTON4_PRESSED=0x80000, BUTTON5_PRESSED=0x200000,
                          BUTTON1_CLICKED=4, BUTTON1_PRESSED=2, BUTTON1_RELEASED=1)
names = ["Overview", "Workers", "History"]
height = 30


def check(name, got, want):
    if got == want:
        print("ok   " + name)
    else:
        print("FAIL " + name + f": got {got!r}, want {want!r}")


def run(branch, when):
    return {"timestamp": when, "branch": branch, "model": "vibe:m",
            "acceptance": "PASS", "repo": "/r", "total_tokens": 100,
            "duration_s": 10, "cost": 0.1}


doc = {"repo": "/r",
       "usage": {"groups": [{"model": "vibe:m", "runs": 2, "passed": 2, "pass_rate": 100}],
                 "recent": [run("handoff/alpha", "2026-12-04T00:00:00Z"),
                            run("handoff/beta", "2026-12-03T00:00:00Z")]},
       "workers": [{"name": "vibe", "installed": True},
                   {"name": "opencode", "installed": True}]}

# --- the tabs are where draw() puts them ------------------------------------
# " 1 Overview " is 12 wide, so the second tab starts at 14.
check("tab_at(2) is the first tab", tab_at(2, ["Overview", "Workers"]), 0)
check("tab_at(14) is the second tab", tab_at(14, ["Overview", "Workers"]), 1)
check("a column past the tabs is no tab", tab_at(200, ["Overview", "Workers"]), None)

# --- the wheel scrolls, and stops at the top --------------------------------
state = {"offset": 0}
on_mouse(state, 40, 10, c.BUTTON5_PRESSED, height, names, c)
check("one notch down is WHEEL_STEP lines", state["offset"], WHEEL_STEP)
on_mouse(state, 40, 10, c.BUTTON4_PRESSED, height, names, c)
check("one notch up is back where it was", state["offset"], 0)
on_mouse(state, 40, 10, c.BUTTON4_PRESSED, height, names, c)
check("the wheel never goes above the top", state["offset"], 0)

# --- history: two runs, two hits, the first selected -----------------------
state = {"review": {"stage": "browse", "index": 0, "branch": ""}}
views.render(doc, "history", 120, state)
hits = [hit for hit in state["hits"] if hit.get("kind") == "history"]
check("history records one hit per run", len(hits), 2)
check("history selects the run the cursor is on",
      state["selected_line"], hits[0]["line"] if hits else None)
check("the hits are one line apart", hits[1]["line"] - hits[0]["line"] if len(hits) == 2 else None, 1)
on_mouse(state, 5, hits[1]["line"] + 2, c.BUTTON1_CLICKED, height, names, c)
check("a click on the second run picks it", state["review"]["index"], 1)

# --- workers: the same, on the worker list ---------------------------------
state = {"worker": 0}
views.render(doc, "workers", 120, state)
hits = [hit for hit in state["hits"] if hit.get("kind") == "worker"]
check("workers records one hit per worker", len(hits), 2)
check("workers selects the worker the cursor is on",
      state["selected_line"], hits[0]["line"] if hits else None)
on_mouse(state, 5, hits[1]["line"] + 2, c.BUTTON1_PRESSED, height, names, c)
check("a click on the second worker picks it", state["worker"], 1)

# --- the tab row switches view ---------------------------------------------
state = {"view": 0, "offset": 7}
on_mouse(state, 14, height - 2, c.BUTTON1_CLICKED, height, ["Overview", "Workers"], c)
check("a click on the tab row switches view", state["view"], 1)
check("switching view starts at the top", state["offset"], 0)
PYEOF
}

mouse_out="$(mouse_checks 2>&1)"
while IFS= read -r mouse_line; do
  case "$mouse_line" in
    "ok "*) printf '%s\n' "$mouse_line"; PASS=$((PASS + 1)) ;;
    *) printf '%s\n' "$mouse_line"; FAIL=$((FAIL + 1)) ;;
  esac
done <<<"$mouse_out"

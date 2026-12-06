# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the setup screen answers the mouse --------------------------------------
# A click on a tab switches stage, a click on a row's line puts the cursor on
# that row, and the wheel moves the cursor. The form records which output line
# each row was drawn on, so a click lands on the row it looks like it lands on —
# including inside a windowed stage, where the "… above/below" lines pick none.
mouse_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.setup import Setup
from tui.style import plain


def run(*args):
    return 0, "", ""


form = Setup({"config": {"default_worker": "agy"}}, run, lambda label: "")

# A click on the Workers tab: the tab line is line 1, and "Workers" sits inside
# its span, eight columns in for "  SETUP ".
out = form.lines(100, room=40)
form.click(1, plain(out[1]).index("Workers"))
print("tab click stage:", form.stage)

# Settings (stage 4): a click on the line of row 2 makes it the cursor row.
form.go(4)
out = form.lines(100, room=40)
line = sorted(ln for ln, row in form.hits.items() if row == 2)[0]
form.click(line, 3)
print("settings click:", form.index)

# The wheel moves the cursor and stops at both ends.
form.go(4)
form.lines(100, room=40)
start = form.index
form.wheel(1)
moved = form.index
form.wheel(-1)
print("wheel back:", form.index == start, "moved:", moved != start)
form.index = 0
form.wheel(-1)
print("wheel top:", form.index)

# A windowed stage: every line a click picks is a real row, never the count of
# what the window left out.
form.go(3)
form.index = 4
out = form.lines(100, room=12)
picked = [plain(out[ln]) for ln in sorted(form.hits)]
print("narrow hits:", len(form.hits))
print("narrow clean:", all("line(s) above" not in text and "line(s) below" not in text
                           for text in picked))
PYEOF
)"

if grep -qF 'tab click stage: 1' <<<"$mouse_out" &&
  grep -qF 'settings click: 2' <<<"$mouse_out" &&
  grep -qF 'wheel back: True moved: True' <<<"$mouse_out" &&
  grep -qF 'wheel top: 0' <<<"$mouse_out" &&
  ! grep -qF 'narrow hits: 0' <<<"$mouse_out" &&
  grep -qF 'narrow clean: True' <<<"$mouse_out"; then
  printf 'ok   %s\n' "the setup screen takes a click on a tab or a row and the wheel on the cursor"
  PASS=$((PASS + 1))
else
  printf 'FAIL the setup screen takes a click on a tab or a row and the wheel on the cursor\n'
  printf '%s\n' "$mouse_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the setup screen's Settings stage picks a colour theme ------------------
# Settings is the fifth stage: one row per theme, space picks one, and the plan
# writes ui.theme through the core like every other setting. A theme the config
# already has is not rewritten.
themes_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.setup import STAGES, Setup
from tui.style import plain

calls = []


def run(*args):
    calls.append(args)
    return 0, "", ""


form = Setup({"config": {"default_worker": "agy"}}, run, lambda label: "")
print("stages:", form.stage)
print("fourth:", STAGES[4])
form.go(4)
body = " ".join(plain(line) for line in form.lines(100))
print("settings stage:", "colour-blind" in body and "high-contrast" in body)
print("rows:", " ".join(name for _kind, name, _v in form.rows))
print("untouched plan:", json.dumps([args for args, _label in form.planned()]))

row = [i for i, r in enumerate(form.rows) if r[1] == "colour-blind"][0]
form.index = row
form.key(ord(" "))
print("picked plan:", json.dumps([args for args, _label in form.planned()]))
print("picked rows:", " | ".join(plain(line) for line in form.lines(100)
                                 if "colour-blind" in plain(line)))

saved = Setup({"theme": "mono", "config": {"default_worker": "agy"}}, run,
              lambda label: "")
saved.go(4)
print("saved:", json.dumps([args for args, _label in saved.planned()]))
print("saved rows:", " | ".join(plain(line) for line in saved.lines(100)
                                if "mono" in plain(line)))
PYEOF
)"

if grep -qF 'fourth: Settings' <<<"$themes_out" &&
  grep -qF 'settings stage: True' <<<"$themes_out" &&
  grep -qF 'rows: default high-contrast colour-blind mono' <<<"$themes_out" &&
  ! grep -qF 'ui.theme' <<<"$(grep -F 'untouched plan:' <<<"$themes_out")" &&
  grep -qF 'picked plan: [["config", "--user", "set", "ui.theme", "colour-blind"]]' <<<"$themes_out" &&
  grep -qF 'colour-blind (chosen)' <<<"$themes_out" &&
  grep -qF 'saved: []' <<<"$themes_out" &&
  grep -qF 'mono (chosen)' <<<"$themes_out"; then
  printf 'ok   %s\n' "setup's Settings stage picks a theme and plans ui.theme"
  PASS=$((PASS + 1))
else
  printf 'FAIL setup'"'"'s Settings stage picks a theme and plans ui.theme\n'
  printf '%s\n' "$themes_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

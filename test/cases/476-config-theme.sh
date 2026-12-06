# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- ui.theme: a machine setting, a theme name, reported by status ------
theme_repo="$(new_repo)"
theme_status() { (cd "$theme_repo" && "$HANDOFF" status --json 2>/dev/null | jq -r .theme); }
set +e
before="$(theme_status)"
"$HANDOFF" config --user set ui.theme colour-blind >/dev/null 2>&1
set_rc=$?
after="$(theme_status)"
"$HANDOFF" config --user set ui.theme "Pink!" >/dev/null 2>&1
bad_rc=$?
(cd "$theme_repo" && "$HANDOFF" config set ui.theme mono >/dev/null 2>&1)
repo_rc=$?
"$HANDOFF" config --user set ui.theme default >/dev/null 2>&1
set -e
if [[ "$before" == default && "$set_rc" -eq 0 && "$after" == colour-blind &&
  "$bad_rc" -eq 3 && "$repo_rc" -eq 3 ]]; then
  printf 'ok   %s\n' "ui.theme is set with --user, validated, and shown by status"
  PASS=$((PASS + 1))
else
  printf 'FAIL ui.theme: before=%s set=%s after=%s bad=%s repo=%s\n' \
    "$before" "$set_rc" "$after" "$bad_rc" "$repo_rc"
  FAIL=$((FAIL + 1))
fi

# --- ui.background: theme or terminal, a machine setting, reported by status --
set +e
bg_before="$(cd "$theme_repo" && "$HANDOFF" status --json 2>/dev/null | jq -r .background)"
"$HANDOFF" config --user set ui.background terminal >/dev/null 2>&1
bg_rc=$?
bg_after="$(cd "$theme_repo" && "$HANDOFF" status --json 2>/dev/null | jq -r .background)"
"$HANDOFF" config --user set ui.background black >/dev/null 2>&1
bg_bad=$?
"$HANDOFF" config --user set ui.background theme >/dev/null 2>&1
set -e
if [[ "$bg_before" == theme && "$bg_rc" -eq 0 && "$bg_after" == terminal && "$bg_bad" -eq 3 ]]; then
  printf 'ok   %s\n' "ui.background is theme or terminal, and shown by status"
  PASS=$((PASS + 1))
else
  printf 'FAIL ui.background: before=%s set=%s after=%s bad=%s\n' \
    "$bg_before" "$bg_rc" "$bg_after" "$bg_bad"
  FAIL=$((FAIL + 1))
fi

# The Settings stage's last row switches it, the plan writes it, and the theme
# preview is untouched while the cursor is on that row.
bg_setup="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.setup import Setup, STAGES
from tui.style import THEMES
form = Setup({"theme": "nord"}, lambda *a: (0, "", ""), lambda label: "")
form.go(STAGES.index("Settings"))
assert form.rows[-1][0] == "background" and len(form.rows) == len(THEMES) + 1
form.index = len(form.rows) - 1
assert form.preview_theme() == "nord"
assert "the theme's own" in "\n".join(form.lines(120))
form.key(ord(" "))
assert form.facts["background"] == "terminal"
assert (["config", "--user", "set", "ui.background", "terminal"], "ui.background = terminal") in form.planned()
form.key(ord(" "))
assert not any("ui.background" in label for _args, label in form.planned())
print("ok")
PYEOF
)"
if [[ "$bg_setup" == ok ]]; then
  printf 'ok   %s\n' "the Settings stage switches the background and plans the write"
  PASS=$((PASS + 1))
else
  printf 'FAIL the Settings stage background row\n'
  printf '%s\n' "$bg_setup" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

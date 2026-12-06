# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the named palettes are a consistent set, and the Settings stage previews -
# Every palette belongs to a theme, every index is an xterm-256 index or None,
# and the theme list has no duplicates. On Settings the cursor row is the theme
# the screen paints with, so "j" changes the look before space keeps it.
palettes_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.setup import Setup
from tui.style import PALETTES, THEMES

keys = ["bg", "fg", "head", "ok", "bad", "warn", "strong"]
names = [name for name, _what in THEMES]

print("theme count:", len(names))
print("unique:", len(set(names)) == len(names))
print("orphan palettes:", [name for name in PALETTES if name not in names])
print("missing keys:", [name for name, p in PALETTES.items()
                         if sorted(p) != sorted(keys)])
bad = [(name, key, value) for name, p in PALETTES.items() for key, value in p.items()
       if value is not None and not (isinstance(value, int) and 0 <= value <= 255)]
print("out of range:", bad)
print("palettes:", len(PALETTES))


def run(*args):
    return 0, "", ""


form = Setup({"config": {"default_worker": "agy"}}, run, lambda label: "")
form.go(4)
first = form.preview_theme()
print("preview is cursor row:", first == form.rows[form.index][1])
form.key(ord("j"))
second = form.preview_theme()
print("preview moved:", second != first, second == form.rows[form.index][1])
print("both are themes:", first in names and second in names)

form.go(3)
print("other stage:", form.preview_theme() == form.facts["theme"])
PYEOF
)"

if grep -qF 'theme count: 16' <<<"$palettes_out" &&
  grep -qF 'unique: True' <<<"$palettes_out" &&
  grep -qF 'orphan palettes: []' <<<"$palettes_out" &&
  grep -qF 'missing keys: []' <<<"$palettes_out" &&
  grep -qF 'out of range: []' <<<"$palettes_out" &&
  grep -qF 'palettes: 12' <<<"$palettes_out" &&
  grep -qF 'preview is cursor row: True' <<<"$palettes_out" &&
  grep -qF 'preview moved: True True' <<<"$palettes_out" &&
  grep -qF 'both are themes: True' <<<"$palettes_out" &&
  grep -qF 'other stage: True' <<<"$palettes_out"; then
  printf 'ok   %s\n' "the named palettes are consistent and Settings previews them"
  PASS=$((PASS + 1))
else
  printf 'FAIL the named palettes are consistent and Settings previews them\n'
  printf '%s\n' "$palettes_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

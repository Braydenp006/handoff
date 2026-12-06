# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the Planned tab: the gap, and where each gap is written ------------------
# Every block names an idea the docs propose and the code does not do, then the
# file it comes from, so a reader can open the section instead of trusting the
# line. The lines are drawn at the width, and no idea that is already built is
# listed as missing.
planned_lines() { # <width> -> lines, unstyled
  WIDTH="$1" LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.style import plain
from tui.views import view_planned

for line in view_planned({}, {}, width=int(os.environ["WIDTH"])):
    print(plain(line))
PYEOF
}

for w in 60 100; do
  planned_out="$(planned_lines "$w" 2>&1)"

  too_wide="$(awk -v w="$w" 'length($0) > w { print length($0) ": " $0 }' <<<"$planned_out")"
  if [[ -z "$too_wide" ]]; then
    printf 'ok   %s\n' "the planned tab wraps every line to $w columns"
    PASS=$((PASS + 1))
  else
    printf 'FAIL the planned tab wraps every line to %s columns\n' "$w"
    sed 's/^/    /' <<<"$too_wide"
    FAIL=$((FAIL + 1))
  fi

  sources="$(grep -c 'from docs/' <<<"$planned_out" || true)"
  if [[ "$sources" -ge 6 ]]; then
    printf 'ok   %s\n' "at $w columns it names a source for $sources ideas"
    PASS=$((PASS + 1))
  else
    printf 'FAIL at %s columns it names %s sources, wanted 6 or more\n' "$w" "$sources"
    sed 's/^/    /' <<<"$planned_out"
    FAIL=$((FAIL + 1))
  fi

  missing=""
  while read -r path; do
    [[ -n "$path" ]] || continue
    [[ -f "$ROOT/$path" ]] || missing+="$path "
  done < <(grep -o 'from docs/[^ §]*' <<<"$planned_out" | sed 's/^from //' | sort -u)
  if [[ -z "$missing" ]]; then
    printf 'ok   %s\n' "at $w columns every source it names exists in the repo"
    PASS=$((PASS + 1))
  else
    printf 'FAIL at %s columns it names a file that is not there: %s\n' "$w" "$missing"
    FAIL=$((FAIL + 1))
  fi
done

built_out="$(planned_lines 100 2>&1)"
if ! grep -qF 'Quotas are built' <<<"$built_out"; then
  printf 'ok   %s\n' "built things are not listed as gaps"
  PASS=$((PASS + 1))
else
  printf 'FAIL built things are not listed as gaps\n'
  sed 's/^/    /' <<<"$built_out"
  FAIL=$((FAIL + 1))
fi

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the Overview's sweep line: how far a sweep got, and that it is over ------
# A sweep is a fact the core counts; the view prints it above the running runs,
# says "sweep finished" once it is done, and drops the bar before it lets a
# number fall off a narrow terminal.
overview_sweep() { # <width> <sweeps-json|none> -> lines, unstyled
  WIDTH="$1" SWEEPS="$2" LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.style import plain
from tui.views import view_overview

doc = {}
sweeps = json.loads(os.environ["SWEEPS"])
if sweeps is not None:
    doc["sweeps"] = sweeps
for line in view_overview(doc, {}, width=int(os.environ["WIDTH"])):
    print(plain(line))
PYEOF
}

# The sweep section is the heading plus the lines under it; the rest of the
# Overview is not this test's business.
sweep_block() {
  awk '/SWEEP/ { found = 1 } found && /^[[:space:]]*$/ { exit } found { print }'
}

RUNNING='[{"id": "s1", "suite": "hard", "state": "running", "done": 59, "total": 216, "elapsed_s": 134}]'
FINISHED='[{"id": "s1", "suite": "hard", "state": "done", "done": 216, "total": 216, "elapsed_s": 754}]'
LONG='[{"id": "s2", "suite": "a-great-long-suite-name", "state": "running", "done": 59, "total": 216, "elapsed_s": 134}]'

for w in 60 100; do
  live="$(overview_sweep "$w" "$RUNNING" 2>&1)"
  missing=""
  for want in '59/216' '27%' 'running'; do
    grep -qF -- "$want" <<<"$live" || missing+="'$want' "
  done
  if [[ -z "$missing" ]]; then
    printf 'ok   %s\n' "at $w columns a running sweep shows its count, its percent and that it runs"
    PASS=$((PASS + 1))
  else
    printf 'FAIL at %s columns a running sweep is missing %s\n' "$w" "$missing"
    sed 's/^/    /' <<<"$live"
    FAIL=$((FAIL + 1))
  fi

  block="$(sweep_block <<<"$live")"
  over="$(awk -v w="$w" 'length($0) > w { print length($0) ": " $0 }' <<<"$block")"
  if [[ -z "$over" ]]; then
    printf 'ok   %s\n' "at $w columns the sweep line stays within $w characters"
    PASS=$((PASS + 1))
  else
    printf 'FAIL at %s columns the sweep line is wider than %s\n' "$w" "$w"
    sed 's/^/    /' <<<"$over"
    FAIL=$((FAIL + 1))
  fi

  done_out="$(overview_sweep "$w" "$FINISHED" 2>&1)"
  if grep -qF 'sweep finished' <<<"$done_out"; then
    printf 'ok   %s\n' "at $w columns a finished sweep says so"
    PASS=$((PASS + 1))
  else
    printf 'FAIL at %s columns a finished sweep does not say it finished\n' "$w"
    sed 's/^/    /' <<<"$done_out"
    FAIL=$((FAIL + 1))
  fi

  none_out="$(overview_sweep "$w" 'null' 2>&1)"
  if grep -q 'SWEEP' <<<"$none_out"; then
    printf 'FAIL at %s columns the overview shows a sweep section with no sweeps\n' "$w"
    sed 's/^/    /' <<<"$none_out"
    FAIL=$((FAIL + 1))
  else
    printf 'ok   %s\n' "at $w columns no sweeps means no sweep section"
    PASS=$((PASS + 1))
  fi
done

# A suite name long enough to push the row past 60: the bar goes, the numbers stay.
long_out="$(overview_sweep 60 "$LONG" 2>&1)"
long_over="$(awk 'length($0) > 60 { print length($0) ": " $0 }' <<<"$(sweep_block <<<"$long_out")")"
if [[ -z "$long_over" ]] && grep -qF '59/216' <<<"$long_out"; then
  printf 'ok   %s\n' "at 60 columns a long suite name drops the bar, not the count"
  PASS=$((PASS + 1))
else
  printf 'FAIL at 60 columns a long suite name keeps its count and stays within 60\n'
  sed 's/^/    /' <<<"$long_out"
  FAIL=$((FAIL + 1))
fi

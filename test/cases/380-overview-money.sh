# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the overview's money line -----------------------------------------------
# The view reads .usage.savings.money and prints it under the token tally: the
# figure and the run counts when the core priced something, the reason when it
# did not, and nothing at all when no money object is there.
money_lines() { # <savings json> [width] -> the overview lines, unstyled
  SAVINGS="$1" WIDTH="${2:-100}" LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.style import plain
from tui.views import view_overview

doc = {"repo": "/r", "usage": {"totals": {"runs": 2, "passed": 2, "failed": 0, "pass_rate": 100},
                "savings": json.loads(os.environ["SAVINGS"])}}
for line in view_overview(doc, width=int(os.environ["WIDTH"])):
    print(plain(line))
PYEOF
}

tokens='{"delegated": 7000, "claude": 3000, "delegated_runs": 1, "claude_runs": 1}'
priced='{"delegated": 7000, "claude": 3000, "delegated_runs": 1, "claude_runs": 1}'
priced_savings="{\"tokens\": $priced, \"money\": {\"baseline_model\": \"claude-sonnet-4-5\", \"usd\": 4.5, \"priced_runs\": 1, \"unpriced_runs\": 1, \"estimated\": true, \"reason\": null}}"
unpriced_savings="{\"tokens\": $tokens, \"money\": {\"baseline_model\": \"claude-sonnet-4-5\", \"usd\": null, \"priced_runs\": 0, \"unpriced_runs\": 1, \"estimated\": false, \"reason\": \"no claude model is configured: set workers.claude.default\"}}"
no_money="{\"tokens\": $tokens}"

priced_out="$(money_lines "$priced_savings" 2>&1)"
if grep -qF '~$4.50 saved vs claude-sonnet-4-5 (1 run, 1 unpriced)' <<<"$priced_out" &&
  grep -qF '(1 run)' <<<"$priced_out" && ! grep -qF '(1 runs)' <<<"$priced_out"; then
  printf 'ok   %s\n' "overview prints the money the tally saved"
  PASS=$((PASS + 1))
else
  printf 'FAIL overview prints the money the tally saved\n'
  sed 's/^/    /' <<<"$priced_out"
  FAIL=$((FAIL + 1))
fi

unpriced_out="$(money_lines "$unpriced_savings" 2>&1)"
if grep -qF 'n/a - no claude model' <<<"$unpriced_out"; then
  printf 'ok   %s\n' "overview says why the money is unknown"
  PASS=$((PASS + 1))
else
  printf 'FAIL overview says why the money is unknown\n'
  sed 's/^/    /' <<<"$unpriced_out"
  FAIL=$((FAIL + 1))
fi

narrow_out="$(money_lines "$priced_savings" 40 2>&1)"
narrow_usage="$(sed -n '/USAGE/,$p' <<<"$narrow_out")"
if [[ -z "$(awk 'length > 40' <<<"$narrow_usage")" ]] &&
  grep -qF 'money     ~$4.50 saved' <<<"$narrow_usage"; then
  printf 'ok   %s\n' "overview money fits width 40"
  PASS=$((PASS + 1))
else
  printf 'FAIL overview money fits width 40\n'
  awk 'length > 40 {print "    long(" length "): " $0}' <<<"$narrow_usage"
  sed 's/^/    /' <<<"$narrow_out"
  FAIL=$((FAIL + 1))
fi

bare_out="$(money_lines "$no_money" 2>&1)"
if ! grep -q 'money' <<<"$bare_out"; then
  printf 'ok   %s\n' "overview omits the money line without a money object"
  PASS=$((PASS + 1))
else
  printf 'FAIL overview omits the money line without a money object\n'
  sed 's/^/    /' <<<"$bare_out"
  FAIL=$((FAIL + 1))
fi

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: overview prints the tally ----------------------------------------
# The overview reads .usage.savings and nothing else: both figures on one line,
# wrapped (never clipped) at a narrow width, and absent without usage.csv.
dir="$(savings_repo)"
set +e
overview="$(cd "$dir" && HANDOFF_ASCII=1 PATH="$FAKE_BIN:$PATH" \
  "$ROOT/bin/handoff-tui" --dump overview 2>&1)"
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF "7.0K tokens delegated (2 runs)" <<<"$overview" &&
  grep -qF "3.0K sent to claude (2 runs)" <<<"$overview"; then
  printf 'ok   %s\n' "overview prints the saved token tally"
  PASS=$((PASS + 1))
else
  printf 'FAIL overview prints the saved token tally: exit %s\n' "$rc"
  sed 's/^/    /' <<<"$overview" | sed -n '/USAGE/,/RECENT/p'
  FAIL=$((FAIL + 1))
fi

# At width 40 the same figures wrap instead of overflowing the line.
set +e
narrow="$(cd "$dir" && HANDOFF_ASCII=1 PATH="$FAKE_BIN:$PATH" \
  "$ROOT/bin/handoff-tui" --dump overview --width 40 2>&1)"
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && [[ -z "$(awk 'length > 40' <<<"$narrow")" ]] &&
  grep -qF "7.0K delegated (2 runs)" <<<"$narrow" &&
  grep -qF "3.0K to claude (2 runs)" <<<"$narrow"; then
  printf 'ok   %s\n' "overview tally fits width 40"
  PASS=$((PASS + 1))
else
  printf 'FAIL overview tally fits width 40: exit %s\n' "$rc"
  awk 'length > 40 {print "    long(" length "): " $0}' <<<"$narrow"
  sed 's/^/    /' <<<"$narrow" | sed -n '/USAGE/,/RECENT/p'
  FAIL=$((FAIL + 1))
fi

# Without usage.csv there is no savings object, so no line either.
dir="$(new_repo)"
set +e
bare="$(cd "$dir" && HANDOFF_ASCII=1 PATH="$FAKE_BIN:$PATH" \
  "$ROOT/bin/handoff-tui" --dump overview 2>&1)"
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && ! grep -q "tokens delegated" <<<"$bare"; then
  printf 'ok   %s\n' "overview omits the tally without usage.csv"
  PASS=$((PASS + 1))
else
  printf 'FAIL overview omits the tally without usage.csv: exit %s\n' "$rc"
  sed 's/^/    /' <<<"$bare" | sed -n '/USAGE/,$p'
  FAIL=$((FAIL + 1))
fi


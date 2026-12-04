# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: handoff-report token tally ---------------------------------------
# The tally is a fact, not an estimate: tokens a non-claude worker spent are
# tokens claude never saw. Two claude rows and two delegated rows, one of each
# on each side of the --since line.
# --since narrows the tally the same way it narrows every other aggregation.
dir="$(savings_repo)"
set +e
savings="$(cd "$dir" && "$ROOT/bin/handoff-report" --since 2026-12-02 --json)"
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && jq -e '
  .savings.window == "2026-12-02"
  and .savings.tokens.delegated == 3000 and .savings.tokens.delegated_runs == 1
  and .savings.tokens.sent_to_claude == 1000 and .savings.tokens.claude_runs == 1' \
  <<<"$savings" >/dev/null 2>&1; then
  printf 'ok   %s\n' "report savings honors --since"
  PASS=$((PASS + 1))
else
  printf 'FAIL report savings honors --since: exit %s\n' "$rc"
  sed 's/^/    /' <<<"$savings"
  FAIL=$((FAIL + 1))
fi

# Without a window the tally is exactly the non-claude total_tokens, and the
# prose gains the same two numbers under the totals.
set +e
savings="$(cd "$dir" && "$ROOT/bin/handoff-report" --json)"
prose="$(cd "$dir" && "$ROOT/bin/handoff-report" 2>&1)"
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.savings.window == null
    and .savings.tokens == {delegated: 7000, sent_to_claude: 3000,
      delegated_runs: 2, claude_runs: 2}' <<<"$savings" >/dev/null 2>&1 &&
  grep -qF "tokens: 7,000 delegated, 3,000 sent to claude" <<<"$prose"; then
  printf 'ok   %s\n' "report savings counts the non-claude tokens"
  PASS=$((PASS + 1))
else
  printf 'FAIL report savings counts the non-claude tokens: exit %s\n' "$rc"
  sed 's/^/    /' <<<"$savings"
  sed 's/^/    /' <<<"$prose" | tail -20
  FAIL=$((FAIL + 1))
fi

# status embeds the report as .usage, so the TUI reads the same savings object.
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json >"$dir/status.json" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  [[ "$(jq -c '.usage.savings' "$dir/status.json" 2>/dev/null)" == "$(jq -c '.savings' <<<"$savings")" ]]; then
  printf 'ok   %s\n' "status usage savings match the report"
  PASS=$((PASS + 1))
else
  printf 'FAIL status usage savings match the report: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/status.json"
  FAIL=$((FAIL + 1))
fi

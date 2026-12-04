# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: the tally counts only runs that passed ----------------------------
# A failed delegated run's tokens were not a saving, so it stays out of the
# delegated tally. Claude's spend counts either way: it is what claude paid.
dir="$(new_repo)"
mkdir -p "$dir/.handoff"
cat >"$dir/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,agy_status,worker_status,duration_s,input_tokens,output_tokens,thinking_tokens,total_tokens,files_changed,acceptance,cache_read_tokens,steps,rounds
2026-12-01T10:00:00Z,handoff/a,vibe:m1,SUCCESS,done,200,2000,200,0,4000,2,PASS,1000,20,2
2026-12-01T11:00:00Z,handoff/b,agy:m2,SUCCESS,done,70,700,70,0,9000,2,FAIL,0,,1
2026-12-01T12:00:00Z,handoff/c,claude:sonnet,SUCCESS,done,100,1000,100,0,2000,3,FAIL,500,10,1
CSV

set +e
savings="$(cd "$dir" && "$ROOT/bin/handoff-report" --json)"
prose="$(cd "$dir" && "$ROOT/bin/handoff-report" 2>&1)"
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.savings.tokens == {delegated: 4000, sent_to_claude: 2000,
      delegated_runs: 1, claude_runs: 1}' <<<"$savings" >/dev/null 2>&1 &&
  grep -qF "tokens: 4,000 delegated, 2,000 sent to claude" <<<"$prose"; then
  printf 'ok   %s\n' "report savings counts only the passed delegated runs"
  PASS=$((PASS + 1))
else
  printf 'FAIL report savings counts only the passed delegated runs: exit %s\n' "$rc"
  sed 's/^/    /' <<<"$savings"
  sed 's/^/    /' <<<"$prose" | tail -20
  FAIL=$((FAIL + 1))
fi

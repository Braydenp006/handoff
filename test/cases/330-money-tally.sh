# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: the report prices the money a passed delegation saved ------------
# A passed non-claude run saves what claude would have charged for the same
# tokens. A run with its own cost_usd uses that (0 is a real cost); a run with
# no cost and no price is counted as unpriced, not summed.
dir="$(new_repo)"
mkdir -p "$dir/.handoff"
cat >"$dir/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,agy_status,worker_status,duration_s,input_tokens,output_tokens,thinking_tokens,total_tokens,files_changed,acceptance,cache_read_tokens,steps,rounds,provider,model_requested,model_used,cost_usd
2026-12-01T10:00:00Z,handoff/a,vibe:m1,SUCCESS,done,200,1000000,100000,0,4000,2,PASS,0,20,2,vibe,,,0
2026-12-01T11:00:00Z,handoff/b,agy:m2,SUCCESS,done,70,5000,500,0,9000,2,PASS,0,,1,agy,,,
2026-12-01T12:00:00Z,handoff/c,claude:x,SUCCESS,done,100,1000,100,0,2000,3,PASS,500,10,1,claude,,,
CSV
(cd "$dir" && "$ROOT/bin/handoff" config set workers.claude.default claude-sonnet-4-5 >/dev/null)
(cd "$dir" && "$ROOT/bin/handoff" config --user set prices.claude-sonnet-4-5.in 3 >/dev/null)
(cd "$dir" && "$ROOT/bin/handoff" config --user set prices.claude-sonnet-4-5.out 15 >/dev/null)

set +e
savings="$(cd "$dir" && "$ROOT/bin/handoff-report" --json)"
prose="$(cd "$dir" && "$ROOT/bin/handoff-report" 2>&1)"
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.savings.money == {baseline_model: "claude-sonnet-4-5", usd: 4.5,
      priced_runs: 1, unpriced_runs: 1, estimated: true, reason: ""}' <<<"$savings" >/dev/null 2>&1 &&
  grep -qF "money: ~\$4.50 saved over 1 run(s) (1 unpriced)" <<<"$prose"; then
  printf 'ok   %s\n' "report prices the money a passed delegated run saved"
  PASS=$((PASS + 1))
else
  printf 'FAIL report prices the money a passed delegated run saved: exit %s\n' "$rc"
  sed 's/^/    /' <<<"$savings"
  sed 's/^/    /' <<<"$prose" | tail -20
  FAIL=$((FAIL + 1))
fi

# --- Batch: no claude model means no estimate, and the report says why -------
# Without workers.claude.default there is nothing to compare against, so the
# number is null rather than a guess.
empty="$(new_repo)"
mkdir -p "$empty/.handoff"
cp "$dir/.handoff/usage.csv" "$empty/.handoff/usage.csv"

set +e
savings="$(cd "$empty" && "$ROOT/bin/handoff-report" --json)"
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.savings.money.usd == null and
      (.savings.money.reason | startswith("no claude model"))' <<<"$savings" >/dev/null 2>&1; then
  printf 'ok   %s\n' "report refuses to guess money with no claude model configured"
  PASS=$((PASS + 1))
else
  printf 'FAIL report refuses to guess money with no claude model configured: exit %s\n' "$rc"
  sed 's/^/    /' <<<"$savings"
  FAIL=$((FAIL + 1))
fi

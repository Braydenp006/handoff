# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: a saved figure that came from a price, not from a bill -----------
# `saved` is claude's side minus this row's side. A side that reported a cost is
# the record and always wins; a side that reported none is estimated from the
# tokens it used and the price `handoff prices` holds for its model. The two are
# never added into one number that hides which half was assumed: an estimate is
# printed with a ~, a mixed pair reports no figure at all, and a model nobody
# priced stays n/a rather than becoming $0.00.
est_env() { # <repo> -> the environment lines for one estimate case
  printf '%s\n' "XDG_CONFIG_HOME=$1/.home/config" "XDG_CACHE_HOME=$1/.home/cache" \
    "XDG_STATE_HOME=$1/.home/state" "HANDOFF_QUOTA_MODE=local" \
    "PATH=$FAKE_BIN:/usr/bin:/bin"
}
est_run() { # <repo> [VAR=value ...] <command...> — inside the case's own home
  local repo="$1"
  shift
  (cd "$repo" && env $(est_env "$repo") "$@")
}
# The claude side with no bill. The fake always prints total_cost_usd, so the
# stored record is what a worker that reports no cost looks like — agy's shape —
# and cost is decided by that record, never by the zero the core fills in.
est_strip_cost() { # <repo> <worker>
  local repo="$1" worker="$2" branch rid
  branch="$(jq -r --arg w "$worker" '.runs[] | select(.worker == $w) | .branch' \
    "$repo/.handoff/benchmarks"/*/manifest.json | tail -1)"
  rid="$repo/.handoff/runs/${branch//\//_}"
  jq 'del(.cost_usd)' "$rid/last-run.json" >"$rid/last-run.json.tmp" &&
    mv "$rid/last-run.json.tmp" "$rid/last-run.json"
}

# The estimate is arithmetic on a typed price: agy used 10 in and 5 out at
# $3/$15 per Mtok (0.000105), claude used 9000 in, 1200 out and 2000 cache read
# at the same prices plus $0.30 (0.0456), so the row is cheaper by 0.045495.
est_repo="$(new_repo)"
est_brief="$(write_brief 'grep -qx done hello.txt')"
est_run "$est_repo" "$HANDOFF" config --user set prices.est-model.in 3 >/dev/null
est_run "$est_repo" "$HANDOFF" config --user set prices.est-model.out 15 >/dev/null
est_run "$est_repo" "$HANDOFF" config --user set prices.est-model.cache_read 0.3 >/dev/null
set +e
est_run "$est_repo" FAKE_MODE=ok "$HANDOFF" benchmark --workers agy,claude \
  --models est-model "$est_brief" >"$est_repo/out.txt" 2>&1
est_rc=$?
set -e
est_strip_cost "$est_repo" claude
est_json="$(est_run "$est_repo" "$HANDOFF" benchmark show --json 2>/dev/null)"
est_table="$(est_run "$est_repo" "$HANDOFF" benchmark show 2>/dev/null)"
if [[ "$est_rc" -eq 0 ]] &&
  jq -e '.baseline.cost_usd == null and .baseline.basis == "estimated"
    and (.baseline.estimated_usd > 0.045599 and .baseline.estimated_usd < 0.045601)
    and ([.combos[] | select(.worker == "agy")][0].savings
         | .estimated == true and .mixed == false and .measured_usd == null
           and .priced_model == "est-model"
           and (.estimated_usd > 0.045494 and .estimated_usd < 0.045496)
           and .usd == .estimated_usd)
    and ([.combos[] | select(.worker == "claude")][0].savings.estimated_usd == null)' \
    <<<"$est_json" >/dev/null 2>&1 &&
  grep -qE 'agy +est-model +1 +1/1 .* ~\$0\.05' <<<"$est_table" &&
  grep -qF 'baseline: claude estimated ~$0.05 per sample from prices.est-model' <<<"$est_table" &&
  grep -qF 'estimated: agy/est-model, claude/est-model' <<<"$est_table"; then
  printf 'ok   %s\n' "benchmark estimates a side nobody billed, to the cent and the token"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark estimates a side nobody billed, to the cent and the token: exit %s\n' "$est_rc"
  printf '%s\n' "$est_json" | jq -c '{baseline, combos: [.combos[] | {worker, savings}]}' 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' <<<"$est_table"
  FAIL=$((FAIL + 1))
fi

# A reported cost is the record: the same price rows are in place, and neither
# side consults them. 0.50 - 0.02 stays a measured +$0.48, with no ~.
set +e
est_run "$est_repo" FAKE_MODE=ok FAKE_COST=0.02 FAKE_CLAUDE_COST=0.50 "$HANDOFF" \
  benchmark --workers vibe,claude --models est-model "$est_brief" >"$est_repo/measured.txt" 2>&1
est_rc=$?
set -e
measured_json="$(est_run "$est_repo" "$HANDOFF" benchmark show --json 2>/dev/null)"
measured_table="$(est_run "$est_repo" "$HANDOFF" benchmark show 2>/dev/null)"
if [[ "$est_rc" -eq 0 ]] &&
  jq -e '.baseline.cost_usd > 0.49 and .baseline.cost_usd < 0.51
    and .baseline.estimated_usd == null
    and ([.combos[] | select(.worker == "vibe")][0].savings
         | .measured_usd > 0.47 and .measured_usd < 0.49
           and .estimated_usd == null and .estimated == false and .mixed == false
           and .usd == .measured_usd)' <<<"$measured_json" >/dev/null 2>&1 &&
  grep -qE 'vibe +est-model +1 +1/1 .* \$0\.02 +\+\$0\.48' <<<"$measured_table" &&
  ! grep -qE '~\$[0-9]' <<<"$measured_table"; then
  printf 'ok   %s\n' "benchmark prefers a reported cost over a price row"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark prefers a reported cost over a price row: exit %s\n' "$est_rc"
  printf '%s\n' "$measured_json" | jq -c '{baseline, combos: [.combos[] | {worker, savings}]}' 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' <<<"$measured_table"
  FAIL=$((FAIL + 1))
fi

# A model nobody priced has no figure, and n/a is not 0: a missing price must
# name the model and the command that fills the row in.
est_unpriced_repo="$(new_repo)"
set +e
est_run "$est_unpriced_repo" FAKE_MODE=ok "$HANDOFF" benchmark --workers agy,claude \
  --models phantom "$est_brief" >"$est_unpriced_repo/out.txt" 2>&1
est_rc=$?
set -e
est_strip_cost "$est_unpriced_repo" claude
unpriced_json="$(est_run "$est_unpriced_repo" "$HANDOFF" benchmark show --json 2>/dev/null)"
unpriced_table="$(est_run "$est_unpriced_repo" "$HANDOFF" benchmark show 2>/dev/null)"
if [[ "$est_rc" -eq 0 ]] &&
  jq -e '.baseline.cost_usd == null and .baseline.estimated_usd == null
    and (.baseline.reason
         == "no price for phantom: handoff prices shows the row to fill")
    and ([.combos[] | select(.worker == "agy")][0].savings
         | .usd == null and .measured_usd == null and .estimated_usd == null
           and .estimated == false
           and (.reason == "no price for phantom: handoff prices shows the row to fill"))' \
    <<<"$unpriced_json" >/dev/null 2>&1 &&
  grep -qE 'agy +phantom +1 +1/1 .* n/a +n/a' <<<"$unpriced_table" &&
  grep -qF 'baseline: n/a - no price for phantom: handoff prices shows the row to fill' \
    <<<"$unpriced_table" &&
  ! grep -qF '$0.00' <<<"$unpriced_table"; then
  printf 'ok   %s\n' "benchmark says n/a for an unpriced model, never \$0.00"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark says n/a for an unpriced model, never \$0.00: exit %s\n' "$est_rc"
  printf '%s\n' "$unpriced_json" | jq -c '{baseline, combos: [.combos[] | {worker, savings}]}' 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' <<<"$unpriced_table"
  FAIL=$((FAIL + 1))
fi

# Cache read is only priced when the row carries a cache price. Here it does not,
# so claude's 2000 cache tokens are left out (0.027 + 0.018 = 0.045, not 0.0456)
# and the reason says which tokens were dropped.
est_cache_repo="$(new_repo)"
est_run "$est_cache_repo" "$HANDOFF" config --user set prices.cache-model.in 3 >/dev/null
est_run "$est_cache_repo" "$HANDOFF" config --user set prices.cache-model.out 15 >/dev/null
set +e
est_run "$est_cache_repo" FAKE_MODE=ok "$HANDOFF" benchmark --workers agy,claude \
  --models cache-model "$est_brief" >"$est_cache_repo/out.txt" 2>&1
est_rc=$?
set -e
est_strip_cost "$est_cache_repo" claude
cache_json="$(est_run "$est_cache_repo" "$HANDOFF" benchmark show --json 2>/dev/null)"
cache_table="$(est_run "$est_cache_repo" "$HANDOFF" benchmark show 2>/dev/null)"
if [[ "$est_rc" -eq 0 ]] &&
  jq -e '(.baseline.estimated_usd > 0.044999 and .baseline.estimated_usd < 0.045001)
    and (.baseline.notes | index("cache unpriced")) != null
    and ([.combos[] | select(.worker == "agy")][0].savings
         | .reason == "cache unpriced"
           and (.notes | index("cache unpriced")) != null
           and (.estimated_usd > 0.044894 and .estimated_usd < 0.044896))' \
    <<<"$cache_json" >/dev/null 2>&1 &&
  grep -qE 'agy +cache-model +1 +1/1 .* ~\$0\.04' <<<"$cache_table" &&
  grep -qF 'cache unpriced, so cache tokens were left out' <<<"$cache_table"; then
  printf 'ok   %s\n' "benchmark leaves cache tokens out when the row has no cache price"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark leaves cache tokens out when the row has no cache price: exit %s\n' "$est_rc"
  printf '%s\n' "$cache_json" | jq -c '{baseline, combos: [.combos[] | {worker, savings}]}' 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' <<<"$cache_table"
  FAIL=$((FAIL + 1))
fi

# No claude sample and no configured claude model is no baseline at all: there is
# nothing to subtract from, and the reason says how to get one.
est_nobase_repo="$(new_repo)"
set +e
est_run "$est_nobase_repo" FAKE_MODE=ok "$HANDOFF" benchmark --workers vibe \
  "$est_brief" >"$est_nobase_repo/out.txt" 2>&1
est_rc=$?
set -e
nobase_json="$(est_run "$est_nobase_repo" "$HANDOFF" benchmark show --json 2>/dev/null)"
nobase_table="$(est_run "$est_nobase_repo" "$HANDOFF" benchmark show 2>/dev/null)"
if [[ "$est_rc" -eq 0 ]] &&
  jq -e '.baseline.samples == 0 and .baseline.cost_usd == null
    and .baseline.estimated_usd == null
    and (.baseline.reason
         == "no claude model is configured: set workers.claude.default or add claude to --workers")
    and ([.combos[] | .savings.usd] | all(. == null))' <<<"$nobase_json" >/dev/null 2>&1 &&
  grep -qF 'baseline: n/a - no claude model is configured: set workers.claude.default or add claude to --workers' \
    <<<"$nobase_table"; then
  printf 'ok   %s\n' "benchmark reports no baseline when no claude model is configured"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark reports no baseline when no claude model is configured: exit %s\n' "$est_rc"
  printf '%s\n' "$nobase_json" | jq -c '{baseline, combos: [.combos[] | {worker, savings}]}' 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' <<<"$nobase_table"
  FAIL=$((FAIL + 1))
fi

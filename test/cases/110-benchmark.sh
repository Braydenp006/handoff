# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- benchmark ---------------------------------------------------------------
# One brief across workers and models. Every sample is a real run (fake CLIs, no
# network), so these assertions are about bookkeeping: one branch and one usage
# row per sample, one stored object per sample, and a table that must agree with
# them.

# --dry-run resolves every combination's own plan and spends nothing: no
# benchmark directory, no worktree, no usage row.
bench_repo="$(new_repo)"
bench_brief="$(write_brief 'test -f hello.txt')"
set +e
(cd "$bench_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" benchmark --dry-run --json --workers agy,vibe "$bench_brief" \
  >"$bench_repo/plan.json" 2>"$bench_repo/plan.err")
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.dry_run == true and (.samples | length) == 2
    and .samples[0].worker == "agy" and .samples[1].worker == "vibe"
    and .samples[0].acceptance == "test -f hello.txt"
    and .samples[0].branch != .samples[1].branch' "$bench_repo/plan.json" >/dev/null 2>&1 &&
  [[ ! -e "$bench_repo/.handoff/benchmarks" && ! -e "$bench_repo/.handoff/worktrees" &&
    ! -e "$bench_repo/.handoff/usage.csv" ]]; then
  printf 'ok   %s\n' "benchmark dry-run spends nothing"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark dry-run spends nothing: exit %s\n' "$rc"
  sed 's/^/    /' "$bench_repo/plan.json" "$bench_repo/plan.err"
  FAIL=$((FAIL + 1))
fi

# A sweep plants one branch, one worktree, one stored object and one usage row
# per combination, and one aggregation that agrees with all of them.
set +e
(cd "$bench_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" benchmark --workers agy,vibe --models m1,m2 "$bench_brief" \
  >"$bench_repo/run.txt" 2>"$bench_repo/run.err")
rc=$?
set -e
bench_id="$(ls -1 "$bench_repo/.handoff/benchmarks" 2>/dev/null | head -1)"
bench_json="$(cd "$bench_repo" && "$HANDOFF" benchmark show --json 2>/dev/null)"
if [[ "$rc" -eq 0 ]] && [[ -n "$bench_id" ]] &&
  grep -qF "4/4 samples, 4 passed" "$bench_repo/run.txt" &&
  [[ "$(ls -1 "$bench_repo/.handoff/benchmarks/$bench_id/runs"/*.json 2>/dev/null | wc -l)" == "4" ]] &&
  [[ "$(awk -F, 'NR > 1 && $2 ~ /bench-/ { n++ } END { print n + 0 }' "$bench_repo/.handoff/usage.csv")" == "4" ]] &&
  [[ "$(git -C "$bench_repo" branch --list 'handoff/bench-*' | wc -l)" == "4" ]] &&
  [[ "$(ls -1d "$bench_repo"/.handoff/worktrees/handoff_bench-* 2>/dev/null | wc -l)" == "4" ]] &&
  jq -e '.kind == "benchmark" and (.runs | length) == 4
    and (.runs | map(.status) | unique) == ["done"] and .finished_at != null' \
    "$bench_repo/.handoff/benchmarks/$bench_id/manifest.json" >/dev/null 2>&1 &&
  jq -e '.totals.passed == 4 and .totals.runs == 4 and .totals.ledger_disagrees == 0
    and (.combos | length) == 4' <<<"$bench_json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "benchmark sweep runs every combination"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark sweep runs every combination: exit %s, id %s\n' "$rc" "$bench_id"
  sed 's/^/    /' "$bench_repo/run.txt" "$bench_repo/run.err"
  FAIL=$((FAIL + 1))
fi

# Cost is "unavailable, not invented": agy's fake reports none, vibe's export
# carries cost_usd (0.00 for a model its provider prices at zero).
if jq -e '([.combos[] | select(.worker == "agy") | .cost.known] | all(. == false))
  and ([.combos[] | select(.worker == "vibe") | .cost.known] | all)' <<<"$bench_json" >/dev/null 2>&1 &&
  grep -qE 'agy +m1 +1 +1/1 .*n/a' "$bench_repo/run.txt" &&
  grep -qE 'vibe +m1 +1 +1/1 .*\$0\.00' "$bench_repo/run.txt"; then
  printf 'ok   %s\n' "benchmark cost is n/a unless the worker reports one"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark cost is n/a unless the worker reports one\n'
  printf '%s\n' "$bench_json" | jq -c '.combos[] | {worker, cost}' | sed 's/^/    /'
  sed 's/^/    /' "$bench_repo/run.txt"
  FAIL=$((FAIL + 1))
fi

# The stored result and its usage row must agree; when the log is edited behind
# the engine's back, the table says DIFFERS instead of quietly reporting a pass.
sed -i 's/,PASS,/,FAIL (exit 1),/' "$bench_repo/.handoff/usage.csv"
bench_json="$(cd "$bench_repo" && "$HANDOFF" benchmark show --json 2>/dev/null)"
bench_table="$(cd "$bench_repo" && "$HANDOFF" benchmark show 2>/dev/null)"
if jq -e '.totals.ledger_disagrees == 4 and .totals.passed == 4' <<<"$bench_json" >/dev/null 2>&1 &&
  grep -qF "DIFFERS" <<<"$bench_table" &&
  grep -qF "disagree with usage.csv" <<<"$bench_table"; then
  printf 'ok   %s\n' "benchmark cross-checks the usage row"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark cross-checks the usage row\n'
  printf '%s\n' "$bench_json" | jq -c '.totals' | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Savings is measured, not tabled: the baseline is what claude reported for the
# same brief in the same sweep, and a figure is claimed only where both sides
# reported a cost and both passed. The fake claude makes this the one test that
# runs the claude adapter end to end — which is how its parse was found broken
# (`$subtype` instead of `.subtype`, so every run was a worker failure with no
# tokens and no cost).
savings_repo="$(new_repo)"
savings_brief="$(write_brief 'grep -qx done hello.txt')"
set +e
(cd "$savings_repo" && FAKE_MODE=ok FAKE_COST=0.02 FAKE_CLAUDE_COST=0.50 \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" benchmark --workers agy,vibe,claude "$savings_brief" \
  >"$savings_repo/out.txt" 2>&1)
rc=$?
set -e
savings_json="$(cd "$savings_repo" && "$HANDOFF" benchmark show --json 2>/dev/null)"
if [[ "$rc" -eq 0 ]] &&
  jq -e '.baseline.worker == "claude" and .baseline.samples == 1
    and (.baseline.cost_usd > 0.49 and .baseline.cost_usd < 0.51)
    and ([.combos[] | select(.worker == "vibe") | .savings.usd][0] | . > 0.47 and . < 0.49)
    and ([.combos[] | select(.worker == "vibe") | .savings.percent] == [96])
    and ([.combos[] | select(.worker == "claude") | .savings.reason] == ["claude is the baseline"])
    and ([.combos[] | select(.worker == "agy") | .savings.usd] == [null])
    and ([.combos[] | select(.worker == "claude") | .cost.usd][0] | . > 0.49)' \
    <<<"$savings_json" >/dev/null 2>&1 &&
  grep -qE 'vibe +default +1 +1/1 .* \$0\.02 +\+\$0\.48' "$savings_repo/out.txt" &&
  grep -qE 'claude +default +1 +1/1 .* \$0\.50 +base' "$savings_repo/out.txt" &&
  grep -qF 'baseline: claude reported $0.50 per sample' "$savings_repo/out.txt" &&
  grep -qF 'n/a because: no price for fake: handoff prices shows the row to fill' \
    "$savings_repo/out.txt"; then
  printf 'ok   %s\n' "benchmark savings against a measured claude baseline"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark savings against a measured claude baseline: exit %s\n' "$rc"
  printf '%s\n' "$savings_json" | jq -c '{baseline, combos: [.combos[] | {worker, cost, savings}]}' 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' "$savings_repo/out.txt"
  FAIL=$((FAIL + 1))
fi

# The tab shows the same column, and the baseline it was measured against.
savings_view="$(cd "$savings_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump benchmarks 2>&1)"
if grep -qE 'vibe +default +1 +1/1 .* +\$0\.02 +\+\$0\.48' <<<"$savings_view" &&
  grep -qE 'claude +default +1 +1/1 .* +\$0\.50 +base' <<<"$savings_view" &&
  grep -qF '$0.50/sample' <<<"$savings_view" &&
  grep -qF "saved" <<<"$savings_view"; then
  printf 'ok   %s\n' "tui benchmarks view shows the saving"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui benchmarks view shows the saving\n'
  printf '%s\n' "$savings_view" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A cheaper failure is not a saving: claude reports a cost, does nothing and fails
# acceptance, so nothing is claimed for the worker that passed.
set +e
(cd "$savings_repo" && FAKE_MODE=ok FAKE_COST=0.02 FAKE_CLAUDE_COST=0.50 FAKE_CLAUDE_NOOP=1 \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" benchmark --workers vibe,claude "$savings_brief" \
  >"$savings_repo/worse.txt" 2>&1)
rc=$?
set -e
worse_json="$(cd "$savings_repo" && "$HANDOFF" benchmark show --json 2>/dev/null)"
if [[ "$rc" -eq 1 ]] &&
  jq -e '([.combos[] | select(.worker == "vibe") | .savings.usd] == [null])
    and (([.combos[] | select(.worker == "vibe") | .savings.reason][0])
         | startswith("quality differs"))' <<<"$worse_json" >/dev/null 2>&1 &&
  grep -qF 'n/a because: quality differs: 1/1 passed here, 0/1 with claude' \
    "$savings_repo/worse.txt" &&
  (cd "$savings_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump benchmarks 2>/dev/null) \
    | grep -qF 'quality differs'; then
  printf 'ok   %s\n' "benchmark claims no saving for cheaper work that failed"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark claims no saving for cheaper work that failed: exit %s\n' "$rc"
  printf '%s\n' "$worse_json" | jq -c '{combos: [.combos[] | {worker, passed, savings}]}' 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' "$savings_repo/worse.txt"
  FAIL=$((FAIL + 1))
fi

# The Benchmarks tab is a view over two core calls: the list, and the selected
# sweep's own aggregation. These dumps prove it renders those numbers instead of
# recomputing them — including the ledger verdict and a cost nobody reported.
bench_view_out="$(cd "$bench_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump benchmarks 2>&1)"
if grep -qF "$bench_id" <<<"$bench_view_out" &&
  grep -qF "4/4" <<<"$bench_view_out" &&
  grep -qF "n/a because: no claude model is configured" <<<"$bench_view_out" &&
  grep -qE 'agy +m1 +1 +1/1 .* - +DIFFERS' <<<"$bench_view_out" &&
  grep -qE 'vibe +m1 +1 +1/1 .* \$0\.00 +- +DIFFERS' <<<"$bench_view_out" &&
  grep -qF "ledger is the usage.csv row for the same branch" <<<"$bench_view_out"; then
  printf 'ok   %s\n' "tui benchmarks view renders the core's table"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui benchmarks view renders the core%s table\n' "'s"
  printf '%s\n' "$bench_view_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Nothing stored yet is a stated gap, not an empty table.
empty_bench_repo="$(new_repo)"
empty_view="$(cd "$empty_bench_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump benchmarks 2>&1)"
if grep -qF "no sweeps yet" <<<"$empty_view" &&
  grep -qF "handoff benchmark <brief> --workers a,b" <<<"$empty_view"; then
  printf 'ok   %s\n' "tui benchmarks view says what is missing"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui benchmarks view says what is missing\n'
  printf '%s\n' "$empty_view" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The matrix gives columns up rather than cutting a number, like every other view.
narrow_view="$(cd "$bench_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump benchmarks --width 40 2>&1)"
if awk 'length > 40 {bad=1} END {exit bad}' <<<"$narrow_view" &&
  grep -q "…" <<<"$narrow_view" && grep -qF "worker" <<<"$narrow_view"; then
  printf 'ok   %s\n' "tui benchmarks view fits a narrow terminal"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui benchmarks view fits a narrow terminal\n'
  printf '%s\n' "$narrow_view" | awk 'length > 40 {print "    long: " $0}'
  printf '%s\n' "$narrow_view" | head -12 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# list and show: the index is the manifests, and an id may be a prefix.
set +e
list_out="$(cd "$bench_repo" && "$HANDOFF" benchmark list 2>&1)"
list_rc=$?
list_json="$(cd "$bench_repo" && "$HANDOFF" benchmark list --json 2>&1)"
show_out="$(cd "$bench_repo" && "$HANDOFF" benchmark show "${bench_id:0:14}" 2>&1)"
show_rc=$?
set -e
if [[ "$list_rc" -eq 0 && "$show_rc" -eq 0 ]] &&
  grep -qF "$bench_id" <<<"$list_out" &&
  jq -e '.benchmarks | length == 1' <<<"$list_json" >/dev/null 2>&1 &&
  jq -e '.benchmarks[0].runs == 4 and .benchmarks[0].passed == 4' <<<"$list_json" >/dev/null 2>&1 &&
  grep -qF "benchmark $bench_id" <<<"$show_out"; then
  printf 'ok   %s\n' "benchmark list and show"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark list and show: list exit %s, show exit %s\n' "$list_rc" "$show_rc"
  printf '%s\n' "$list_out" "$show_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# An interrupted sweep still renders: an unfinished sample is marked, never
# counted as a failure.
jq '.runs += [{index: 99, worker: "vibe", model: "never", effective_model: "never",
    sample: 1, branch: "handoff/bench-never", status: "pending",
    exit_code: null, verdict: null, json: null}]' \
  "$bench_repo/.handoff/benchmarks/$bench_id/manifest.json" >"$bench_repo/m.json" &&
  mv "$bench_repo/m.json" "$bench_repo/.handoff/benchmarks/$bench_id/manifest.json"
if (cd "$bench_repo" && "$HANDOFF" benchmark show 2>/dev/null) >"$bench_repo/interrupted.txt" &&
  grep -qF "4/5 samples" "$bench_repo/interrupted.txt" &&
  grep -qF "0/0*" "$bench_repo/interrupted.txt" &&
  grep -qF "unfinished sample" "$bench_repo/interrupted.txt"; then
  printf 'ok   %s\n' "benchmark marks an unfinished sample"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark marks an unfinished sample\n'
  sed 's/^/    /' "$bench_repo/interrupted.txt"
  FAIL=$((FAIL + 1))
fi

# The sweep's exit code is the worst a sample returned: acceptance failure is 1,
# a worker error is 2, and neither stops the other combinations from running.
accept_repo="$(new_repo)"
accept_brief="$(write_brief 'test -f missing.txt')"
set +e
(cd "$accept_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" benchmark --workers agy "$accept_brief" >"$accept_repo/out.txt" 2>&1)
accept_rc=$?
(cd "$accept_repo" && FAKE_MODE=fail PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" benchmark --workers agy,vibe "$bench_brief" >"$accept_repo/fail.txt" 2>&1)
worker_rc=$?
set -e
if [[ "$accept_rc" -eq 1 ]] && grep -qF "1 acceptance failed" "$accept_repo/out.txt" &&
  grep -qE 'agy +fake +1 +0/1' "$accept_repo/out.txt"; then
  printf 'ok   %s\n' "benchmark reports a failed acceptance"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark reports a failed acceptance: exit %s\n' "$accept_rc"
  sed 's/^/    /' "$accept_repo/out.txt"
  FAIL=$((FAIL + 1))
fi
if [[ "$worker_rc" -eq 2 ]] && grep -qF "2/2 samples, 0 passed, 0 acceptance failed, 2 error(s)" \
  "$accept_repo/fail.txt"; then
  printf 'ok   %s\n' "benchmark reports a worker error and keeps going"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark reports a worker error and keeps going: exit %s\n' "$worker_rc"
  sed 's/^/    /' "$accept_repo/fail.txt"
  FAIL=$((FAIL + 1))
fi

# Nothing is spent when the first combination cannot even plan: a brief without
# an Acceptance: line leaves no benchmark directory and no worktree behind.
noplan_repo="$(new_repo)"
noplan_brief="$(mktemp)"
TMPDIRS+=("$noplan_brief")
printf '# Task: no acceptance\nScope: hello.txt\nRead only: hello.txt\n' >"$noplan_brief"
set +e
(cd "$noplan_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" benchmark --workers agy "$noplan_brief" >"$noplan_repo/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF "nothing was spent" "$noplan_repo/out.txt" &&
  grep -qF "no acceptance command" "$noplan_repo/out.txt" &&
  [[ ! -e "$noplan_repo/.handoff/benchmarks" && ! -e "$noplan_repo/.handoff/worktrees" ]]; then
  printf 'ok   %s\n' "benchmark plans before it spends"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark plans before it spends: exit %s\n' "$rc"
  sed 's/^/    /' "$noplan_repo/out.txt"
  FAIL=$((FAIL + 1))
fi

# A worker name that has no adapter, a disabled worker and a bad --repeat are
# refused before anything runs.
set +e
(cd "$accept_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" benchmark --workers nosuchworker "$bench_brief" >"$accept_repo/err1.txt" 2>&1)
rc1=$?
(cd "$accept_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" benchmark --workers agy --repeat 0 "$bench_brief" >"$accept_repo/err2.txt" 2>&1)
rc2=$?
set -e
set_config "$accept_repo" '.workers.vibe.enabled = false'
set +e
(cd "$accept_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" benchmark --workers vibe "$bench_brief" >"$accept_repo/err3.txt" 2>&1)
rc3=$?
set -e
if [[ "$rc1" -eq 3 ]] && grep -qF "no adapter for --worker nosuchworker" "$accept_repo/err1.txt" &&
  [[ "$rc2" -eq 3 ]] && grep -qF "whole number of at least 1" "$accept_repo/err2.txt" &&
  [[ "$rc3" -eq 3 ]] && grep -qF "vibe is disabled" "$accept_repo/err3.txt"; then
  printf 'ok   %s\n' "benchmark refuses a bad worker, repeat and disabled worker"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark refuses a bad worker, repeat and disabled worker: %s/%s/%s\n' "$rc1" "$rc2" "$rc3"
  sed 's/^/    /' "$accept_repo/err1.txt" "$accept_repo/err2.txt" "$accept_repo/err3.txt"
  FAIL=$((FAIL + 1))
fi

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch 2: handoff-report ------------------------------------------------

# Build a repo whose usage.csv has two workers, a pass, a hard failure and a
# skipped acceptance, so every report section has data.
report_repo() {
  local dir
  dir="$(new_repo)"
  mkdir -p "$dir/.handoff"
  cat >"$dir/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,agy_status,worker_status,duration_s,input_tokens,output_tokens,thinking_tokens,total_tokens,files_changed,acceptance,cache_read_tokens,steps,rounds
2026-12-01T10:00:00Z,handoff/a,vibe:m1,SUCCESS,done,100,1000,100,0,2000,3,PASS,500,10,1
2026-12-01T11:00:00Z,handoff/b,vibe:m1,SUCCESS,done,200,2000,200,0,4000,2,PASS,1000,20,2
2026-12-02T10:00:00Z,handoff/c,agy:m2,ERROR,,50,500,50,0,1000,1,FAIL (exit 1),0,,1
2026-12-02T11:00:00Z,handoff/d,agy:m2,SUCCESS,done,70,700,70,0,3000,2,SKIPPED (worker failed or not done),0,,1
CSV
  printf '%s\n' "$dir"
}

dir="$(report_repo)"
set +e
(cd "$dir" && "$ROOT/bin/handoff-report" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF "vibe:m1" "$dir/out.txt" &&
  grep -qF "100%" "$dir/out.txt" &&
  grep -qF "3,000" "$dir/out.txt" &&
  grep -qF "1,500" "$dir/out.txt" &&
  grep -qF "50%" "$dir/out.txt" &&
  grep -qF "4,000" "$dir/out.txt" &&
  grep -qF "4 run(s), 2 passed, 2 failed (50%)" "$dir/out.txt" &&
  grep -qF "recent failures" "$dir/out.txt" &&
  grep -qF "FAIL (exit 1)" "$dir/out.txt"; then
  printf 'ok   %s\n' "report summary"
  PASS=$((PASS + 1))
else
  printf 'FAIL report summary: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# --fails prints only failures, not the aggregate table.
set +e
(cd "$dir" && "$ROOT/bin/handoff-report" --fails >"$dir/fails.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF "FAIL (exit 1)" "$dir/fails.txt" &&
  grep -qF "SKIPPED (worker failed or not done)" "$dir/fails.txt" &&
  ! grep -qF "median_tokens" "$dir/fails.txt"; then
  printf 'ok   %s\n' "report fails"
  PASS=$((PASS + 1))
else
  printf 'FAIL report fails: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/fails.txt"
  FAIL=$((FAIL + 1))
fi

# --since and --top narrow the summary and the heaviest list.
set +e
(cd "$dir" && "$ROOT/bin/handoff-report" --since 2026-12-02 --top 1 >"$dir/since.txt" 2>&1)
rc=$?
set -e
heavy="$(sed -n '/heaviest runs/,/recent failures/p' "$dir/since.txt")"
if [[ "$rc" -eq 0 ]] &&
  grep -qF "2 run(s), 0 passed, 2 failed (0%)" "$dir/since.txt" &&
  ! grep -qF "vibe:m1" "$dir/since.txt" &&
  [[ "$heavy" == *"3,000"* && "$heavy" != *"4,000"* ]]; then
  printf 'ok   %s\n' "report since and top"
  PASS=$((PASS + 1))
else
  printf 'FAIL report since and top: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/since.txt"
  FAIL=$((FAIL + 1))
fi

# An older CSV without cache/steps/rounds columns still reports.
dir="$(new_repo)"
mkdir -p "$dir/.handoff"
cat >"$dir/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,agy_status,worker_status,duration_s,input_tokens,output_tokens,thinking_tokens,total_tokens,files_changed,acceptance
2026-12-01T10:00:00Z,handoff/old,agy:m0,SUCCESS,,60,400,100,0,1000,1,PASS
CSV
set +e
(cd "$dir" && "$ROOT/bin/handoff-report" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF "1 run(s), 1 passed, 0 failed (100%)" "$dir/out.txt" &&
  grep -qF "1,000" "$dir/out.txt"; then
  printf 'ok   %s\n' "report old header"
  PASS=$((PASS + 1))
else
  printf 'FAIL report old header: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# A date range with no runs is not an error.
dir="$(report_repo)"
set +e
(cd "$dir" && "$ROOT/bin/handoff-report" --since 2030-01-01 >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && grep -qF "no runs in range" "$dir/out.txt"; then
  printf 'ok   %s\n' "report empty range"
  PASS=$((PASS + 1))
else
  printf 'FAIL report empty range: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

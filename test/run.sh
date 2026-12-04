#!/usr/bin/env bash
# Smoke tests for bin/handoff. Each case gets a fresh git repo and a fake `agy`
# on PATH, so nothing is spent and no real worker runs.

set -euo pipefail
# A handoff worker runs with GIT_CONFIG_* pointing core.hooksPath at the hooks # that refuse every commit; the throwaway repos below must not inherit that. unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HANDOFF="$ROOT/bin/handoff"
FAKE_BIN="$ROOT/test/fake-bin"
TMPDIRS=()
PASS=0
FAIL=0

# A machine-wide setting would leak into the suite (and the suite would reach the
# network), so every case runs with its own config, cache and quota mode.
TEST_HOME="$(mktemp -d)"
TMPDIRS+=("$TEST_HOME")
export XDG_CONFIG_HOME="$TEST_HOME/config"
export XDG_CACHE_HOME="$TEST_HOME/cache"
export XDG_STATE_HOME="$TEST_HOME/state"
export HANDOFF_QUOTA_MODE=local
unset HANDOFF_QUOTA_TTL

cleanup() {
  local d
  for d in "${TMPDIRS[@]}"; do rm -rf "$d"; done
}
trap cleanup EXIT

new_repo() {
  local dir
  dir="$(mktemp -d)"
  TMPDIRS+=("$dir")
  git -C "$dir" init -q
  git -C "$dir" config user.email test@example.com
  git -C "$dir" config user.name Test
  printf 'hello\n' >"$dir/hello.txt"
  printf '.handoff/\n' >"$dir/.gitignore"
  cat >"$dir/.handoff.json" <<'JSON'
{
  "forbidden": ["secret/"],
  "refuse_if_exists": [],
  "branch_prefix": "handoff/",
  "default_worker": "agy",
  "workers": { "agy": { "default": "fake" } },
  "timeouts": { "worker": 30, "accept": 30 },
  "warnings": { "files": 25, "cache_read_tokens": 1000000 }
}
JSON
  git -C "$dir" add .
  git -C "$dir" commit -qm init
  printf '%s\n' "$dir"
}

set_config() {
  local dir="$1" filter="$2"
  jq "$filter" "$dir/.handoff.json" >"$dir/.handoff.json.tmp"
  mv "$dir/.handoff.json.tmp" "$dir/.handoff.json"
  git -C "$dir" add .handoff.json
  git -C "$dir" commit -qm config
}

write_brief() {
  local accept="$1" scope="${2:-hello.txt}" extra="${3:-}" read="${4:-hello.txt}"
  local brief
  brief="$(mktemp)"
  TMPDIRS+=("$brief")
  cat >"$brief" <<EOF
# Task: test case
Scope: $scope
Read only: $read
Do not touch: nothing else
Acceptance: \`$accept\`
Report: files changed, tests run, uncertainties. Do not commit.
$extra
EOF
  printf '%s\n' "$brief"
}

run_case() {
  local name="$1" mode="$2" accept="$3" scope="$4" expect="$5"
  shift 5
  local dir brief rc pattern
  dir="$(new_repo)"
  brief="$(write_brief "$accept" "$scope")"
  set +e
  (cd "$dir" && FAKE_MODE="$mode" PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
  rc=$?
  set -e
  if [[ "$rc" -ne "$expect" ]]; then
    printf 'FAIL %s: exit %s, expected %s\n' "$name" "$rc" "$expect"
    sed 's/^/    /' "$dir/out.txt"
    FAIL=$((FAIL + 1))
    return
  fi
  for pattern in "$@"; do
    if ! grep -qE -- "$pattern" "$dir/out.txt"; then
      printf 'FAIL %s: output missing %s\n' "$name" "$pattern"
      sed 's/^/    /' "$dir/out.txt"
      FAIL=$((FAIL + 1))
      return
    fi
  done
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
}

run_case "success" ok "test -f hello.txt" "hello.txt" 0 "accept: PASS" "HANDOFF: OK"
run_case "acceptance fails" ok "test -f missing" "hello.txt" 1 "accept: FAIL" "HANDOFF: FAILED 1 acceptance"
run_case "forbidden touch" forbidden "true" "hello.txt" 4 "FORBIDDEN paths touched" "HANDOFF: FAILED 4 forbidden"
run_case "forbidden scope" ok "true" "secret/" 3 "forbidden by .handoff.json" "HANDOFF: FAILED 3 forbidden-scope"
run_case "no changes" noop "true" "hello.txt" 0 "no changes in the working tree" "HANDOFF: OK"
run_case "worker fails" fail "true" "hello.txt" 2 "produced no JSON" "HANDOFF: FAILED 2 worker"
run_case "report vs diff" mismatch "true" "hello.txt" 0 "did not change" "did not report" "HANDOFF: OK"

# refuse_if_exists: a path in the config stops the run before it starts.
dir="$(new_repo)"
mkdir -p "$dir/vault"
set_config "$dir" '.refuse_if_exists = ["vault"]'
brief="$(write_brief "true")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -q "vault exists in this repo" "$dir/out.txt"; then
  printf 'ok   %s\n' "refuse_if_exists"
  PASS=$((PASS + 1))
else
  printf 'FAIL refuse_if_exists: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# Preflight refuses a brief whose Requires: command is not installed, before
# the branch or any worker is created.
dir="$(new_repo)"
brief="$(write_brief "true" "hello.txt" "Requires: no-such-handoff-command")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
branch="$(git -C "$dir" branch --show-current)"
if [[ "$rc" -eq 3 ]] && grep -q "requires missing command" "$dir/out.txt" &&
  grep -q "HANDOFF: FAILED 3 requires" "$dir/out.txt" && [[ "$branch" != handoff/* ]]; then
  printf 'ok   %s\n' "missing requires"
  PASS=$((PASS + 1))
else
  printf 'FAIL missing requires: exit %s, branch %s\n' "$rc" "$branch"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# A wide Read only list is a warning, not a refusal: the run still happens.
dir="$(new_repo)"
brief="$(write_brief "true" "hello.txt" "" "a b c d e f g h i j k l m n")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && grep -q "preflight: Read only: names 14 entries" "$dir/out.txt" &&
  grep -q "HANDOFF: OK" "$dir/out.txt"; then
  printf 'ok   %s\n' "preflight lint"
  PASS=$((PASS + 1))
else
  printf 'FAIL preflight lint: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# --json prints exactly one object and still writes the prose report.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --json "$brief" >"$dir/out.json" 2>"$dir/err.txt")
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && jq -e '.verdict == "OK" and .exit_code == 0 and .reason == "ok"
  and .acceptance.result == "PASS" and (.changed | index("hello.txt"))
  and .tokens.input == 10 and .files_changed == 1' "$dir/out.json" >/dev/null 2>&1 &&
  grep -q "HANDOFF: OK" "$dir"/.handoff/runs/*/last-report.md; then
  printf 'ok   %s\n' "json verdict"
  PASS=$((PASS + 1))
else
  printf 'FAIL json verdict: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# An early setup failure is still one JSON object for scripts.
dir="$(new_repo)"
brief="$(write_brief "true" "hello.txt" "Requires: no-such-handoff-command")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --json "$brief" >"$dir/out.json" 2>"$dir/err.txt")
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && jq -e '.verdict == "FAILED" and .exit_code == 3 and .reason == "requires"' "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "json early failure"
  PASS=$((PASS + 1))
else
  printf 'FAIL json early failure: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# --dry-run prints the resolved plan and never creates a branch.
dir="$(new_repo)"
brief="$(write_brief "true")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --dry-run "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
branch="$(git -C "$dir" branch --show-current)"
if [[ "$rc" -eq 0 ]] && grep -q "config:" "$dir/out.txt" && [[ "$branch" != handoff/* ]]; then
  printf 'ok   %s\n' "dry-run"
  PASS=$((PASS + 1))
else
  printf 'FAIL dry-run: exit %s, branch %s\n' "$rc" "$branch"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# A worker that edits the shared harness is treated like a forbidden path.
share="$(mktemp -d)"
TMPDIRS+=("$share")
cp -R "$ROOT/share/." "$share/"
dir="$(new_repo)"
brief="$(write_brief "true")"
set +e
(cd "$dir" && FAKE_MODE=harness FAKE_SHARE="$share" HANDOFF_SHARE_DIR="$share" PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 4 ]] && grep -q "shared handoff harness changed" "$dir/out.txt"; then
  printf 'ok   %s\n' "shared harness tampering"
  PASS=$((PASS + 1))
else
  printf 'FAIL shared harness tampering: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# --- Batch 2: auto-continue -------------------------------------------------

# A capped worker resumes the same session and the acceptance command runs
# once, after the final round.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
count="$dir/.handoff/fake-count"
args="$dir/.handoff/fake-args"
set +e
(cd "$dir" && FAKE_MODE=cap-once FAKE_COUNT_FILE="$count" FAKE_ARGS_FILE="$args" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" --continue-rounds 1 --continue-budget 120 "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF "rounds: 2" "$dir/out.txt" &&
  grep -qF "resume: round 1 stopped at the turn limit; resuming session fake-1" "$dir/out.txt" &&
  grep -qF "accept: PASS" "$dir/out.txt" &&
  grep -qF "HANDOFF: OK" "$dir/out.txt" &&
  [[ "$(cat "$count")" -eq 2 ]] &&
  [[ "$(sed -n '1p' "$args")" != *"--conversation"* ]] &&
  [[ "$(sed -n '2p' "$args")" == *"--conversation fake-1"* ]] &&
  [[ "$(sed -n '2p' "$args")" == *"Continue the same task"* ]] &&
  [[ "$(awk -F, 'END {print $15}' "$dir/.handoff/usage.csv")" -eq 2 ]]; then
  printf 'ok   %s\n' "continue resumes agy"
  PASS=$((PASS + 1))
else
  printf 'FAIL continue resumes agy: exit %s, rounds %s\n' "$rc" "$(wc -l <"$args" 2>/dev/null || echo 0)"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# The round cap is a hard stop: three rounds, then stop even though the worker
# is still capped.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
count="$dir/.handoff/fake-count"
set +e
(cd "$dir" && FAKE_MODE=cap FAKE_COUNT_FILE="$count" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" --continue-rounds 2 --continue-budget 120 "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 2 ]] && [[ "$(cat "$count")" -eq 3 ]] &&
  grep -qF "rounds: 3" "$dir/out.txt" &&
  grep -qF "worker stopped early (turn_limit)" "$dir/out.txt" &&
  grep -qF "accept: SKIPPED (worker failed or not done)" "$dir/out.txt" &&
  grep -qF "HANDOFF: FAILED 2 worker" "$dir/out.txt"; then
  printf 'ok   %s\n' "continue stops at round cap"
  PASS=$((PASS + 1))
else
  printf 'FAIL continue stops at round cap: exit %s, calls %s\n' "$rc" "$(cat "$count" 2>/dev/null || echo 0)"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# A hard worker failure is not resumable: one call, no resume note.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
count="$dir/.handoff/fake-count"
set +e
(cd "$dir" && FAKE_MODE=fail FAKE_COUNT_FILE="$count" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" --continue-rounds 3 --continue-budget 120 "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 2 ]] && [[ "$(cat "$count")" -eq 1 ]] &&
  ! grep -qF "resume:" "$dir/out.txt" &&
  grep -qF "HANDOFF: FAILED 2 worker" "$dir/out.txt"; then
  printf 'ok   %s\n' "continue skips hard errors"
  PASS=$((PASS + 1))
else
  printf 'FAIL continue skips hard errors: exit %s, calls %s\n' "$rc" "$(cat "$count" 2>/dev/null || echo 0)"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# Without a conversation id there is nothing to resume; say so instead of
# running the same brief again.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
count="$dir/.handoff/fake-count"
set +e
(cd "$dir" && FAKE_MODE=cap-no-conv FAKE_COUNT_FILE="$count" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" --continue-rounds 1 --continue-budget 120 "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 2 ]] && [[ "$(cat "$count")" -eq 1 ]] &&
  grep -qF "returned no conversation id" "$dir/out.txt"; then
  printf 'ok   %s\n' "continue needs a conversation"
  PASS=$((PASS + 1))
else
  printf 'FAIL continue needs a conversation: exit %s, calls %s\n' "$rc" "$(cat "$count" 2>/dev/null || echo 0)"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# Vibe resumes with --resume, must not pass --model again, and raises the turn
# cap for the resumed round. Usage is summed across rounds.
dir="$(new_repo)"
set_config "$dir" '.workers.vibe = {"model": "fake-vibe", "max_turns": 20, "max_price": 0.5}'
brief="$(write_brief "test -f hello.txt")"
count="$dir/.handoff/fake-count"
args="$dir/.handoff/fake-args"
set +e
(cd "$dir" && FAKE_MODE=cap-once FAKE_COUNT_FILE="$count" FAKE_ARGS_FILE="$args" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" --worker vibe --continue-rounds 1 --continue-budget 120 --json "$brief" >"$dir/out.json" 2>"$dir/err.txt")
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.verdict == "OK" and .rounds == 2 and .tokens.total == 45 and .acceptance.result == "PASS"' "$dir/out.json" >/dev/null 2>&1 &&
  [[ "$(sed -n '1p' "$args")" == *"--model fake-vibe"* ]] &&
  [[ "$(sed -n '2p' "$args")" == *"--resume vibe-1"* ]] &&
  [[ "$(sed -n '2p' "$args")" != *"--model"* ]] &&
  [[ "$(sed -n '2p' "$args")" == *"--max-turns 40"* ]]; then
  printf 'ok   %s\n' "continue resumes vibe"
  PASS=$((PASS + 1))
else
  printf 'FAIL continue resumes vibe: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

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

# --- Batch 2: doctor and init -----------------------------------------------
# doctor reads the same config a run does, so the checks are exercised against
# repos the other cases already build.
dir="$(new_repo)"
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF "DOCTOR: OK" "$dir/out.txt" &&
  grep -qF "forbidden paths" "$dir/out.txt"; then
  printf 'ok   %s\n' "doctor ok"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor ok: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# A repo with no config cannot run: say so, and point at init.
dir="$(new_repo)"
rm -f "$dir/.handoff.json"
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 1 ]] &&
  grep -qF "missing; run: handoff init" "$dir/out.txt" &&
  grep -qF "DOCTOR: FAILED" "$dir/out.txt" &&
  ! grep -qF "HANDOFF: FAILED" "$dir/out.txt"; then
  printf 'ok   %s\n' "doctor missing config"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor missing config: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# The hand-written guards are checked once here instead of on every run.
dir="$(new_repo)"
set_config "$dir" '.timeouts.worker = "soon" | .continue.rounds = 12'
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 1 ]] &&
  grep -qF "not a whole number: .timeouts.worker=soon" "$dir/out.txt" &&
  grep -qF "must be 0 to 9 (found 12)" "$dir/out.txt"; then
  printf 'ok   %s\n' "doctor catches bad settings"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor catches bad settings: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# --json is one object, with one entry per check.
dir="$(new_repo)"
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor --json >"$dir/out.json" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.ok == true and .failed == 0 and (.checks | length) > 5' "$dir/out.json" >/dev/null 2>&1 &&
  jq -e '.checks | all(.status == "ok" or .status == "warn" or .status == "fail")' "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "doctor json"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor json: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json"
  FAIL=$((FAIL + 1))
fi

# init must produce a config a run actually accepts, not just a file.
dir="$(mktemp -d)"
TMPDIRS+=("$dir")
git -C "$dir" init -q
git -C "$dir" config user.email test@example.com
git -C "$dir" config user.name Test
printf 'hello\n' >"$dir/hello.txt"
git -C "$dir" add .
git -C "$dir" commit -qm init
brief="$(write_brief "test -f hello.txt")"
set +e
(cd "$dir" && "$HANDOFF" init >"$dir/init.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF "wrote   .handoff.json" "$dir/init.txt" &&
  grep -qF "wrote   .gitignore ignores .handoff/" "$dir/init.txt" &&
  jq -e '.continue.rounds == 0' "$dir/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "init writes config"
  PASS=$((PASS + 1))
else
  printf 'FAIL init writes config: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/init.txt"
  FAIL=$((FAIL + 1))
fi

# The config init wrote is enough for a real run, end to end.
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/run.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && grep -qF "HANDOFF: OK" "$dir/run.txt"; then
  printf 'ok   %s\n' "init config runs"
  PASS=$((PASS + 1))
else
  printf 'FAIL init config runs: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/run.txt"
  FAIL=$((FAIL + 1))
fi

# init never overwrites the settings you already tuned.
before="$(cat "$dir/.handoff.json")"
set +e
(cd "$dir" && "$HANDOFF" init >"$dir/again.txt" 2>&1)
rc=$?
set -e
after="$(cat "$dir/.handoff.json")"
if [[ "$rc" -eq 0 && "$before" == "$after" ]] &&
  grep -qF "left it alone" "$dir/again.txt"; then
  printf 'ok   %s\n' "init keeps existing"
  PASS=$((PASS + 1))
else
  printf 'FAIL init keeps existing: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/again.txt"
  FAIL=$((FAIL + 1))
fi

# --- Batch 3: worktree isolation --------------------------------------------
# The worker runs in its own worktree, so the user's branch and uncommitted work
# are untouched and two handoffs cannot collide.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
before_branch="$(git -C "$dir" branch --show-current)"
before_file="$(cat "$dir/hello.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
wt="$dir/.handoff/worktrees/handoff_test-case"
if [[ "$rc" -eq 0 ]] &&
  grep -qF "worktree: .handoff/worktrees/handoff_test-case" "$dir/out.txt" &&
  [[ "$(git -C "$dir" branch --show-current)" == "$before_branch" ]] &&
  [[ "$(cat "$dir/hello.txt")" == "$before_file" ]] &&
  [[ "$(cat "$wt/hello.txt")" == "done" ]] &&
  git -C "$dir" show-ref --verify --quiet refs/heads/handoff/test-case; then
  printf 'ok   %s\n' "worktree isolation"
  PASS=$((PASS + 1))
else
  printf 'FAIL worktree isolation: exit %s, branch %s\n' "$rc" "$(git -C "$dir" branch --show-current)"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# A second run on the same branch reuses that worktree: that is the revision.
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/rev.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF "(revision of the same worktree)" "$dir/rev.txt" &&
  [[ "$(git -C "$dir" worktree list | grep -c worktrees/handoff_test-case)" -eq 1 ]]; then
  printf 'ok   %s\n' "worktree revision"
  PASS=$((PASS + 1))
else
  printf 'FAIL worktree revision: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/rev.txt"
  FAIL=$((FAIL + 1))
fi

# --commit puts the work on the handoff branch, so a merge is the whole review.
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --branch handoff/committed --commit "$brief" >"$dir/commit.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF "commit: " "$dir/commit.txt" &&
  grep -qF "merge with: git merge handoff/committed" "$dir/commit.txt" &&
  [[ "$(git -C "$dir" log --oneline handoff/committed | wc -l | tr -d ' ')" -eq 2 ]] &&
  [[ "$(git -C "$dir" branch --show-current)" == "$before_branch" ]]; then
  printf 'ok   %s\n' "worktree commit"
  PASS=$((PASS + 1))
else
  printf 'FAIL worktree commit: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/commit.txt"
  FAIL=$((FAIL + 1))
fi

# Two runs at once, in one repo. The old design could not do this at all.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok FAKE_SLEEP=1 PATH="$FAKE_BIN:$PATH" "$HANDOFF" --branch handoff/p1 "$brief" >"$dir/p1.txt" 2>&1) &
pid1=$!
(cd "$dir" && FAKE_MODE=ok FAKE_SLEEP=1 PATH="$FAKE_BIN:$PATH" "$HANDOFF" --branch handoff/p2 "$brief" >"$dir/p2.txt" 2>&1) &
pid2=$!
wait "$pid1"
rc1=$?
wait "$pid2"
rc2=$?
set -e
if [[ "$rc1" -eq 0 && "$rc2" -eq 0 ]] &&
  grep -qF "HANDOFF: OK" "$dir/p1.txt" && grep -qF "HANDOFF: OK" "$dir/p2.txt" &&
  [[ -d "$dir/.handoff/worktrees/handoff_p1" && -d "$dir/.handoff/worktrees/handoff_p2" ]] &&
  grep -qF "branch: handoff/p1" "$dir/.handoff/runs/handoff_p1/last-report.md" &&
  grep -qF "branch: handoff/p2" "$dir/.handoff/runs/handoff_p2/last-report.md"; then
  printf 'ok   %s\n' "worktree parallel"
  PASS=$((PASS + 1))
else
  printf 'FAIL worktree parallel: exits %s/%s\n' "$rc1" "$rc2"
  sed 's/^/    /' "$dir/p1.txt" "$dir/p2.txt"
  FAIL=$((FAIL + 1))
fi

# A branch from the old flow (no worktree) must not be silently reused.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
git -C "$dir" branch handoff/legacy
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --branch handoff/legacy "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] &&
  grep -qF "has no handoff worktree" "$dir/out.txt" &&
  grep -qF "git worktree add" "$dir/out.txt"; then
  printf 'ok   %s\n' "worktree legacy branch"
  PASS=$((PASS + 1))
else
  printf 'FAIL worktree legacy branch: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# prune removes a worktree whose work is committed, keeps one that is not.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --branch handoff/dirty "$brief" >/dev/null 2>&1)
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --branch handoff/clean --commit "$brief" >/dev/null 2>&1)
set +e
(cd "$dir" && "$HANDOFF" prune >"$dir/prune.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF "keep    .handoff/worktrees/handoff_dirty" "$dir/prune.txt" &&
  grep -qF "removed .handoff/worktrees/handoff_clean" "$dir/prune.txt" &&
  [[ -d "$dir/.handoff/worktrees/handoff_dirty" && ! -d "$dir/.handoff/worktrees/handoff_clean" ]] &&
  git -C "$dir" show-ref --verify --quiet refs/heads/handoff/clean; then
  printf 'ok   %s\n' "prune keeps dirty work"
  PASS=$((PASS + 1))
else
  printf 'FAIL prune keeps dirty work: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/prune.txt"
  FAIL=$((FAIL + 1))
fi

# --- Cost: provider, requested vs used model, and real cost ------------------
# The CLI resolves aliases, so the model asked for and the model used differ;
# both are recorded, and cost only counts when the provider actually bills.
dir="$(new_repo)"
set_config "$dir" '.workers.vibe.provider = "zai"'
brief="$(write_brief "test -f hello.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok FAKE_COST=0.42 FAKE_MODEL_USED=glm-5-3 \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" --worker vibe --model glm-5 \
  --json "$brief" >"$dir/out.json" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.provider == "zai" and .model_requested == "glm-5"
         and .model_used == "glm-5-3" and .cost_usd == 0.42' "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "cost json fields"
  PASS=$((PASS + 1))
else
  printf 'FAIL cost json fields: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json"
  FAIL=$((FAIL + 1))
fi

# The prose report names the difference instead of hiding it behind the request.
if grep -qF "used: glm-5-3" "$dir"/.handoff/runs/*/last-report.md &&
  grep -qF "provider: zai" "$dir"/.handoff/runs/*/last-report.md &&
  grep -qF "cost: \$0.42" "$dir"/.handoff/runs/*/last-report.md; then
  printf 'ok   %s\n' "cost in the report"
  PASS=$((PASS + 1))
else
  printf 'FAIL cost in the report\n'
  sed 's/^/    /' "$dir"/.handoff/runs/*/last-report.md
  FAIL=$((FAIL + 1))
fi

# usage.csv carries the four new columns, in order, with the values above.
header="$(head -1 "$dir/.handoff/usage.csv")"
row="$(tail -1 "$dir/.handoff/usage.csv")"
costcols="$(printf '%s' "$row" | awk -F, '{print $(NF-3) ", " $(NF-2) ", " $(NF-1) ", " $NF}')"
if [[ "$header" == *,provider,model_requested,model_used,cost_usd ]] &&
  [[ "$costcols" == "zai, glm-5, glm-5-3, 0.42" ]]; then
  printf 'ok   %s\n' "usage csv cost columns"
  PASS=$((PASS + 1))
else
  printf 'FAIL usage csv cost columns\n'
  printf '    header: %s\n    row: %s\n' "$header" "$row"
  FAIL=$((FAIL + 1))
fi

# handoff-report reads them: cost per worker:model, and the alias difference.
set +e
(cd "$dir" && "$ROOT/bin/handoff-report" >"$dir/rep.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF '$0.42' "$dir/rep.txt" &&
  grep -qF "requested: glm-5" "$dir/rep.txt" &&
  grep -qF "used:      glm-5-3" "$dir/rep.txt"; then
  printf 'ok   %s\n' "report shows cost and alias"
  PASS=$((PASS + 1))
else
  printf 'FAIL report shows cost and alias: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/rep.txt"
  FAIL=$((FAIL + 1))
fi

# --- Adapters ----------------------------------------------------------------
# Every adapter must expose the same contract, whatever CLI it wraps.
missing=""
for f in "$ROOT"/share/workers/*.sh; do
  name="$(basename "$f" .sh)"
  for fn in adapter_validate adapter_args adapter_parse; do
    grep -q "^$fn()" "$f" || missing+=" $name:$fn"
  done
  grep -q '^adapter_raw=' "$f" || missing+=" $name:adapter_raw"
done
if [[ -z "$missing" ]]; then
  printf 'ok   %s\n' "adapter contract"
  PASS=$((PASS + 1))
else
  printf 'FAIL adapter contract: missing%s\n' "$missing"
  FAIL=$((FAIL + 1))
fi

# opencode's parse reads its event stream; feed it a synthetic one so the
# contract is tested without the real CLI or a login.
dir="$(mktemp -d)"
TMPDIRS+=("$dir")
mkdir -p "$dir/run"
cat >"$dir/run/last-run.events.json" <<'EV'
{"type":"step_start","sessionID":"ses_1","part":{}}
{"type":"text","sessionID":"ses_1","part":{"text":"did the thing"}}
{"type":"step_finish","sessionID":"ses_1","part":{"tokens":{"input":10,"output":5,"reasoning":2,"cache":{"read":3,"write":0}},"cost":0.02}}
EV
set +e
RUN_DIR="$dir/run" WORKER_EXIT=0 MODEL="zai/glm-5#high" bash -c '
  source "$1/share/workers/opencode.sh"
  adapter_parse
' _ "$ROOT" >/dev/null 2>&1
rc=$?
set -e
# The event stream has no provider, so it comes from the "provider/model" the
# caller asked for; without one it stays empty rather than guessed.
if [[ "$rc" -eq 0 ]] && jq -e '
  .status == "SUCCESS" and .response == "did the thing"
  and .conversation_id == "ses_1" and .steps == 1
  and .usage.input_tokens == 10 and .usage.output_tokens == 5
  and .usage.cache_read_tokens == 3 and .usage.thinking_tokens == 2
  and .cost_usd == 0.02 and .provider == "zai"' "$dir/run/last-run.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "opencode parse"
  PASS=$((PASS + 1))
else
  printf 'FAIL opencode parse: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/run/last-run.json" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

# An unknown worker names the adapters that do exist.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
set_config "$dir" '.default_worker = "coder"'
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] &&
  grep -qF "no adapter for --worker coder" "$dir/out.txt" &&
  grep -qF "available: agy claude codex copilot opencode vibe" "$dir/out.txt"; then
  printf 'ok   %s\n' "adapter discovery error"
  PASS=$((PASS + 1))
else
  printf 'FAIL adapter discovery error: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# A repo may ship adapters, but sourcing one runs that repo's shell: opt-in only.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
mkdir -p "$dir/.handoff/workers"
printf 'adapter_raw="last-run.json"\nadapter_args() { return 0; }\n' >"$dir/.handoff/workers/coder.sh"
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" --worker coder "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] &&
  grep -qF "ignoring" "$dir/out.txt" &&
  grep -qF "HANDOFF_ALLOW_REPO_WORKERS=1" "$dir/out.txt"; then
  printf 'ok   %s\n' "repo adapters need opt-in"
  PASS=$((PASS + 1))
else
  printf 'FAIL repo adapters need opt-in: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# init scaffolds every adapter it ships, so a new provider needs no config work.
dir="$(mktemp -d)"
TMPDIRS+=("$dir")
git -C "$dir" init -q
git -C "$dir" config user.email test@example.com
git -C "$dir" config user.name Test
printf 'hello\n' >"$dir/hello.txt"
git -C "$dir" add .
git -C "$dir" commit -qm init
(cd "$dir" && "$HANDOFF" init >/dev/null 2>&1) || true
if jq -e '.workers | has("agy") and has("vibe") and has("copilot") and has("opencode")' \
  "$dir/.handoff.json" >/dev/null 2>&1 &&
  jq -e '.default_worker | IN("agy","vibe","copilot","opencode")' "$dir/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "init scaffolds adapters"
  PASS=$((PASS + 1))
else
  printf 'FAIL init scaffolds adapters\n'
  sed 's/^/    /' "$dir/.handoff.json" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

# --- Batch: prices, and the money you read them in ---------------------------
# A price is typed, never fetched: it carries the day it was typed, and a model a
# configured worker asks for but nobody priced is listed as "not priced" — that
# row is the point of the table. Every output is captured before it is grepped:
# `grep -q` closes the pipe, and pipefail would then report the writer's 141.
price_repo="$(new_repo)"
price_home="$price_repo/.home"
price_env() {
  printf '%s\n' "XDG_CONFIG_HOME=$price_home/config" "XDG_CACHE_HOME=$price_home/cache" \
    "XDG_STATE_HOME=$price_home/state" "HANDOFF_QUOTA_MODE=local" \
    "PATH=$FAKE_BIN:/usr/bin:/bin"
}
price_run() { (cd "$price_repo" && env $(price_env) "$HANDOFF" "$@"); }
price_run config --user set prices.claude-sonnet-4-5.in 3 >/dev/null
price_run config --user set prices.claude-sonnet-4-5.out 15 >/dev/null
price_run config --user set prices.claude-sonnet-4-5.cache_read 0.3 >/dev/null
prices_out="$(price_run prices)"
prices_json="$(price_run prices --json 2>/dev/null)"
if grep -qE '^  claude-sonnet-4-5 +\$3\.00 +\$15\.00 +\$0\.30 +[0-9-]+ +(today|[0-9]+d)$' <<<"$prices_out" &&
  grep -qE '^  fake +not priced' <<<"$prices_out" &&
  jq -e '.currency.code == "USD" and .currency.rate_at == null
    and ([.models[] | select(.model == "claude-sonnet-4-5")][0]
         | .in_usd == 3 and .out_usd == 15 and .cache_read_usd == 0.3
           and (.as_of | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$")))
    and ([.models[] | select(.model == "fake")][0].priced == false)' <<<"$prices_json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "prices lists what is typed and what is missing"
  PASS=$((PASS + 1))
else
  printf 'FAIL prices lists what is typed and what is missing\n'
  sed 's/^/    /' <<<"$prices_out"
  printf '%s\n' "$prices_json" | jq -c '[.models[] | {model, priced}]' 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The estimate is arithmetic on a typed fact: tokens x price, in and out and
# cache read priced separately, and it says whose price and which day.
est_out="$(price_run prices --json --model claude-sonnet-4-5 --tokens 40000,3000 \
  --cache-read 500000 2>/dev/null)"
est_text="$(price_run prices --model claude-sonnet-4-5 --tokens 40000,3000)"
set +e
price_run prices --model fake --tokens 1000,1000 >"$price_repo/unpriced.txt" 2>&1
rc=$?
set -e
if jq -e '.estimate.usd == 0.315 and .estimate.display == "$0.3150"
    and ([.estimate.lines[] | .usd] == [0.12, 0.045, 0.15])' <<<"$est_out" >/dev/null 2>&1 &&
  grep -qE 'estimate: 40,000 in \+ 3,000 out on claude-sonnet-4-5' <<<"$est_text" &&
  [[ "$rc" -eq 3 ]] &&
  grep -qF 'no price is typed for fake' "$price_repo/unpriced.txt"; then
  printf 'ok   %s\n' "prices computes an estimate, and refuses an unpriced model"
  PASS=$((PASS + 1))
else
  printf 'FAIL prices computes an estimate, and refuses an unpriced model (exit %s)\n' "$rc"
  printf '%s\n' "$est_out" | jq -c .estimate 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' "$price_repo/unpriced.txt"
  FAIL=$((FAIL + 1))
fi

# Your own currency is a presentation of those USD numbers: the rate is typed and
# stamped like a price, and with a code but no rate the amounts stay in USD (and
# keep the USD symbol) instead of being converted 1:1.
price_run config --user set currency.code CAD >/dev/null
cad_no_rate="$(price_run prices)"
price_run config --user set currency.per_usd 1.37 >/dev/null
cad_out="$(price_run prices)"
cad_json="$(price_run prices --json --model claude-sonnet-4-5 --tokens 40000,3000 2>/dev/null)"
usd_out="$(price_run prices --usd)"
if grep -qF 'no rate is typed for CAD' <<<"$cad_no_rate" &&
  grep -qE '^  claude-sonnet-4-5 +\$3\.00' <<<"$cad_no_rate" &&
  grep -qE '^  claude-sonnet-4-5 +CA\$4\.11 +CA\$20\.55 +CA\$0\.41' <<<"$cad_out" &&
  jq -e '.currency.code == "CAD" and .currency.per_usd == 1.37
    and (.currency.rate_at | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$"))
    and .estimate.display == "CA$0.2261"' <<<"$cad_json" >/dev/null 2>&1 &&
  grep -qE '^  claude-sonnet-4-5 +\$3\.00' <<<"$usd_out"; then
  printf 'ok   %s\n' "prices converts to the currency you typed, and only then"
  PASS=$((PASS + 1))
else
  printf 'FAIL prices converts to the currency you typed, and only then\n'
  sed 's/^/    /' <<<"$cad_no_rate"
  sed 's/^/    /' <<<"$cad_out"
  printf '%s\n' "$cad_json" | jq -c '{currency, estimate: .estimate.display}' 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The writer guards: a price and a currency are facts about this machine, not
# about a repo, and a code is three letters while a rate is above zero.
set +e
(cd "$price_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config set prices.x.in 3 >"$price_repo/g1.txt" 2>&1)
rc1=$?
(cd "$price_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config --user set currency.code "canadian" >"$price_repo/g2.txt" 2>&1)
rc2=$?
(cd "$price_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config --user set currency.per_usd 0 >"$price_repo/g3.txt" 2>&1)
rc3=$?
set -e
if [[ "$rc1" -eq 3 && "$rc2" -eq 3 && "$rc3" -eq 3 ]] &&
  grep -qF 'is a price for this machine' "$price_repo/g1.txt" &&
  grep -qF 'three-letter code' "$price_repo/g2.txt" &&
  grep -qF 'greater than zero' "$price_repo/g3.txt"; then
  printf 'ok   %s\n' "prices and currency are machine facts, and are validated"
  PASS=$((PASS + 1))
else
  printf 'FAIL prices and currency are machine facts, and are validated: %s %s %s\n' "$rc1" "$rc2" "$rc3"
  sed 's/^/    /' "$price_repo/g1.txt" "$price_repo/g2.txt" "$price_repo/g3.txt"
  FAIL=$((FAIL + 1))
fi

# The screens read it from status, so nothing is guessed: the currency, its age,
# and how many models are priced.
status_out="$(price_run status --json 2>/dev/null)"
# There is no settings view: the read-only facts are the first stage of the
# setup screen, next to the wizard that writes them.
settings_out="$(price_run tui --dump setup --stage 1 --width 120 2>&1)"
if jq -e '.currency.code == "CAD" and .currency.per_usd == 1.37
    and (.currency.rate_at | length) > 0 and .prices.priced == 1' <<<"$status_out" >/dev/null 2>&1 &&
  grep -qF 'CAD at 1.37 per USD' <<<"$settings_out" &&
  grep -qF '1 model(s) priced' <<<"$settings_out"; then
  printf 'ok   %s\n' "status carries the currency, and setup shows it"
  PASS=$((PASS + 1))
else
  printf 'FAIL status carries the currency, and setup shows it\n'
  printf '%s\n' "$status_out" | jq -c '{currency, prices}' 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' <<<"$settings_out" | head -12
  FAIL=$((FAIL + 1))
fi

# An old price says so rather than aging quietly.
price_run config --user set prices.old-model.in 1 >/dev/null
jq '.prices["old-model"].as_of = "2020-01-01"' "$price_home/config/handoff/config.json" \
  >"$price_home/tmp.json" && mv "$price_home/tmp.json" "$price_home/config/handoff/config.json"
old_out="$(price_run prices)"
old_json="$(price_run prices --json 2>/dev/null)"
if grep -qE '^  old-model +.*!' <<<"$old_out" &&
  grep -qF 'older than 90 days' <<<"$old_out" &&
  jq -e '([.models[] | select(.model == "old-model")][0].stale == true)' <<<"$old_json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a stale price is flagged with its age"
  PASS=$((PASS + 1))
else
  printf 'FAIL a stale price is flagged with its age\n'
  sed 's/^/    /' <<<"$old_out"
  FAIL=$((FAIL + 1))
fi

# --- Batch: the setup wizard -------------------------------------------------
# §5: one question at a time, every answer written through `handoff config` as it
# is given. The wizard runs here through --wizard, which is the same code path a
# terminal takes; stdin is a pipe, so the answers below are the only input.
wiz_repo="$(mktemp -d)"
TMPDIRS+=("$wiz_repo")
git -C "$wiz_repo" init -q
git -C "$wiz_repo" config user.email test@example.com
git -C "$wiz_repo" config user.name Test
printf 'hello\n' >"$wiz_repo/hello.txt"
printf '.handoff/\n' >"$wiz_repo/.gitignore"
git -C "$wiz_repo" add .
git -C "$wiz_repo" commit -qm init
wiz_home="$wiz_repo/.home"
mkdir -p "$wiz_home/bin"
# agy's allowance is only readable through this helper, and its absence is a
# question about installing it — which needs npm. A fake that answers keeps this
# case about the wizard, not about what this machine happens to have installed.
cat >"$wiz_home/bin/antigravity-usage" <<'SH'
#!/usr/bin/env bash
printf '%s\n' '{"timestamp":"2026-12-03T00:00:00Z","method":"local","email":"a@b.c",
"promptCredits":{"available":true,"monthly":100,"usedPercentage":0.4,"remainingPercentage":0.6},
"models":[]}'
SH
chmod +x "$wiz_home/bin/antigravity-usage"
wiz_path="$wiz_home/bin:$FAKE_BIN:/usr/bin:/bin"
# The reference rate comes from a fixture: a test may not depend on the network,
# and the point here is what the wizard does with the number it is given.
cat >"$wiz_home/ecb.xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<Cube>
 <Cube time='2026-12-01'>
  <Cube currency='USD' rate='1.25'/>
  <Cube currency='CAD' rate='1.75'/>
 </Cube>
</Cube>
XML
wiz_env() {
  printf '%s\n' "XDG_CONFIG_HOME=$wiz_home/config" "XDG_CACHE_HOME=$wiz_home/cache" \
    "XDG_STATE_HOME=$wiz_home/state" "HANDOFF_QUOTA_MODE=local" \
    "HANDOFF_ANTIGRAVITY_USAGE=$wiz_home/bin/antigravity-usage" \
    "HANDOFF_FX_URL=file://$wiz_home/ecb.xml" "PATH=$wiz_path"
}
# The answers, in the order the questions come: every adapter on PATH (agy,
# claude, codex, copilot, opencode, vibe), each model, then the defaults, then
# the allowance copilot is on, then the paths a run may not touch.
# The model question differs per CLI now: agy can be asked for its list, so the
# answer is numbers (1,2) and then which one is the default; the rest have no
# listing command and take ids (or nothing). Everything else is unchanged.
wiz_answers="$(printf '%s\n' \
  y 1,2 2 \
  y '' \
  n \
  y copilot-1 \
  n \
  y '' \
  copilot 200 0 \
  CAD 1.37 \
  '' '' 25 5 10 \
  '' \
  'secret/, vendor' .env 'wf/')"
set +e
(cd "$wiz_repo" && env $(wiz_env) "$HANDOFF" init --wizard <<<"$wiz_answers" >"$wiz_repo/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.default_worker == "copilot"
    and .forbidden == ["secret/", "vendor"] and .refuse_if_exists == [".env"]
    and .branch_prefix == "wf/"
    and .workers.agy.models == ["fake-high", "fake-low"] and .workers.agy.default == "fake-low"
    and .workers.copilot.models == ["copilot-1"] and .workers.copilot.default == "copilot-1"
    and .workers.codex.enabled == false and .workers.opencode.enabled == false
    and .timeouts.worker == 200' "$wiz_repo/.handoff.json" >/dev/null 2>&1 &&
  jq -e '.credits.copilot.monthly_usd == 25 and .credits.copilot.used_usd == 5
    and .credits.copilot.reset_day == 10
    and .currency.code == "CAD" and .currency.per_usd == 1.37
    and (.setup.completed_at | length) > 0' \
    "$wiz_home/config/handoff/config.json" >/dev/null 2>&1 &&
  grep -qF '7/7  checking it' "$wiz_repo/out.txt" &&
  grep -qF 'wrote    config --user set setup.completed_at' "$wiz_repo/out.txt"; then
  printf 'ok   %s\n' "the wizard writes what it asks"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard writes what it asks: exit %s\n' "$rc"
  sed 's/^/    /' "$wiz_repo/out.txt" | tail -25
  jq -c . "$wiz_repo/.handoff.json" 2>/dev/null | sed 's/^/    /'
  jq -c . "$wiz_home/config/handoff/config.json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The same wizard again, keeping every answer: nothing in the config moves, and
# the run says so instead of rewriting it.
wiz_before="$(sha256sum "$wiz_repo/.handoff.json" | awk '{print $1}')"
# Forty empty lines: every question keeps its current value. A file, not `yes |
# head` (pipefail would report the killed `yes`) and not a here-string (a command
# substitution strips the newlines).
wiz_keep="$wiz_repo/keep.txt"
printf '\n%.0s' {1..40} >"$wiz_keep"
set +e
(cd "$wiz_repo" && env $(wiz_env) "$HANDOFF" init --wizard <"$wiz_keep" \
  >"$wiz_repo/again.txt" 2>&1)
rc=$?
set -e
wiz_after="$(sha256sum "$wiz_repo/.handoff.json" | awk '{print $1}')"
if [[ "$rc" -eq 0 && "$wiz_before" == "$wiz_after" ]] &&
  grep -qF 'kept     default_worker = copilot' "$wiz_repo/again.txt" &&
  grep -qF 'kept     forbidden = secret/, vendor' "$wiz_repo/again.txt" &&
  ! grep -qE 'wrote    config set (default_worker|forbidden|timeouts)' "$wiz_repo/again.txt"; then
  printf 'ok   %s\n' "the wizard keeps every answer on a second run"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard keeps every answer on a second run: exit %s\n' "$rc"
  grep -E '^(  wrote|  kept|  skipped|  failed)' "$wiz_repo/again.txt" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# `q` stops where it was asked: what is already written stays, and the machine
# is not marked as set up.
wiz_q="$(mktemp -d)"
TMPDIRS+=("$wiz_q")
git -C "$wiz_q" init -q
git -C "$wiz_q" config user.email test@example.com
git -C "$wiz_q" config user.name Test
printf 'hello\n' >"$wiz_q/hello.txt"
git -C "$wiz_q" add .
git -C "$wiz_q" commit -qm init
set +e
(cd "$wiz_q" && printf '%s\n' y 1 q | \
  XDG_CONFIG_HOME="$wiz_q/config" XDG_CACHE_HOME="$wiz_q/cache" \
  XDG_STATE_HOME="$wiz_q/state" HANDOFF_QUOTA_MODE=local PATH="$wiz_path" \
  "$HANDOFF" init --wizard >"$wiz_q/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF 'stopped: what is written stays written' "$wiz_q/out.txt" &&
  [[ -f "$wiz_q/.handoff.json" ]] &&
  [[ "$(jq -r '.workers.agy.default // ""' "$wiz_q/.handoff.json")" == "fake-high" ]] &&
  { [[ ! -f "$wiz_q/config/handoff/config.json" ]] ||
    [[ -z "$(jq -r '.setup.completed_at // ""' "$wiz_q/config/handoff/config.json")" ]]; }; then
  printf 'ok   %s\n' "the wizard stops at q and keeps what it wrote"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard stops at q and keeps what it wrote: exit %s\n' "$rc"
  sed 's/^/    /' "$wiz_q/out.txt" | tail -20
  FAIL=$((FAIL + 1))
fi

# The rate question offers the fetched number, so the answer to "how many CAD per
# USD" is already filled in: pressing enter takes it, and the machine file says
# the number came from the reference table rather than from a person.
printf '%s\n' '' '' '' '' '' '' '' '' '' '' '' '' '' CAD '' '' '' '' '' '' '' \
  >"$wiz_repo/rate.txt"
set +e
(cd "$wiz_repo" && env $(wiz_env) "$HANDOFF" init --wizard <"$wiz_repo/rate.txt" \
  >"$wiz_repo/rate-out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF '= 1 USD = 1.4 CAD' "$wiz_repo/rate-out.txt" &&
  jq -e '.currency.code == "CAD" and .currency.per_usd == 1.4
    and .currency.source == "ecb"' \
    "$wiz_home/config/handoff/config.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "the wizard offers the fetched rate, and enter takes it"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard offers the fetched rate, and enter takes it: exit %s\n' "$rc"
  grep -E '1 USD|how many' "$wiz_repo/rate-out.txt" | sed 's/^/    /' | head -4
  jq -c '.currency' "$wiz_home/config/handoff/config.json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# --json puts one object on stdout and the questions on stderr, so a caller can
# read the result without reading the interview.
set +e
(cd "$wiz_repo" && env $(wiz_env) "$HANDOFF" init --wizard --json <"$wiz_keep" \
  >"$wiz_repo/json.txt" 2>/dev/null)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '(.setup.state | startswith("done")) and (.setup.completed_at | length) > 0
    and .doctor.checked == true and .doctor.failed == 0
    and (.wrote | map(select(startswith("config --user set setup.completed_at"))) | length) == 1
    and .repo == "'"$wiz_repo"'"' "$wiz_repo/json.txt" >/dev/null 2>&1; then
  printf 'ok   %s\n' "the wizard reports itself as one object"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard reports itself as one object: exit %s\n' "$rc"
  sed 's/^/    /' "$wiz_repo/json.txt" | tail -10
  FAIL=$((FAIL + 1))
fi

# Outside a repository there is no per-repo file to write, so the answers land in
# the machine file and the repo half is skipped rather than invented.
wiz_nr="$(mktemp -d)"
TMPDIRS+=("$wiz_nr")
set +e
(cd "$wiz_nr" && printf '%s\n' n n n n n y '' vibe '' '' '' '' | \
  XDG_CONFIG_HOME="$wiz_nr/config" XDG_CACHE_HOME="$wiz_nr/cache" \
  XDG_STATE_HOME="$wiz_nr/state" HANDOFF_QUOTA_MODE=local PATH="$wiz_path" \
  "$HANDOFF" init --wizard >"$wiz_nr/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.default_worker == "vibe" and (.workers | has("vibe"))
    and .workers.claude.enabled == false
    and (.setup.completed_at | length) > 0' \
    "$wiz_nr/config/handoff/config.json" >/dev/null 2>&1 &&
  grep -qF 'not in a git repository' "$wiz_nr/out.txt" &&
  [[ ! -f "$wiz_nr/.handoff.json" ]]; then
  printf 'ok   %s\n' "without a repository the wizard writes the machine file"
  PASS=$((PASS + 1))
else
  printf 'FAIL without a repository the wizard writes the machine file: exit %s\n' "$rc"
  sed 's/^/    /' "$wiz_nr/out.txt" | tail -20
  FAIL=$((FAIL + 1))
fi

# The model question is answered from a list when the CLI can be asked, and the
# default is picked from what was chosen - not typed from memory. A CLI with no
# listing command gets its adapter's instructions instead of a guess.
wiz_models="$(mktemp -d)"
TMPDIRS+=("$wiz_models")
git -C "$wiz_models" init -q
git -C "$wiz_models" config user.email test@example.com
git -C "$wiz_models" config user.name Test
printf 'hello\n' >"$wiz_models/hello.txt"
printf '.handoff/\n' >"$wiz_models/.gitignore"
git -C "$wiz_models" add .
git -C "$wiz_models" commit -qm init
# agy: use it, pick 1 and 2, default 2. Everything else off, then vibe with ids.
printf '%s\n' y '1,2' 2 n n n n y 'mistral-large-4-0' vibe \
  '' '' '' '' '' '' >"$wiz_models/answers.txt"
set +e
(cd "$wiz_models" && XDG_CONFIG_HOME="$wiz_models/config" XDG_CACHE_HOME="$wiz_models/cache" \
  XDG_STATE_HOME="$wiz_models/state" HANDOFF_QUOTA_MODE=local \
  HANDOFF_ANTIGRAVITY_USAGE="$wiz_home/bin/antigravity-usage" PATH="$wiz_path" \
  "$HANDOFF" init --wizard <"$wiz_models/answers.txt" >"$wiz_models/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF 'agy offers 2 model(s):' "$wiz_models/out.txt" &&
  grep -qF '1. fake-high' "$wiz_models/out.txt" &&
  grep -qF '2. fake-low' "$wiz_models/out.txt" &&
  grep -qF 'which one should a run use by default?' "$wiz_models/out.txt" &&
  grep -qF 'handoff cannot ask vibe for its models' "$wiz_models/out.txt" &&
  grep -qF 'workers.vibe.default <alias>' "$wiz_models/out.txt" &&
  jq -e '.workers.agy.models == ["fake-high", "fake-low"]
    and .workers.agy.default == "fake-low"
    and .workers.vibe.models == ["mistral-large-4-0"]
    and .workers.vibe.default == "mistral-large-4-0"' \
    "$wiz_models/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "the wizard picks models from the list, or prints how"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard picks models from the list, or prints how: exit %s\n' "$rc"
  sed -n '/3\/7/,/4\/7/p' "$wiz_models/out.txt" | sed 's/^/    /' | head -20
  jq -c '.workers' "$wiz_models/.handoff.json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A number that is not on the list is asked again, then the configured value is
# kept. Silently reading "9" as something else would be worse than asking twice.
before_models="$(sha256sum "$wiz_models/.handoff.json" | awk '{print $1}')"
# Three bad numbers at the agy question, then every other answer empty, so the
# only thing this run could change is what the bad input would have set.
printf '%s\n' '' 9 9 9 '' '' '' '' '' '' '' '' '' '' '' '' '' '' '' '' '' '' \
  >"$wiz_models/bad.txt"
set +e
(cd "$wiz_models" && XDG_CONFIG_HOME="$wiz_models/config" XDG_CACHE_HOME="$wiz_models/cache" \
  XDG_STATE_HOME="$wiz_models/state" HANDOFF_QUOTA_MODE=local \
  HANDOFF_ANTIGRAVITY_USAGE="$wiz_home/bin/antigravity-usage" PATH="$wiz_path" \
  "$HANDOFF" init --wizard <"$wiz_models/bad.txt" >"$wiz_models/bad-out.txt" 2>&1)
rc=$?
set -e
after_models="$(sha256sum "$wiz_models/.handoff.json" | awk '{print $1}')"
if [[ "$rc" -eq 0 ]] &&
  [[ "$(grep -o 'enter numbers from 1 to 2' "$wiz_models/bad-out.txt" | wc -l | tr -d ' ')" -eq 2 ]] &&
  grep -qF 'not a number on that list; kept fake-low' "$wiz_models/bad-out.txt" &&
  [[ "$before_models" == "$after_models" ]]; then
  printf 'ok   %s\n' "the wizard re-asks a number that is not on the list"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard re-asks a number that is not on the list: exit %s\n' "$rc"
  grep -E 'enter numbers|not a number' "$wiz_models/bad-out.txt" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A required check that fails must not leave a machine that claims to be set up.
# The config here already breaks doctor's continue-rounds check (the fake vibe
# has no --help, so the resume token cannot be verified) and every empty answer
# keeps it: the wizard walks to the end, doctor refuses, and the mark stays off.
wiz_bad="$(mktemp -d)"
TMPDIRS+=("$wiz_bad")
git -C "$wiz_bad" init -q
git -C "$wiz_bad" config user.email test@example.com
git -C "$wiz_bad" config user.name Test
printf 'hello\n' >"$wiz_bad/hello.txt"
printf '.handoff/\n' >"$wiz_bad/.gitignore"
cat >"$wiz_bad/.handoff.json" <<'JSON'
{
  "forbidden": [".handoff.json"],
  "refuse_if_exists": [],
  "branch_prefix": "handoff/",
  "default_worker": "vibe",
  "workers": { "vibe": { "default": "fake-model" } },
  "timeouts": { "worker": 420, "accept": 600 },
  "continue": { "rounds": 2 }
}
JSON
git -C "$wiz_bad" add .
git -C "$wiz_bad" commit -qm init
printf '\n%.0s' {1..60} >"$wiz_bad/keep.txt"
set +e
(cd "$wiz_bad" && XDG_CONFIG_HOME="$wiz_bad/config" XDG_CACHE_HOME="$wiz_bad/cache" \
  XDG_STATE_HOME="$wiz_bad/state" HANDOFF_QUOTA_MODE=local \
  HANDOFF_ANTIGRAVITY_USAGE="$wiz_home/bin/antigravity-usage" PATH="$wiz_path" \
  "$HANDOFF" init --wizard <"$wiz_bad/keep.txt" >"$wiz_bad/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] &&
  grep -qF '7/7  checking it' "$wiz_bad/out.txt" &&
  grep -qF 'continue rounds' "$wiz_bad/out.txt" &&
  grep -qF 'setup: incomplete' "$wiz_bad/out.txt" &&
  { [[ ! -f "$wiz_bad/config/handoff/config.json" ]] ||
    [[ -z "$(jq -r '.setup.completed_at // ""' "$wiz_bad/config/handoff/config.json")" ]]; } &&
  [[ "$(jq -r '.continue.rounds // 0' "$wiz_bad/.handoff.json")" == "2" ]]; then
  printf 'ok   %s\n' "the wizard refuses to mark setup when a required check fails"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard refuses to mark setup when a required check fails: exit %s\n' "$rc"
  sed 's/^/    /' "$wiz_bad/out.txt" | tail -14
  jq -c '{setup}' "$wiz_bad/config/handoff/config.json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# ... and the same run says so in one object, with doctor's numbers beside the
# state, so a caller never has to parse the prose.
set +e
(cd "$wiz_bad" && XDG_CONFIG_HOME="$wiz_bad/config2" XDG_CACHE_HOME="$wiz_bad/cache" \
  XDG_STATE_HOME="$wiz_bad/state" HANDOFF_QUOTA_MODE=local \
  HANDOFF_ANTIGRAVITY_USAGE="$wiz_home/bin/antigravity-usage" PATH="$wiz_path" \
  "$HANDOFF" init --wizard --json <"$wiz_bad/keep.txt" >"$wiz_bad/json.txt" 2>/dev/null)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] &&
  jq -e '.setup.state == "incomplete" and .setup.completed_at == null
    and .doctor.checked == true and .doctor.failed > 0' "$wiz_bad/json.txt" >/dev/null 2>&1; then
  printf 'ok   %s\n' "an incomplete setup reports itself as one object"
  PASS=$((PASS + 1))
else
  printf 'FAIL an incomplete setup reports itself as one object: exit %s\n' "$rc"
  tail -3 "$wiz_bad/json.txt" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# --- Batch: handoff models ---------------------------------------------------
# Only two of the shipped CLIs publish a catalogue, and the wizard may not guess
# at the others: `claude models` is a prompt that spends a request. These cases
# keep discovery inside the adapter, and keep the honest answer honest.
mod_home="$(mktemp -d)"
TMPDIRS+=("$mod_home")
mod_env() {
  printf '%s\n' "XDG_CACHE_HOME=$mod_home/cache" "XDG_CONFIG_HOME=$mod_home/config" \
    "HANDOFF_MODELS_TIMEOUT=10" "PATH=$FAKE_BIN:/usr/bin:/bin"
}
if env $(mod_env) "$HANDOFF" models --json --worker agy >"$mod_home/agy.json" 2>&1 &&
  jq -e '.workers[0].source == "listed" and .workers[0].installed == true
    and (.workers[0].models | length) == 2
    and .workers[0].models[0].id == "fake-high"
    and .workers[0].models[0].label == "Fake (High)"' "$mod_home/agy.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "models reads a listing from the CLI that has one"
  PASS=$((PASS + 1))
else
  printf 'FAIL models reads a listing from the CLI that has one\n'
  head -3 "$mod_home/agy.json" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A catalogue moves in weeks: the second call answers from the cache, and
# --refresh is how a caller asks anyway.
if env $(mod_env) "$HANDOFF" models --json --worker agy |
  jq -e '.workers[0].cached == true' >/dev/null 2>&1 &&
  env $(mod_env) "$HANDOFF" models --json --worker agy --refresh |
  jq -e '.workers[0].cached == false and .workers[0].source == "listed"' >/dev/null 2>&1; then
  printf 'ok   %s\n' "models caches a listing and --refresh ignores the cache"
  PASS=$((PASS + 1))
else
  printf 'FAIL models caches a listing and --refresh ignores the cache\n'
  FAIL=$((FAIL + 1))
fi

# The four that cannot be asked answer with the way to do it instead. That is an
# answer, not an error: exit 0, the instructions, and no invented id.
if env $(mod_env) "$HANDOFF" models --json --worker vibe >"$mod_home/vibe.json" 2>&1 &&
  jq -e '.workers[0].source == "instructions"
    and (.workers[0].models | length) == 0
    and (.workers[0].instructions | test("workers.vibe.default"))' \
    "$mod_home/vibe.json" >/dev/null 2>&1 &&
  env $(mod_env) "$HANDOFF" models --worker vibe |
  grep -qF 'cannot be listed'; then
  printf 'ok   %s\n' "a CLI with no listing command says how instead"
  PASS=$((PASS + 1))
else
  printf 'FAIL a CLI with no listing command says how instead\n'
  head -3 "$mod_home/vibe.json" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A worker that is not installed is not probed at all, and says which command it
# would have run.
mkdir -p "$mod_home/cfg2/handoff"
printf '{"workers":{"opencode":{"command":"handoff-no-such-cli"}}}\n' \
  >"$mod_home/cfg2/handoff/config.json"
if env XDG_CONFIG_HOME="$mod_home/cfg2" XDG_CACHE_HOME="$mod_home/cache2" \
  PATH="$FAKE_BIN:/usr/bin:/bin" HANDOFF_MODELS_TIMEOUT=10 \
  "$HANDOFF" models --json --worker opencode >"$mod_home/missing.json" 2>&1 &&
  jq -e '.workers[0].installed == false and .workers[0].source == "unavailable"
    and (.workers[0].reason | test("handoff-no-such-cli is not on PATH"))' \
    "$mod_home/missing.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "models does not probe a CLI that is not installed"
  PASS=$((PASS + 1))
else
  printf 'FAIL models does not probe a CLI that is not installed\n'
  FAIL=$((FAIL + 1))
fi

set +e
env $(mod_env) "$HANDOFF" models --worker nope >"$mod_home/nope.txt" 2>&1
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF 'no adapter for nope' "$mod_home/nope.txt"; then
  printf 'ok   %s\n' "models refuses a worker that has no adapter"
  PASS=$((PASS + 1))
else
  printf 'FAIL models refuses a worker that has no adapter: exit %s\n' "$rc"
  FAIL=$((FAIL + 1))
fi

# The two keys the wizard needs and the config never had: a list of paths, and a
# refusal of an absolute one (a prefix match against repo-relative writes could
# never match it, so writing it would be a lie).
if (cd "$wiz_repo" && "$HANDOFF" config set forbidden "a/, b c" >/dev/null 2>&1) &&
  jq -e '.forbidden == ["a/", "b", "c"]' "$wiz_repo/.handoff.json" >/dev/null 2>&1 &&
  (cd "$wiz_repo" && "$HANDOFF" config set refuse_if_exists "data/" >/dev/null 2>&1) &&
  jq -e '.refuse_if_exists == ["data/"]' "$wiz_repo/.handoff.json" >/dev/null 2>&1 &&
  (cd "$wiz_repo" && "$HANDOFF" config set forbidden "" >/dev/null 2>&1) &&
  jq -e '.forbidden == [".handoff.json"]' "$wiz_repo/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "config writes forbidden and refuse_if_exists"
  PASS=$((PASS + 1))
else
  printf 'FAIL config writes forbidden and refuse_if_exists\n'
  jq -c '{forbidden, refuse_if_exists}' "$wiz_repo/.handoff.json" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi
set +e
(cd "$wiz_repo" && "$HANDOFF" config set forbidden "/etc" >"$wiz_repo/abs.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF 'paths relative to the repo root' "$wiz_repo/abs.txt"; then
  printf 'ok   %s\n' "config refuses an absolute forbidden path"
  PASS=$((PASS + 1))
else
  printf 'FAIL config refuses an absolute forbidden path: exit %s\n' "$rc"
  sed 's/^/    /' "$wiz_repo/abs.txt"
  FAIL=$((FAIL + 1))
fi

# status carries the setup state, so a screen never has to guess it.
if (cd "$wiz_repo" && env $(wiz_env) "$HANDOFF" status --json) |
  jq -e '.setup.completed == true and (.setup.completed_at | length) > 0' >/dev/null 2>&1 &&
  (cd "$wiz_nr" && XDG_CONFIG_HOME="$wiz_nr/none" PATH="$wiz_path" "$HANDOFF" status --json) |
  jq -e '.setup.completed == false
    and (.setup.needs | map(select(startswith("this machine has no config"))) | length) == 1' \
  >/dev/null 2>&1; then
  printf 'ok   %s\n' "status reports whether setup is finished"
  PASS=$((PASS + 1))
else
  printf 'FAIL status reports whether setup is finished\n'
  (cd "$wiz_repo" && env $(wiz_env) "$HANDOFF" status --json) | jq -c .setup | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Two places say what an unfinished setup still wants: Overview names the key,
# and the setup screen's first stage lists the needs themselves.
wiz_over="$(cd "$wiz_nr" && XDG_CONFIG_HOME="$wiz_nr/none" PATH="$wiz_path" \
  "$HANDOFF" tui --dump overview 2>&1)"
# A machine with no config at all, so the setup screen has needs to list: this
# repo's own home is already marked.
wiz_set="$(cd "$wiz_nr" && XDG_CONFIG_HOME="$wiz_nr/none" PATH="$wiz_path" \
  "$HANDOFF" tui --dump setup --stage 1 2>&1)"
if grep -qF 'setup is not finished' <<<"$wiz_over" &&
  grep -qF 'run handoff init' <<<"$wiz_over" &&
  grep -qF 'still to do' <<<"$wiz_set" &&
  grep -qF 'never marked' <<<"$wiz_set"; then
  printf 'ok   %s\n' "the interface says which part of setup is missing"
  PASS=$((PASS + 1))
else
  printf 'FAIL the interface says which part of setup is missing\n'
  sed 's/^/    /' <<<"$wiz_over" | head -12
  sed 's/^/    /' <<<"$wiz_set" | head -12
  FAIL=$((FAIL + 1))
fi

# --- Templates ---------------------------------------------------------------
# A template is documentation that runs: it must parse, and while unfinished it
# must refuse rather than write a plausible-but-wrong report.
bad=""
for f in "$ROOT"/share/workers/templates/*.sh; do
  bash -n "$f" 2>/dev/null || bad+=" $(basename "$f")"
done
if [[ -z "$bad" ]]; then
  printf 'ok   %s\n' "templates parse"
  PASS=$((PASS + 1))
else
  printf 'FAIL templates parse:%s\n' "$bad"
  FAIL=$((FAIL + 1))
fi

# The unfinished skeleton stops the run and says what to edit.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
mkdir -p "$dir/.handoff/workers"
cp "$ROOT/share/workers/templates/commandcode.sh" "$dir/.handoff/workers/commandcode.sh"
set_config "$dir" '.default_worker = "commandcode" | .workers.commandcode = {command: "opencode"}'
set +e
(cd "$dir" && HANDOFF_ALLOW_REPO_WORKERS=1 PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF "commandcode adapter is unfinished" "$dir/out.txt"; then
  printf 'ok   %s\n' "unfinished template refuses"
  PASS=$((PASS + 1))
else
  printf 'FAIL unfinished template refuses: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# doctor flags the same thing instead of letting it look installed.
set +e
(cd "$dir" && HANDOFF_ALLOW_REPO_WORKERS=1 PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor >"$dir/doc.txt" 2>&1)
rc=$?
set -e
if grep -qF "still a template" "$dir/doc.txt" &&
  grep -qF "repo adapter" "$dir/doc.txt"; then
  printf 'ok   %s\n' "doctor warns on template"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor warns on template: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/doc.txt"
  FAIL=$((FAIL + 1))
fi

# A provider preset is a thin alias over the verified opencode adapter: the loop
# and the parsing are shared, only the provider and default model differ.
args="$(WORKER_DIR="$ROOT/share/workers" MODEL="" bash -c '
  source "$1/share/workers/templates/openrouter.sh"
  adapter_args "hi" ""
  printf "%s\n" "${ARGS[@]}"
' _ "$ROOT" 2>/dev/null)"
if grep -qxF "run" <<<"$args" && grep -qxF -- "--format" <<<"$args" &&
  grep -qxF "openrouter/anthropic/claude-sonnet-4.5" <<<"$args" &&
  [[ "$(WORKER_DIR="$ROOT/share/workers" bash -c '
      source "$1/share/workers/templates/openrouter.sh"; printf "%s" "$adapter_provider"' _ "$ROOT")" == "openrouter" ]]; then
  printf 'ok   %s\n' "provider preset delegates"
  PASS=$((PASS + 1))
else
  printf 'FAIL provider preset delegates\n'
  printf '%s\n' "$args" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# codex resumes with a subcommand, and that subcommand does not accept --json or
# --output-schema: the adapter must drop them or every resumed round fails.
fresh="$(bash -c 'source "$1/share/workers/codex.sh"; MODEL=x EFFORT=high SCHEMA=/s.json MAX_TURNS_SET=0 MAX_PRICE_SET=0; adapter_args "hi" ""; printf "%s\n" "${ARGS[@]}"' _ "$ROOT" 2>/dev/null)"
resumed="$(bash -c 'source "$1/share/workers/codex.sh"; MODEL=x EFFORT=high SCHEMA=/s.json MAX_TURNS_SET=0 MAX_PRICE_SET=0; adapter_args "hi" "ses_1"; printf "%s\n" "${ARGS[@]}"' _ "$ROOT" 2>/dev/null)"
if grep -qxF -- "--json" <<<"$fresh" && ! grep -qxF -- "--json" <<<"$resumed" &&
  grep -qxF "resume" <<<"$resumed" && grep -qxF "ses_1" <<<"$resumed"; then
  printf 'ok   %s\n' "codex resume drops --json"
  PASS=$((PASS + 1))
else
  printf 'FAIL codex resume drops --json\n'
  printf 'fresh:\n%s\nresumed:\n%s\n' "$fresh" "$resumed" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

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

# --- Shared interface: status and the TUI ------------------------------------
# The TUI must read this object and shell out for actions, so the contract it
# depends on is tested here rather than through a terminal.
dir="$(new_repo)"
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json >"$dir/status.json" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && jq -e '
  .version != null and .repo != null
  and .config.valid == true and (.config.default_worker | length > 0)
  and (.workers | length) >= 4
  and (.workers | all(has("name") and has("provider") and has("installed") and has("ready")))
  and .git.branch != null and (.git.worktrees | type) == "array"
  and (.diagnostics.passed | tonumber) > 0' "$dir/status.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "status json"
  PASS=$((PASS + 1))
else
  printf 'FAIL status json: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/status.json"
  FAIL=$((FAIL + 1))
fi

# A repo with no config still reports: this is what a user runs first.
dir="$(new_repo)"
rm -f "$dir/.handoff.json"
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json >"$dir/status.json" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && jq -e '
  .config.exists == false and .config.valid == false
  and (.workers | length) >= 4 and (.diagnostics.failed | tonumber) > 0' \
  "$dir/status.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "status without config"
  PASS=$((PASS + 1))
else
  printf 'FAIL status without config: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/status.json"
  FAIL=$((FAIL + 1))
fi

# After one run, status carries the usage digest the Usage and History views need.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
(cd "$dir" && FAKE_MODE=ok FAKE_COST=0.25 FAKE_MODEL_USED=glm-5-3 PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" --worker vibe --model glm-5 "$brief" >/dev/null 2>&1)
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json >"$dir/status.json" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && jq -e '
  .usage.totals.runs == 1 and .usage.totals.passed == 1
  and (.usage.groups | length) == 1
  and .usage.groups[0].cost == 0.25 and .usage.groups[0].cost_known == true
  and (.usage.recent | length) == 1' "$dir/status.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "status carries usage"
  PASS=$((PASS + 1))
else
  printf 'FAIL status carries usage: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/status.json"
  FAIL=$((FAIL + 1))
fi

# report --json and the prose table must agree, or the TUI would show different
# numbers than the CLI for the same log.
prose="$(cd "$dir" && "$ROOT/bin/handoff-report" 2>&1 | sed -n 's/^\([0-9][0-9]*\) run(s).*/\1/p')"
json="$(cd "$dir" && "$ROOT/bin/handoff-report" --json | jq -r '.totals.runs')"
if [[ -n "$prose" && "$prose" == "$json" ]]; then
  printf 'ok   %s\n' "report json agrees with table"
  PASS=$((PASS + 1))
else
  printf 'FAIL report json agrees with table: table=%s json=%s\n' "$prose" "$json"
  FAIL=$((FAIL + 1))
fi

# --- the display rate: the one number that is fetched, not typed --------------
# A price is typed because nothing can verify a vendor's catalogue. A rate is
# published, so it is read from the reference table - once a day, and from a
# fixture here, because a test may not depend on the network.
fx_dir="$(mktemp -d)"
TMPDIRS+=("$fx_dir")
mkdir -p "$fx_dir/xdg"
cat >"$fx_dir/ecb.xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<gesmes:Envelope xmlns:gesmes="http://www.gesmes.org/xml/2002-08-01">
<Cube>
 <Cube time='2026-12-01'>
  <Cube currency='USD' rate='1.25'/>
  <Cube currency='CAD' rate='1.75'/>
  <Cube currency="JPY" rate="200"/>
 </Cube>
</Cube>
</gesmes:Envelope>
XML
fx_env() {
  printf '%s\n' "XDG_CONFIG_HOME=$fx_dir/xdg/config" "XDG_CACHE_HOME=$fx_dir/xdg/cache" \
    "HANDOFF_FX_URL=file://$fx_dir/ecb.xml" "PATH=$FAKE_BIN:/usr/bin:/bin"
}
fx_run() { env $(fx_env) "$HANDOFF" "$@"; }

if fx_run currency CAD --json >"$fx_dir/cad.json" 2>&1 &&
  jq -e '.code == "CAD" and .fetched.per_usd == 1.4 and .fetched.source == "ecb"
    and (.fetched.as_of | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$"))
    and .configured == null and .used == 1.4' "$fx_dir/cad.json" >/dev/null 2>&1 &&
  fx_run currency USD --json | jq -e '.used == 1 and .fetched.per_usd == 1' >/dev/null 2>&1 &&
  fx_run currency EUR --json | jq -e '.fetched.per_usd == 0.8' >/dev/null 2>&1 &&
  fx_run currency JPY --json | jq -e '.fetched.per_usd == 160' >/dev/null 2>&1; then
  printf 'ok   %s\n' "currency reads the reference table, both quote styles and EUR"
  PASS=$((PASS + 1))
else
  printf 'FAIL currency reads the reference table, both quote styles and EUR\n'
  cat "$fx_dir/cad.json" | head -3 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Cached for a day: with the source gone, the answer still comes back. --refresh
# is how a caller asks anyway, and then the failure is reported instead.
mv "$fx_dir/ecb.xml" "$fx_dir/ecb.xml.away"
cached_ok=0
fx_run currency CAD --json | jq -e '.fetched.per_usd == 1.4' >/dev/null 2>&1 && cached_ok=1
refreshed="$(fx_run currency CAD --json --refresh 2>&1)"
mv "$fx_dir/ecb.xml.away" "$fx_dir/ecb.xml"
if [[ "$cached_ok" -eq 1 ]] &&
  jq -e '.fetched == null and (.reason | test("no rate"))' <<<"$refreshed" >/dev/null 2>&1; then
  printf 'ok   %s\n' "currency answers from the cache, and --refresh admits it cannot"
  PASS=$((PASS + 1))
else
  printf 'FAIL currency answers from the cache, and --refresh admits it cannot\n'
  printf '%s\n' "$refreshed" | head -3 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A rate you typed wins over the fetched one, and says so: "typed" is a different
# fact from "ecb", and the table is where that matters.
fx_run config --user set currency.code CAD >/dev/null 2>&1
fx_run config --user set currency.per_usd 1.5 >/dev/null 2>&1
fx_run config --user set currency.source typed >/dev/null 2>&1
if fx_run currency --json | jq -e '.configured == 1.5 and .used == 1.5 and .fetched.per_usd == 1.4' >/dev/null 2>&1 &&
  fx_run currency | grep -qF 'typed, so it wins'; then
  printf 'ok   %s\n' "a typed rate wins over the fetched one"
  PASS=$((PASS + 1))
else
  printf 'FAIL a typed rate wins over the fetched one\n'
  fx_run currency | head -3 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Back to USD: the rate and its date go, so nothing stale is left behind.
fx_run config --user set currency.code USD >/dev/null 2>&1
if jq -e '.currency.code == "USD" and (.currency | has("per_usd") | not)
    and (.currency | has("source") | not)' \
  "$fx_dir/xdg/config/handoff/config.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "choosing USD drops the rate and its source"
  PASS=$((PASS + 1))
else
  printf 'FAIL choosing USD drops the rate and its source\n'
  jq -c '.currency' "$fx_dir/xdg/config/handoff/config.json" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# doctor says when a code has no rate, or a rate has aged: both are silent
# confusions otherwise.
printf '%s\n' '{"currency":{"code":"CAD"}}' >"$fx_dir/xdg/config/handoff/config.json"
doc_no_rate="$(cd "$(new_repo)" && PATH="$FAKE_BIN:$PATH" XDG_CONFIG_HOME="$fx_dir/xdg/config" \
  "$HANDOFF" doctor 2>&1)"
printf '%s\n' '{"currency":{"code":"CAD","per_usd":1.4,"rate_at":"2020-01-01","source":"ecb"}}' \
  >"$fx_dir/xdg/config/handoff/config.json"
doc_stale="$(cd "$(new_repo)" && PATH="$FAKE_BIN:$PATH" XDG_CONFIG_HOME="$fx_dir/xdg/config" \
  "$HANDOFF" doctor 2>&1)"
if grep -qF 'no rate is set' <<<"$doc_no_rate" &&
  grep -qF 'days old' <<<"$doc_stale"; then
  printf 'ok   %s\n' "doctor warns about a missing and an aged rate"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor warns about a missing and an aged rate\n'
  grep -E 'currency' <<<"$doc_no_rate" <<<"$doc_stale" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# --- the setup screen: the wizard as a form ----------------------------------
# The line-based interview is still there for a pipe and for CI. This is the same
# interview for a person, so the worker list is a list and the models are the ids
# the CLI publishes. A dump renders one stage without a terminal.
setup_repo="$(new_repo)"
setup_env() {
  printf '%s\n' "XDG_CONFIG_HOME=$setup_repo/.home/config" "XDG_CACHE_HOME=$setup_repo/.home/cache" \
    "XDG_STATE_HOME=$setup_repo/.home/state" "HANDOFF_QUOTA_MODE=local" \
    "HANDOFF_MODELS_TIMEOUT=10" "PATH=$FAKE_BIN:/usr/bin:/bin"
}
setup_dump() { (cd "$setup_repo" && env $(setup_env) "$ROOT/bin/handoff-tui" --dump setup --width 96 "$@"); }
if setup_dump | grep -qF 'SETUP' &&
  setup_dump | grep -qF '1 Environment' &&
  setup_dump | grep -qF 'nothing is written until the review stage' &&
  setup_dump --stage 2 | grep -qF 'on PATH' &&
  setup_dump --stage 2 | grep -qF 'agy' &&
  setup_dump --stage 3 | grep -qF '2 model(s) from the CLI' &&
  setup_dump --stage 3 | grep -qF 'fake-high' &&
  # A CLI with no listing command gets the instructions and a box for the id.
  setup_dump --stage 3 | grep -qF 'ids [ ' &&
  setup_dump --stage 3 | grep -qF "the CLI's own default" &&
  # Execution and safety are one stage: how a run behaves and what it may touch.
  setup_dump --stage 4 | grep -qF 'default worker' &&
  setup_dump --stage 4 | grep -qF 'a run may never write' &&
  setup_dump --stage 4 | grep -qF 'resume budget (s)' &&
  setup_dump --stage 4 | grep -qF 'the worker a run uses when the brief' &&
  setup_dump --stage 5 | grep -qF 'press enter to mark this machine set up' &&
  ! setup_dump --stage 4 | grep -qF 'Safety'; then
  printf 'ok   %s\n' "the setup screen renders every stage without a terminal"
  PASS=$((PASS + 1))
else
  printf 'FAIL the setup screen renders every stage without a terminal\n'
  setup_dump --stage 3 | head -8 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A catalogue longer than the terminal scrolls: the window follows the cursor and
# says how much is left on each side, so no id is reachable only by shrinking the
# font. The line count must fit the room it is given.
scroll_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.setup import Setup
from tui.style import plain

doc = {"workers": [{"name": "opencode", "enabled": True, "installed": True,
                    "configured": True}],
       "config": {"default_worker": "opencode"}}
models = [{"id": "provider/model-%02d" % i} for i in range(24)]


def run(*args):
    if args[0] == "models":
        return 0, json.dumps({"workers": [{"source": "listed", "models": models}]}), ""
    return 0, "", ""


form = Setup(doc, run, lambda label: "")
form.go(2, wait=True)
form.index = len(form.rows) - 1          # the last id
lines = [plain(line).rstrip() for line in form.lines(92, room=14)]
print("lines=%d last=%s" % (len(lines), any("provider/model-23" in l for l in lines)))
print("\n".join(lines))
PYEOF
)"
if grep -qE 'lines=1[0-4] last=True' <<<"$scroll_out" &&
  grep -qF 'line(s) above' <<<"$scroll_out" &&
  ! grep -qF 'line(s) below' <<<"$scroll_out" &&
  grep -qE 'q quit|enter next' <<<"$scroll_out"; then
  printf 'ok   %s\n' "a long model list scrolls to the cursor"
  PASS=$((PASS + 1))
else
  printf 'FAIL a long model list scrolls to the cursor\n'
  printf '%s\n' "$scroll_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# There is no settings view any more: its read-only facts are the setup screen's
# first stage, and asking for the old view says so instead of drawing nothing.
# `|| true`: asking for the gone view exits 2, and this is the test for that, so
# the assignment itself must not stop the suite.
old_view="$(cd "$setup_repo" && env $(setup_env) "$ROOT/bin/handoff-tui" --dump settings 2>&1 || true)"
if grep -qF 'unknown view settings' <<<"$old_view" &&
  setup_dump --stage 1 | grep -qF 'currency'; then
  printf 'ok   %s\n' "the settings view is gone and its facts are in setup"
  PASS=$((PASS + 1))
else
  printf 'FAIL the settings view is gone and its facts are in setup\n'
  printf '%s\n' "$old_view" | head -3 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A CLI with no listing command is answered where the question is asked: the box
# under its instructions takes the ids, and the plan carries them — no prompt, no
# separate screen.
box_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.setup import Setup

doc = {"workers": [{"name": "claude", "enabled": True, "installed": True,
                    "configured": True, "models": [], "default_model": ""}],
       "config": {"default_worker": "claude"}}


def run(*args):
    if args[0] == "models":
        return 0, json.dumps({"workers": [{"source": "instructions",
                                           "instructions": "name an id"}]}), ""
    return 0, "", ""


form = Setup(doc, run, lambda label: "")
form.go(2, wait=True)
form.index = [i for i, r in enumerate(form.rows) if r[0] == "ids"][0]
form.key(ord("t"))
for ch in "claude-sonnet-4-5, claude-opus-4-1":
    form.key(ord(ch))
form.key(13)
print("\n".join(label for _args, label in form.planned()))
PYEOF
)"
if grep -qF 'workers.claude.models = claude-sonnet-4-5,claude-opus-4-1' <<<"$box_out" &&
  grep -qF 'workers.claude.default = claude-sonnet-4-5' <<<"$box_out"; then
  printf 'ok   %s\n' "the ids box takes the ids a CLI will not list"
  PASS=$((PASS + 1))
else
  printf 'FAIL the ids box takes the ids a CLI will not list\n'
  printf '%s\n' "$box_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Opening the Models stage must not wait for the CLIs: the listing command can
# spend its whole timeout, so the stage draws at once and fills in when the
# answers land — the difference between a form and a hang.
slow_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys, time
sys.path.insert(0, os.environ["LIB"])
from tui.setup import Setup

doc = {"workers": [{"name": "slow", "enabled": True, "installed": True,
                    "configured": True}],
       "config": {"default_worker": "slow"}}


def run(*args):
    if args[0] == "models":
        time.sleep(1.5)
        return 0, json.dumps({"workers": [{"source": "listed",
                                           "models": [{"id": "m1"}]}]}), ""
    return 0, "", ""


form = Setup(doc, run, lambda label: "")
start = time.time()
form.go(2)
first = time.time() - start
asking = any("asking the CLI" in line for line in form.lines(92))
time.sleep(2)
filled = any("1 model(s) from the CLI" in line for line in form.lines(92))
print("open=%.2f asking=%s filled=%s" % (first, asking, filled))
PYEOF
)"
if grep -qE 'open=0\.[0-4][0-9] asking=True filled=True' <<<"$slow_out"; then
  printf 'ok   %s\n' "the models stage opens before the CLIs answer"
  PASS=$((PASS + 1))
else
  printf 'FAIL the models stage opens before the CLIs answer\n'
  printf '%s\n' "$slow_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# ... and applying writes through `handoff config`, then asks `handoff init
# --finish` whether this machine is set up. Picking a model and making it the
# default is the smallest real change; the mark must follow doctor.
cat >"$setup_repo/drive-setup.py" <<'DRIVER'
import json, os, sys

sys.path.insert(0, os.environ["TUI_LIB"])
from tui import paths
paths.set_entry(os.environ["TUI_ENTRY"])
from tui.core import handoff, status
from tui.setup import Setup

doc, err = status()
if doc is None:
    print(json.dumps({"error": err}))
    raise SystemExit(1)
form = Setup(doc, handoff, lambda label: "")
form.go(2, wait=True)           # Models (wait: no loop here to catch up later)
for i, (kind, name, value) in enumerate(form.rows):
    if kind == "model" and value == "fake-low":
        form.index = i
        form.key(ord(" "))       # pick it
        form.key(ord("d"))       # and make it the default
        break
form.go(4)                      # Review (five stages: 1..5)
form.key(13)                    # apply
print(json.dumps({"setup": (form.finished or {}).get("setup"),
                  "changes": form.changes,
                  "failures": getattr(form, "failures", None)}))
DRIVER
setup_out="$(cd "$setup_repo" && env $(setup_env) TUI_LIB="$ROOT/lib" \
  TUI_ENTRY="$ROOT/bin/handoff-tui" python3 "$setup_repo/drive-setup.py" 2>&1)"
if jq -e '(.setup.state | startswith("done")) and (.failures | length) == 0' \
    <<<"$setup_out" >/dev/null 2>&1 &&
  jq -e '.workers.agy.models == ["fake-low"] and .workers.agy.default == "fake-low"' \
    "$setup_repo/.handoff.json" >/dev/null 2>&1 &&
  jq -e '(.setup.completed_at | length) > 0' \
    "$setup_repo/.home/config/handoff/config.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "the setup screen writes through config and lets doctor mark it"
  PASS=$((PASS + 1))
else
  printf 'FAIL the setup screen writes through config and lets doctor mark it\n'
  printf '%s\n' "$setup_out" | head -4 | sed 's/^/    /'
  jq -c '.workers.agy' "$setup_repo/.handoff.json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A required check that fails must not be marked from this screen either: the
# same gate as the line wizard, because it is the same `init --finish`.
printf '%s\n' '{"workers": {"agy": {"default": "fake"}}, "continue": {"rounds": 3}}' \
  >"$setup_repo/.handoff.json"
git -C "$setup_repo" add .handoff.json && git -C "$setup_repo" commit -qm rounds
setup_refused="$(cd "$setup_repo" && env $(setup_env) TUI_LIB="$ROOT/lib" \
  TUI_ENTRY="$ROOT/bin/handoff-tui" XDG_CONFIG_HOME="$setup_repo/.fresh/config" \
  python3 "$setup_repo/drive-setup.py" 2>&1)"
if jq -e '.setup.state == "incomplete"' <<<"$setup_refused" >/dev/null 2>&1 &&
  { [[ ! -f "$setup_repo/.fresh/config/handoff/config.json" ]] ||
    [[ -z "$(jq -r '.setup.completed_at // ""' "$setup_repo/.fresh/config/handoff/config.json")" ]]; }; then
  printf 'ok   %s\n' "the setup screen refuses to mark a failing setup"
  PASS=$((PASS + 1))
else
  printf 'FAIL the setup screen refuses to mark a failing setup\n'
  printf '%s\n' "$setup_refused" | head -3 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# --- config: the only writer of .handoff.json --------------------------------
# The TUI's Workers screen must not edit JSON itself, so every worker action is
# a core command. These are the ones it calls.
cfg_dir="$(new_repo)"
set +e
(cd "$cfg_dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config add-worker vibe --model m1 >/dev/null 2>&1)
(cd "$cfg_dir" && "$HANDOFF" config set default_worker vibe >/dev/null 2>&1)
set -e
if jq -e '.workers.vibe.default == "m1" and .default_worker == "vibe"' "$cfg_dir/.handoff.json" >/dev/null; then
  printf 'ok   %s\n' "config adds a worker and sets the default"
  PASS=$((PASS + 1))
else
  printf 'FAIL config adds a worker and sets the default\n'
  sed 's/^/    /' "$cfg_dir/.handoff.json"
  FAIL=$((FAIL + 1))
fi

# A worker may be configured with several models, and `default` says which one a
# run picks. `model` was the old name for that key: it is still read, and a write
# moves it, so an existing config keeps working without a migration step.
cfg_multi="$(new_repo)"
(cd "$cfg_multi" && "$HANDOFF" config set workers.agy.models \
  "alpha, beta/gamma:1, mistral-large" >/dev/null 2>&1)
(cd "$cfg_multi" && "$HANDOFF" config set workers.agy.default beta/gamma:1 >/dev/null 2>&1)
if jq -e '.workers.agy.models == ["alpha", "beta/gamma:1", "mistral-large"]
    and .workers.agy.default == "beta/gamma:1"' \
  "$cfg_multi/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "config writes the model list and default for a worker"
  PASS=$((PASS + 1))
else
  printf 'FAIL config writes the model list and default for a worker\n'
  jq -c '.workers.agy' "$cfg_multi/.handoff.json" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The old spelling keeps working: a config that says `model` still runs on it,
# and the first write of `default` moves the file to the one name.
cfg_legacy="$(new_repo)"
set_config "$cfg_legacy" '.workers.agy = {"model": "legacy-id"}'
legacy_model="$(cd "$cfg_legacy" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json |
  jq -r '.workers[] | select(.name == "agy") | .default_model')"
(cd "$cfg_legacy" && "$HANDOFF" config set workers.agy.default new-id >/dev/null 2>&1)
if [[ "$legacy_model" == "legacy-id" ]] &&
  jq -e '.workers.agy.default == "new-id" and (.workers.agy | has("model") | not)' \
    "$cfg_legacy/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a config that still says model keeps running, and migrates on write"
  PASS=$((PASS + 1))
else
  printf 'FAIL a config that still says model keeps running, and migrates on write\n'
  jq -c '.workers.agy' "$cfg_legacy/.handoff.json" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# An id is one token: a list that cannot be stored as ids is refused rather than
# written and puzzled over later.
set +e
(cd "$cfg_multi" && "$HANDOFF" config set workers.agy.models "ok, two words" \
  >"$cfg_multi/bad.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF 'not a model id' "$cfg_multi/bad.txt"; then
  printf 'ok   %s\n' "config refuses a model id that is not one token"
  PASS=$((PASS + 1))
else
  printf 'FAIL config refuses a model id that is not one token: exit %s\n' "$rc"
  sed 's/^/    /' "$cfg_multi/bad.txt"
  FAIL=$((FAIL + 1))
fi

# Every configured model is priced, not only the one a run would pick: the table
# is what tells you which id still has no number.
(cd "$cfg_multi" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config --user set \
  prices.alpha.in 1 >/dev/null 2>&1)
multi_prices="$(cd "$cfg_multi" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" prices --json 2>/dev/null)"
if jq -e '([.models[] | select(.model == "alpha")][0].priced == true)
    and ([.models[] | select(.model == "mistral-large")][0].priced == false)
    and ([.models[] | select(.model == "beta/gamma:1")][0].priced == false)' \
  <<<"$multi_prices" >/dev/null 2>&1; then
  printf 'ok   %s\n' "prices covers every model a worker is configured with"
  PASS=$((PASS + 1))
else
  printf 'FAIL prices covers every model a worker is configured with\n'
  jq -c '[.models[].model]' <<<"$multi_prices" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# status carries the default model and the set, so the interface can offer a
# switch without a second read of the config.
if (cd "$cfg_multi" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json) |
  jq -e '.workers[] | select(.name == "agy")
    | .default_model == "beta/gamma:1"
      and .models == ["alpha", "beta/gamma:1", "mistral-large"]' >/dev/null 2>&1; then
  printf 'ok   %s\n' "status carries the default model and the configured set"
  PASS=$((PASS + 1))
else
  printf 'FAIL status carries the default model and the configured set\n'
  (cd "$cfg_multi" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json) |
    jq -c '.workers[] | select(.name == "agy") | {default_model, models}' | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# doctor says what it cannot check: the old key name, and a default outside the
# configured list (a CLI may accept ids it will not list, so it warns).
cfg_doc="$(new_repo)"
set_config "$cfg_doc" '.workers.agy = {"model": "old-id", "models": ["a", "b"], "default": "c"}'
doc_out="$(cd "$cfg_doc" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor 2>&1)"
if grep -qF 'is the old name for the default model' <<<"$doc_out" &&
  grep -qF 'not in its .models list' <<<"$doc_out"; then
  printf 'ok   %s\n' "doctor names the old model key and a default outside the list"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor names the old model key and a default outside the list\n'
  sed 's/^/    /' <<<"$doc_out" | grep -E 'model|✗' | head -5
  FAIL=$((FAIL + 1))
fi

set_config "$cfg_doc" '.workers.agy.models = "not-a-list"'
set +e
(cd "$cfg_doc" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor >"$cfg_doc/badlist.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 1 ]] && grep -qF 'must be a list of model ids' "$cfg_doc/badlist.txt"; then
  printf 'ok   %s\n' "doctor fails a model set that is not a list"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor fails a model set that is not a list: exit %s\n' "$rc"
  grep -E 'model' "$cfg_doc/badlist.txt" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A write must not change the file's permissions: the temp file is copied over
# it, not moved onto it.
chmod 640 "$cfg_dir/.handoff.json"
(cd "$cfg_dir" && "$HANDOFF" config disable vibe >/dev/null 2>&1)
mode="$(stat -c '%a' "$cfg_dir/.handoff.json")"
enabled="$(cd "$cfg_dir" && "$HANDOFF" status --json | jq -r '.workers[] | select(.name=="vibe") | .enabled')"
if [[ "$mode" == "640" ]] && [[ "$enabled" == "false" ]] &&
  jq -e . "$cfg_dir/.handoff.json" >/dev/null; then
  printf 'ok   %s\n' "config disable keeps the mode and stays valid json"
  PASS=$((PASS + 1))
else
  printf 'FAIL config disable keeps the mode and stays valid json: mode=%s enabled=%s\n' "$mode" "$enabled"
  FAIL=$((FAIL + 1))
fi

# A disabled worker is refused, so the toggle is real rather than decoration.
brief="$(write_brief 'test -f hello.txt')"
set +e
(cd "$cfg_dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$cfg_dir/nope.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF "disabled" "$cfg_dir/nope.txt"; then
  printf 'ok   %s\n' "a disabled worker is refused"
  PASS=$((PASS + 1))
else
  printf 'FAIL a disabled worker is refused: exit %s\n' "$rc"
  sed 's/^/    /' "$cfg_dir/nope.txt"
  FAIL=$((FAIL + 1))
fi

(cd "$cfg_dir" && "$HANDOFF" config enable vibe >/dev/null 2>&1)
set +e
(cd "$cfg_dir" && "$HANDOFF" config set no.such.key 1 >"$cfg_dir/k.txt" 2>&1)
rc=$?
set -e
unknown_rc=$rc
set +e
(cd "$cfg_dir" && "$HANDOFF" config add-worker nosuchworker >"$cfg_dir/n.txt" 2>&1)
rc2=$?
set -e
set +e
(cd "$cfg_dir" && "$HANDOFF" config set timeouts.worker soon >"$cfg_dir/t.txt" 2>&1)
rc3=$?
set -e
if [[ "$unknown_rc" -eq 3 && "$rc2" -eq 3 && "$rc3" -eq 3 ]] &&
  grep -qF "unknown key" "$cfg_dir/k.txt" &&
  grep -qF "no adapter for nosuchworker" "$cfg_dir/n.txt" &&
  grep -qF "needs a number" "$cfg_dir/t.txt"; then
  printf 'ok   %s\n' "config refuses an unknown key, worker and non-number"
  PASS=$((PASS + 1))
else
  printf 'FAIL config refuses an unknown key, worker and non-number: %s %s %s\n' "$unknown_rc" "$rc2" "$rc3"
  FAIL=$((FAIL + 1))
fi

(cd "$cfg_dir" && "$HANDOFF" config remove-worker vibe >/dev/null 2>&1)
if jq -e '.workers | has("vibe") | not' "$cfg_dir/.handoff.json" >/dev/null; then
  printf 'ok   %s\n' "config removes a worker from the config"
  PASS=$((PASS + 1))
else
  printf 'FAIL config removes a worker from the config\n'
  sed 's/^/    /' "$cfg_dir/.handoff.json"
  FAIL=$((FAIL + 1))
fi

set +e
bare="$(mktemp -d)"
TMPDIRS+=("$bare")
git -C "$bare" init -q
(cd "$bare" && "$HANDOFF" config >"$bare/c.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF "run handoff init first" "$bare/c.txt"; then
  printf 'ok   %s\n' "config without a file points at init"
  PASS=$((PASS + 1))
else
  printf 'FAIL config without a file points at init: exit %s\n' "$rc"
  sed 's/^/    /' "$bare/c.txt"
  FAIL=$((FAIL + 1))
fi

# Every view renders without a terminal, which is how a TUI stays testable.
bad=""
for view in overview workers history run benchmarks planned; do
  out="$(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump "$view" 2>&1)" || bad+=" $view"
  [[ -n "$out" ]] || bad+=" $view(empty)"
done
if [[ -z "$bad" ]]; then
  printf 'ok   %s\n' "tui dump every view"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui dump every view:%s\n' "$bad"
  FAIL=$((FAIL + 1))
fi

# The overview is the landing screen: system, workers and usage in one place,
# because those are the three things a first look is for.
out="$(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump overview 2>&1)"
if grep -qF "SYSTEM" <<<"$out" && grep -qF "WORKERS" <<<"$out" &&
  grep -qF "USAGE" <<<"$out" && grep -qF "config" <<<"$out" &&
  grep -qF "doctor" <<<"$out" && grep -qF "agy" <<<"$out"; then
  printf 'ok   %s\n' "tui overview holds system, workers and usage"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui overview holds system, workers and usage\n'
  printf '%s\n' "$out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A narrow terminal clips to its own width instead of overflowing, and a wide one
# spends the space: the layout is measured, not assumed.
out="$(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump workers --width 40 2>&1)"
wide="$(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump workers --width 120 2>&1)"
widest="$(printf '%s\n' "$wide" | awk '{ if (length > n) n = length } END { print n + 0 }')"
if [[ -n "$out" ]] && awk 'length > 40 {bad=1} END {exit bad}' <<<"$out" &&
  grep -q "…" <<<"$out" && [[ "$widest" -gt 90 ]]; then
  printf 'ok   %s\n' "tui layout follows the terminal width"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui layout follows the terminal width (widest wide line: %s)\n' "$widest"
  printf '%s\n' "$out" | awk 'length > 40 {print "    long: " $0}'
  FAIL=$((FAIL + 1))
fi

# A console that cannot draw the box gets the plain version, and LANG=C must
# never turn a frame into a traceback.
out="$(cd "$dir" && PATH="$FAKE_BIN:$PATH" HANDOFF_ASCII=1 LC_ALL=C LANG=C \
  "$HANDOFF" tui --dump overview 2>&1)"
if grep -q -- "---" <<<"$out" && ! grep -q "─" <<<"$out"; then
  printf 'ok   %s\n' "tui falls back to ascii on request"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui falls back to ascii on request\n'
  printf '%s\n' "$out" | head -5 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Piped output is not a terminal: refuse instead of drawing escape codes.
set +e
(cd "$dir" && "$HANDOFF" tui >"$dir/tui.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 2 ]] && grep -qF "needs a terminal" "$dir/tui.txt"; then
  printf 'ok   %s\n' "tui refuses without a terminal"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui refuses without a terminal: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/tui.txt"
  FAIL=$((FAIL + 1))
fi

# --- the Run view: the only TUI action ---------------------------------------
# `--plan` must be the core's own --dry-run --json, and asking for a plan must
# spend nothing: no worktree, no usage row.
run_dir="$(new_repo)"
run_brief="$(write_brief 'test -f hello.txt')"
mkdir -p "$run_dir/.handoff"
cp "$run_brief" "$run_dir/.handoff/task.md"
out="$(cd "$run_dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --plan .handoff/task.md 2>&1)"
if grep -qF "worker        agy (fake)" <<<"$out" &&
  grep -qF "acceptance    test -f hello.txt" <<<"$out" &&
  grep -qF "handoff/" <<<"$out" &&
  [[ ! -d "$run_dir/.handoff/worktrees" && ! -f "$run_dir/.handoff/usage.csv" ]]; then
  printf 'ok   %s\n' "tui plan resolves and spends nothing"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui plan resolves and spends nothing\n'
  printf '%s\n' "$out" | sed 's/^/    /'
  ls "$run_dir/.handoff" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

set +e
(cd "$run_dir" && "$HANDOFF" tui --plan "$run_dir/nope.md" >"$run_dir/plan.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 2 ]] && grep -qF "no such brief" "$run_dir/plan.txt"; then
  printf 'ok   %s\n' "tui plan refuses a missing brief"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui plan refuses a missing brief: exit %s\n' "$rc"
  sed 's/^/    /' "$run_dir/plan.txt"
  FAIL=$((FAIL + 1))
fi

# The view has to find the briefs the repo already keeps in .handoff/.
out="$(cd "$run_dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump run 2>&1)"
if grep -qF ".handoff/task.md" <<<"$out" && grep -qF "confirm" <<<"$out"; then
  printf 'ok   %s\n' "tui run view lists briefs"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui run view lists briefs\n'
  printf '%s\n' "$out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The interactive path needs a terminal, so drive it through one. This is how the
# addnwstr() bottom-right crash was found: --dump never touches curses.
# --- quota -------------------------------------------------------------------
# Every reading here comes from a file the CLI would have written, or from a fake
# `curl` on PATH. No test touches the network, a real credential or a real quota.

# A PATH directory whose `curl` answers with $FAKE_CURL_BODY and counts calls,
# so the probe mapping and the cache can be tested without a provider.
quota_curl_bin() {
  local dir
  dir="$(mktemp -d)"
  TMPDIRS+=("$dir")
  cat >"$dir/curl" <<'SH'
#!/usr/bin/env bash
if [[ -n "${FAKE_CURL_LOG:-}" ]]; then printf 'call\n' >>"$FAKE_CURL_LOG"; fi
cat "${FAKE_CURL_BODY:?}"
printf '\n%s\n' "${FAKE_CURL_CODE:-200}"
SH
  chmod +x "$dir/curl"
  printf '%s\n' "$dir"
}

# One codex rollout carrying the provider's own rate-limit snapshot: the exact
# fields codex-cli 0.172.0 writes (used_percent, window_minutes, resets_at).
quota_codex_home() {
  local home day
  home="$(mktemp -d)"
  TMPDIRS+=("$home")
  mkdir -p "$home/sessions/2026/12/03"
  cat >"$home/sessions/2026/12/03/rollout-2026-12-03T10-00-00-test.jsonl" <<'JSON'
{"timestamp":"2026-12-03T10:00:00.000Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":37.0,"window_minutes":300,"resets_at":1796310000},"secondary":{"used_percent":88.0,"window_minutes":10080,"resets_at":1796700000}}}}
JSON
  printf '%s\n' "$home"
}

dir="$(new_repo)"
codex_home="$(quota_codex_home)"
qcache="$dir/qcache"

# An offline reading: the 5-hour and weekly windows, from codex's own file.
qjson="$(cd "$dir" && XDG_CACHE_HOME="$qcache" CODEX_HOME="$codex_home" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" quota --json --refresh 2>&1)"
if jq -e '
    (.workers | length) > 0
    and (.workers | map(.name) | index("codex"))
    and (.workers[] | select(.name == "codex")
         | .available and .source == "codex rollout"
           and (.windows | map(.label) | index("5h"))
           and (.windows | map(.label) | index("weekly"))
           and (.windows[] | select(.label == "5h") | .remaining_percentage == 63)
           and (.windows[] | select(.label == "weekly") | .remaining_percentage == 12)
           and (.windows[] | select(.label == "5h") | .resets_at | test("Z$")))
    and (.workers[] | select(.name == "agy") | .available == false and (.reason | length) > 0)' \
  <<<"$qjson" >/dev/null 2>&1; then
  printf 'ok   %s\n' "quota reads codex's own rate limits"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota reads codex'"'"'s own rate limits\n'
  jq -c '.workers[] | {name, available, source, windows}' <<<"$qjson" 2>/dev/null | sed 's/^/    /' ||
    printf '%s\n' "$qjson" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The pace: what this reading projects to at the reset. The arithmetic is the
# point, so the fixture is built from the clock. 20% used with four fifths of a
# 5h window gone projects to 25%, and the reading was taken ten minutes ago, so a
# projection that measured its elapsed time at "now" would come out lower.
quota_pace_home() { # <primary resets in> <secondary resets in>
  local home now
  home="$(mktemp -d)"
  TMPDIRS+=("$home")
  now="$(date -u +%s)"
  mkdir -p "$home/sessions/2026/12/04"
  cat >"$home/sessions/2026/12/04/rollout-2026-12-04T10-00-00-pace.jsonl" <<JSON
{"timestamp":"$(date -u -d "@$((now - 600))" +%Y-%m-%dT%H:%M:%S.000Z)","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":20.0,"window_minutes":300,"resets_at":$((now + $1))},"secondary":{"used_percent":20.0,"window_minutes":10080,"resets_at":$((now + $2))}}}}
JSON
  printf '%s\n' "$home"
}

# primary: one hour left of five, so 4h of 5h elapsed at the reading.
# secondary: 100s of a week elapsed - under 5%, so no rate can be read from it.
pace_home="$(quota_pace_home 3600 604100)"
pacejson="$(cd "$dir" && XDG_CACHE_HOME="$(mktemp -d)" CODEX_HOME="$pace_home" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" quota --json --refresh 2>&1)"
if jq -e '
    (.workers[] | select(.name == "codex")).windows[] | select(.label == "5h")
    | .pace.available and .pace.status == "comfortable"
      # 20% used at 4h of 5h, so 26% projected; a few seconds of slack because
      # the fixture is stamped from the clock and the command runs after it.
      and (.pace.projected_used_pct > 25.9 and .pace.projected_used_pct < 26.3)
      and (.pace.elapsed_s > 13790 and .pace.elapsed_s < 13810)
      and (.pace.elapsed_pct > 76.6 and .pace.elapsed_pct < 77.1)' <<<"$pacejson" >/dev/null 2>&1 &&
  jq -e '
    (.workers[] | select(.name == "codex")).windows[] | select(.label == "weekly")
    | (.pace.available | not) and (.pace.reason | startswith("too early"))' \
    <<<"$pacejson" >/dev/null 2>&1; then
  printf 'ok   %s\n' "quota projects the pace of a reading, and says when it is too early"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota pace projection\n'
  jq -c '.workers[] | select(.name == "codex") | .windows[] | {label, pace}' \
    <<<"$pacejson" 2>/dev/null | sed 's/^/    /' ||
    printf '%s\n' "$pacejson" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A window whose reset has passed and a prepaid balance have no pace to give, and
# each says which of the two it is: a number here would be invented.
rolled_home="$(quota_pace_home -120 604100)"
rolledjson="$(cd "$dir" && XDG_CACHE_HOME="$(mktemp -d)" CODEX_HOME="$rolled_home" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" quota --json --refresh 2>&1)"
if jq -e '
    (.workers[] | select(.name == "codex")).windows[] | select(.label == "5h")
    | (.pace.available | not) and .pace.reason == "this window has rolled over"' \
    <<<"$rolledjson" >/dev/null 2>&1; then
  printf 'ok   %s\n' "quota gives no pace for a window that has rolled over"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota pace on a rolled-over window\n'
  jq -c '.workers[] | select(.name == "codex") | .windows[] | {label, pace}' \
    <<<"$rolledjson" 2>/dev/null | sed 's/^/    /' || printf '%s\n' "$rolledjson" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The table is prose for a human, so the column and the sentence under it are part
# of the interface. Both come from the same JSON, so nothing is computed twice.
pacetext="$(cd "$dir" && XDG_CACHE_HOME="$(mktemp -d)" CODEX_HOME="$pace_home" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" quota --refresh 2>&1)"
if grep -q "PACE" <<<"$pacetext" && grep -qE "26% comfortable" <<<"$pacetext" &&
  grep -qF "a projection, not a forecast" <<<"$pacetext"; then
  printf 'ok   %s\n' "quota text shows the pace column and explains it"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota text pace column\n'
  printf '%s\n' "$pacetext" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The TUI is a view: the number it draws must be the core's, so this asserts the
# same 26% arrives on screen, in its own column, with the legend that decodes it.
pacetsv="$(cd "$dir" && XDG_CACHE_HOME="$(mktemp -d)" CODEX_HOME="$pace_home" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump overview --width 100 2>&1)"
if grep -qE "pace" <<<"$pacetsv" && grep -qE "26%" <<<"$pacetsv" &&
  grep -qF "comfortable" <<<"$pacetsv"; then
  printf 'ok   %s\n' "tui overview shows the pace column"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui overview pace column\n'
  printf '%s\n' "$pacetsv" | sed -n '/QUOTA/,+12p' | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# agy's allowance is reachable through a third-party CLI (antigravity-usage). The
# fake on PATH prints the documented --json shape, so the mapping is tested without
# touching Google, and the percentages are FRACTIONS there: 0.246 is 24.6%.
agbin="$(mktemp -d)"
TMPDIRS+=("$agbin")
cat >"$agbin/antigravity-usage" <<'SH'
#!/usr/bin/env bash
# Assert the invocation the docs give, so a changed argument list fails here
# rather than silently reading nothing in the real world.
[[ "$1" == quota && "$2" == "--json" ]] || {
  echo "unexpected args: $*" >&2
  exit 2
}
cat "${FAKE_AGY_USAGE_JSON:?}"
SH
chmod +x "$agbin/antigravity-usage"
agjson="$(mktemp)"
TMPDIRS+=("$agjson")
cat >"$agjson" <<'JSON'
{"timestamp":"2026-12-03T03:20:00Z","method":"google","email":"me@example.com","planType":"Pro",
 "promptCredits":{"available":3770,"monthly":5000,"usedPercentage":0.246,"remainingPercentage":0.754},
 "models":[{"modelId":"claude-sonnet-4-5","label":"Claude Sonnet 4.5","remainingPercentage":0.62,"isExhausted":false,"resetTime":"2026-12-03T08:10:00Z"},
           {"modelId":"gemini-3-flash","label":"Gemini 3 Flash","remainingPercentage":0.15,"isExhausted":false,"resetTime":"2026-12-03T08:20:00Z"}]}
JSON
agq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" FAKE_AGY_USAGE_JSON="$agjson" \
  HANDOFF_ANTIGRAVITY_USAGE="$agbin/antigravity-usage" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" quota --json --live --worker agy --refresh 2>&1)"
if jq -e '.workers[0] | .available and .source == "antigravity-usage"
    and ([.windows[] | select(.kind == "monthly")] | length) == 1
    and ([.windows[] | select(.label == "plan credits")][0]
         | .used_percentage == 24.6 and .limit == 5000 and .remaining == 3770
           and .unit == "credits" and (.note | test("me@example.com")))
    and ([.windows[] | select(.label == "gemini-3-flash")][0]
         | .used_percentage == 85 and .resets_at == "2026-12-03T08:20:00Z")' \
  <<<"$agq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "agy reads antigravity-usage and converts its fractions"
  PASS=$((PASS + 1))
else
  printf 'FAIL agy reads antigravity-usage and converts its fractions\n'
  jq -c '.workers[0]' <<<"$qjson" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Without the helper it states the command that would fill the gap, rather than
# installing anything or inventing a number.
agq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" \
  HANDOFF_ANTIGRAVITY_USAGE="$agbin/not-installed" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" quota --json --live --worker agy --refresh 2>&1)"
if jq -e '.workers[0] | (.available | not)
    and (.reason | test("npm install -g antigravity-usage"))' <<<"$agq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "agy names the install command when the helper is missing"
  PASS=$((PASS + 1))
else
  printf 'FAIL agy names the install command when the helper is missing\n'
  jq -c '.workers[0]' <<<"$qjson" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# What the helper actually prints on this account's `google` method: no
# promptCredits, no remainingPercentage, only exhaustion and a reset time. The
# helper prints N/A for that state and EXHAUSTED for a spent model, and this
# adapter reads N/A as no usage remaining: 0% left, with the note saying so.
cat >"$agjson" <<'JSON'
{"timestamp":"2026-12-03T04:15:07.510Z","method":"google","email":"me@example.com",
 "models":[{"label":"Gemini 3 Flash","modelId":"gemini-3-flash","isExhausted":false,
            "resetTime":"2026-12-08T13:06:43Z","isAutocompleteOnly":false},
           {"label":"Gemini 3.5 Flash Lite","modelId":"gemini-2.5-flash","isExhausted":false,
            "resetTime":"2026-12-08T13:06:43Z","isAutocompleteOnly":true},
           {"label":"gemini-3.8-flash-tiered","modelId":"gemini-3.8-flash-tiered","isExhausted":false,
            "resetTime":"2026-12-08T13:06:43Z","isAutocompleteOnly":false}]}
JSON
agq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" FAKE_AGY_USAGE_JSON="$agjson" \
  HANDOFF_ANTIGRAVITY_USAGE="$agbin/antigravity-usage" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" quota --json --live --worker agy --refresh 2>&1)"
if jq -e '.workers[0] | .available and (.windows | length) == 1
    and (.windows[0] | .label == "gemini-3-flash" and .used_percentage == 100
         and .remaining_percentage == 0
         and .resets_at == "2026-12-08T13:06:43Z"
         and (.note | test("n/a"))
         # the autocomplete-only model is not one of the three real ones
         and (.note | test("2 model\\(s\\)")))' <<<"$agq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "agy reads n/a as no quota left, at 0% left"
  PASS=$((PASS + 1))
else
  printf 'FAIL agy reads n/a as no quota left, at 0%% left\n'
  jq -c '.workers[0]' <<<"$agq" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# An exhausted model is the one real percentage the helper does publish: it is
# 100% used, and it has to win over a model that still has room.
cat >"$agjson" <<'JSON'
{"timestamp":"2026-12-03T04:15:07.510Z","method":"local","email":"me@example.com",
 "models":[{"modelId":"gemini-3-flash","isExhausted":false,"remainingPercentage":0.62,
            "resetTime":"2026-12-08T13:06:43Z"},
           {"modelId":"gemini-4-hydrogen","isExhausted":true,
            "resetTime":"2026-12-08T13:06:43Z"}]}
JSON
agq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" FAKE_AGY_USAGE_JSON="$agjson" \
  HANDOFF_ANTIGRAVITY_USAGE="$agbin/antigravity-usage" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" quota --json --live --worker agy --refresh 2>&1)"
if jq -e '.workers[0].windows[0] | .label == "gemini-4-hydrogen"
    and .used_percentage == 100 and .remaining_percentage == 0
    and (.note | test("exhausted"))' <<<"$agq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "an exhausted model is the window, at 100%% used"
  PASS=$((PASS + 1))
else
  printf 'FAIL an exhausted model is the window, at 100%% used\n'
  jq -c '.workers[0]' <<<"$agq" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Nothing usable in the answer: one sentence of ours, not jq's error text.
printf '{"timestamp":"2026-12-03T04:15:07.510Z","method":"google","models":[]}\n' >"$agjson"
agq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" FAKE_AGY_USAGE_JSON="$agjson" \
  HANDOFF_ANTIGRAVITY_USAGE="$agbin/antigravity-usage" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" quota --json --live --worker agy --refresh 2>&1)"
if jq -e '.workers[0] | (.available | not)
    and (.reason | test("printed no quota fields"))
    and (.reason | test("jq: error") | not)' <<<"$agq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "an empty answer is our sentence, not jq's"
  PASS=$((PASS + 1))
else
  printf 'FAIL an empty answer is our sentence, not jq (jq error leaked)\n'
  jq -c '.workers[0]' <<<"$agq" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# vibe's plan is readable through Mistral's own billing endpoint, with the key
# Vibe already uses. Its usage_percentage is a PERCENTAGE (4.586 = 4.59%), it is
# read from $VIBE_HOME/.env in dotenv form when the variable is not exported, and
# an unspent pay-as-you-go budget does not get a line of its own.
vhome="$(mktemp -d)"
TMPDIRS+=("$vhome")
printf 'export MISTRAL_API_KEY="fake-mistral-key-not-a-secret"\r\n' >"$vhome/.env"
vbody="$(mktemp)"
TMPDIRS+=("$vbody")
cat >"$vbody" <<'JSON'
{"vibe_budget":{"usage_percentage":4.586339888,"initial_budget":150.0,"currency":"USD","reset_at":"2027-01-01T00:00:00Z","payg_enabled":false},
 "api_budget":{"usage_percentage":0.0,"initial_budget":15.0,"currency":"USD","reset_at":"2027-01-01T00:00:00Z","payg_enabled":false},
 "usage_percentage":0.0,"initial_budget":15.0,"currency":"USD","reset_at":"2027-01-01T00:00:00Z"}
JSON
vbin="$(quota_curl_bin)"
vq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" VIBE_HOME="$vhome" FAKE_CURL_BODY="$vbody" \
  PATH="$vbin:$PATH" env -u MISTRAL_API_KEY \
  "$HANDOFF" quota --json --live --worker vibe --refresh 2>&1)"
if jq -e '.workers[0] | .available and .source == "api.mistral.ai/v1/billing/budget"
    and (.windows | length) == 1
    and (.windows[0] | .label == "vibe budget" and .kind == "monthly"
         and .used_percentage == 4.59 and .remaining_percentage == 95.41
         and .limit == 150 and .unit == "usd"
         # used and remaining must be the same dollars twice, not two guesses:
         # they add up to the limit, and used matches the percentage it came
         # from (the raw one, which is why this is a margin and not equality).
         and ((.used + .remaining - .limit) | fabs) < 0.001
         and ((.used - (.used_percentage * .limit / 100)) | fabs) < 0.011
         and .resets_at == "2027-01-01T00:00:00Z"
         and (.note | test("USD")))' <<<"$vq" >/dev/null 2>&1 &&
  ! grep -q "fake-mistral-key-not-a-secret" <<<"$vq"; then
  printf 'ok   %s\n' "vibe reads the mistral billing budget and never echoes the key"
  PASS=$((PASS + 1))
else
  printf 'FAIL vibe reads the mistral billing budget and never echoes the key\n'
  jq -c '.workers[0]' <<<"$vq" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A pay-as-you-go budget that has been spent does get one, as a second monthly
# window: that is the "pure api calls" case, kept apart from the subscription.
vbody2="$(mktemp)"
TMPDIRS+=("$vbody2")
cat >"$vbody2" <<'JSON'
{"vibe_budget":{"usage_percentage":10.0,"initial_budget":150.0,"currency":"USD","reset_at":"2027-01-01T00:00:00Z"},
 "api_budget":{"usage_percentage":40.0,"initial_budget":15.0,"currency":"USD","reset_at":"2027-01-01T00:00:00Z"}}
JSON
vq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" VIBE_HOME="$vhome" FAKE_CURL_BODY="$vbody2" \
  PATH="$vbin:$PATH" env -u MISTRAL_API_KEY \
  "$HANDOFF" quota --json --live --worker vibe --refresh 2>&1)"
if jq -e '.workers[0].windows | length == 2
    and ([.[] | select(.label == "api budget")][0]
         | .used == 6 and .remaining == 9 and .unit == "usd"
           and .used_percentage == 40)' <<<"$vq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a spent payg budget is its own window, apart from the plan"
  PASS=$((PASS + 1))
else
  printf 'FAIL a spent payg budget is its own window, apart from the plan\n'
  jq -c '.workers[0]' <<<"$vq" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# No key anywhere: a gap that says which variable to set, and no request made.
vempty="$(mktemp -d)"
TMPDIRS+=("$vempty")
vq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" VIBE_HOME="$vempty" PATH="$FAKE_BIN:$PATH" \
  env -u MISTRAL_API_KEY "$HANDOFF" quota --json --live --worker vibe --refresh 2>&1)"
if jq -e '.workers[0] | (.available | not) and (.reason | test("MISTRAL_API_KEY"))' \
  <<<"$vq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "vibe without a key names MISTRAL_API_KEY instead of guessing"
  PASS=$((PASS + 1))
else
  printf 'FAIL vibe without a key names MISTRAL_API_KEY instead of guessing\n'
  jq -c '.workers[0]' <<<"$vq" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A worker with no source says so; it never gets an invented zero.
if jq -e '.workers[] | select(.name == "vibe") | .available == false
    and (.reason | test("MISTRAL_API_KEY"))' <<<"$qjson" >/dev/null 2>&1; then
  printf 'ok   %s\n' "quota states a gap instead of a zero"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota states a gap instead of a zero\n'
  jq -c '.workers[] | select(.name == "vibe")' <<<"$qjson" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The reading is cached: a second call inside the ttl must not redo the work, and
# --refresh must. The probe counter is the proof.
cfg_home="$(mktemp -d)"
TMPDIRS+=("$cfg_home")
mkdir -p "$cfg_home/projects/x"
printf '{"claudeAiOauth":{"accessToken":"fake-token-not-a-secret","expiresAt":99999999999999}}\n' \
  >"$cfg_home/.credentials.json"
cbody="$(mktemp)"
TMPDIRS+=("$cbody")
cat >"$cbody" <<'JSON'
{"five_hour":{"utilization":12.0,"utilization_precise":12.5,"resets_at":"2026-12-04T18:00:00+00:00"},
 "seven_day":{"utilization":90.0,"utilization_precise":90.6,"resets_at":"2026-12-05T18:00:00+00:00"},
 "extra_usage":{"is_enabled":true,"monthly_limit":20.0,"used_credits":5.5,"utilization":27.5,"currency":"usd"}}
JSON
clog="$(mktemp)"
TMPDIRS+=("$clog")
qbin="$(quota_curl_bin)"
# Its own cache: a gap another test just cached lives for 15s, and a reused gap
# would answer here without probing - which is what this case measures.
qcache_probe="$(mktemp -d)"
TMPDIRS+=("$qcache_probe")
probe() {
  (cd "$dir" && XDG_CACHE_HOME="$qcache_probe" CLAUDE_CONFIG_DIR="$cfg_home" \
    FAKE_CURL_BODY="$cbody" FAKE_CURL_LOG="$clog" PATH="$qbin:$PATH" \
    "$HANDOFF" quota --json "$@" 2>&1)
}
qjson="$(probe --live --worker claude)"
probe --live --worker claude >/dev/null 2>&1
calls_before="$(wc -l <"$clog")"
probe --live --worker claude --refresh >/dev/null 2>&1
calls_after="$(wc -l <"$clog")"
if jq -e '
    .mode == "live"
    and (.workers | length) == 1
    and (.workers[0] | .name == "claude" and .available and .source == "api.anthropic.com/api/oauth/usage")
    and (.workers[0].windows | length) == 3
    and (.workers[0].windows[] | select(.label == "5h") | .remaining_percentage == 87.5)
    and (.workers[0].windows[] | select(.label == "weekly") | .remaining_percentage == 9.4)
    and (.workers[0].windows[] | select(.label == "monthly") | .unit == "usd" and .limit == 20 and .used == 5.5)' \
  <<<"$qjson" >/dev/null 2>&1 &&
  [[ "$calls_before" -eq 1 && "$calls_after" -eq 2 ]] &&
  ! grep -q "fake-token-not-a-secret" <<<"$qjson"; then
  printf 'ok   %s\n' "quota probe maps the claude windows and caches them ($calls_before/$calls_after calls)"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota probe maps the claude windows and caches them (calls %s then %s)\n' \
    "$calls_before" "$calls_after"
  jq -c '.workers[0] // .' <<<"$qjson" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A probe failure is reported as one, and the on-disk reading is not hidden.
cbody_bad="$(mktemp)"
TMPDIRS+=("$cbody_bad")
printf '{"error":"unauthorized"}\n' >"$cbody_bad"
qjson="$( (cd "$dir" && XDG_CACHE_HOME="$qcache" CLAUDE_CONFIG_DIR="$cfg_home" \
  FAKE_CURL_BODY="$cbody_bad" FAKE_CURL_CODE=401 PATH="$qbin:$PATH" \
  "$HANDOFF" quota --json --live --refresh --worker claude 2>&1) )"
if jq -e '.workers[0].available == false and (.workers[0].reason | test("401|not a quota"))' \
  <<<"$qjson" >/dev/null 2>&1; then
  printf 'ok   %s\n' "quota reports a failed probe instead of guessing"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota reports a failed probe instead of guessing\n'
  jq -c '.workers[0] // .' <<<"$qjson" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A throttled probe backs off instead of retrying on the next repaint: a 429 is
# the provider asking for quiet, and a TUI disarm-and-redraw must not hammer it.
cbad2="$(mktemp)"
TMPDIRS+=("$cbad2")
printf '{"error":"rate limited"}\n' >"$cbad2"
qcache2="$(mktemp -d)"
TMPDIRS+=("$qcache2")
: >"$clog"
(cd "$dir" && XDG_CACHE_HOME="$qcache2" CLAUDE_CONFIG_DIR="$cfg_home" \
  FAKE_CURL_BODY="$cbad2" FAKE_CURL_CODE=429 FAKE_CURL_LOG="$clog" PATH="$qbin:$PATH" \
  "$HANDOFF" quota --json --live --refresh --worker claude >/dev/null 2>&1) || true
n1="$(wc -l <"$clog")"
(cd "$dir" && XDG_CACHE_HOME="$qcache2" CLAUDE_CONFIG_DIR="$cfg_home" \
  FAKE_CURL_BODY="$cbad2" FAKE_CURL_CODE=429 FAKE_CURL_LOG="$clog" PATH="$qbin:$PATH" \
  "$HANDOFF" quota --json --live --worker claude >/dev/null 2>&1) || true
n2="$(wc -l <"$clog")"
if [[ "$n1" -eq 1 && "$n2" -eq 1 ]] &&
  jq -e '.workers.claude.cache_ttl_s == 300' "$qcache2/handoff/quota.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a throttled probe backs off for five minutes"
  PASS=$((PASS + 1))
else
  printf 'FAIL a throttled probe backs off for five minutes (requests %s then %s)\n' "$n1" "$n2"
  jq -c '.workers.claude | {reason, cache_ttl_s}' "$qcache2/handoff/quota.json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# status carries the same object, because the TUI reads nothing else.
if (cd "$dir" && XDG_CACHE_HOME="$qcache" CODEX_HOME="$codex_home" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" status --json 2>/dev/null |
  jq -e '.quota.workers | map(.name) | index("codex")' >/dev/null 2>&1); then
  printf 'ok   %s\n' "status carries the quota object"
  PASS=$((PASS + 1))
else
  printf 'FAIL status carries the quota object\n'
  FAIL=$((FAIL + 1))
fi

# Outside a repo the cache moves to the user cache dir, and the command still works.
bare="$(mktemp -d)"
TMPDIRS+=("$bare")
if (cd "$bare" && XDG_CACHE_HOME="$bare/cache" "$HANDOFF" quota --json 2>/dev/null |
  jq -e '(.workers | length) > 0' >/dev/null 2>&1) &&
  [[ -f "$bare/cache/handoff/quota.json" ]]; then
  printf 'ok   %s\n' "quota works outside a repo"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota works outside a repo\n'
  FAIL=$((FAIL + 1))
fi

# The bar reaches the screen: a bar with blocks, the percentage, and the reset.
out="$(cd "$dir" && XDG_CACHE_HOME="$qcache" CODEX_HOME="$codex_home" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" quota --refresh 2>&1)"
if grep -qE "#{6}" <<<"$out" && grep -qF "63% left" <<<"$out" &&
  grep -qF "resets in" <<<"$out" && grep -qF "no quota source" <<<"$out"; then
  printf 'ok   %s\n' "quota prints a bar, a percentage and a reset"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota prints a bar, a percentage and a reset\n'
  printf '%s\n' "$out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The TUI draws the same numbers, and falls back to ASCII when told to.
out="$(cd "$dir" && HANDOFF_ASCII=1 XDG_CACHE_HOME="$qcache" CODEX_HOME="$codex_home" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump overview 2>&1)"
if grep -qF "QUOTA" <<<"$out" && grep -qE "#{6}" <<<"$out" &&
  grep -qF "63%" <<<"$out" && grep -qF "weekly" <<<"$out"; then
  printf 'ok   %s\n' "tui overview draws the quota bars"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui overview draws the quota bars\n'
  printf '%s\n' "$out" | sed -n '/QUOTA/,/USAGE/p' | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The Workers panel explains the selected worker's allowance. A dump can only
# show the first worker (agy, which publishes nothing), so this proves the gap
# wording; the full reading is exercised directly below.
out="$(cd "$dir" && XDG_CACHE_HOME="$qcache" CODEX_HOME="$codex_home" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" tui --dump workers 2>&1)"
if grep -qF "QUOTA" <<<"$out" && grep -qF "nothing published" <<<"$out" &&
  grep -qF "agy shows quota only in its own" <<<"$out"; then
  printf 'ok   %s\n' "tui workers panel names the gap"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui workers panel names the gap\n'
  printf '%s\n' "$out" | sed -n '/QUOTA/,$p' | head -12 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The panel's bar, percentage and source, called directly: this is the one place
# a reading with numbers can be rendered without a terminal or a live worker.
panel="$(python3 - "$ROOT/bin/handoff-tui" <<'PY'
import importlib.util
import sys
import time
from importlib.machinery import SourceFileLoader

sys.dont_write_bytecode = True  # no bin/__pycache__ in the repository

# SourceFileLoader, not spec_from_file_location: the file has no .py suffix.
loader = SourceFileLoader("tui", sys.argv[1])
tui = importlib.util.module_from_spec(importlib.util.spec_from_loader("tui", loader))
loader.exec_module(tui)
quota = {"mode": "live", "workers": [{
    "name": "codex", "source": "codex rollout", "available": True,
    "observed_epoch": time.time(), "stale": False,
    "windows": [{"label": "5h", "used_percentage": 37.0,
                 "remaining_percentage": 63.0, "resets_at": None}]}]}
print("\n".join(tui.strip_marks(tui.worker_quota("codex", quota, 100))))
PY
)"
if grep -qF "codex rollout" <<<"$panel" && grep -qF "63% left" <<<"$panel" &&
  grep -qF "5h" <<<"$panel" && grep -qF "live" <<<"$panel"; then
  printf 'ok   %s\n' "workers panel renders a reading with its source"
  PASS=$((PASS + 1))
else
  printf 'FAIL workers panel renders a reading with its source\n'
  printf '%s\n' "$panel" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A worker name with no adapter is a usage error, not an empty table.
set +e
(cd "$dir" && "$HANDOFF" quota --worker nosuch >"$dir/qn.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF "no adapter for nosuch" "$dir/qn.txt"; then
  printf 'ok   %s\n' "quota refuses an unknown worker"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota refuses an unknown worker: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/qn.txt"
  FAIL=$((FAIL + 1))
fi

# The setting is per machine: an environment variable beats a repo's override,
# and a repo override beats the user file. Each layer is checked without a probe.
mkdir -p "$XDG_CONFIG_HOME/handoff"
printf '{"quota":{"mode":"local","ttl":30}}\n' >"$XDG_CONFIG_HOME/handoff/config.json"
if [[ "$(cd "$dir" && "$HANDOFF" quota --json | jq -r .mode)" == "local" ]] &&
  [[ "$(cd "$dir" && "$HANDOFF" quota --json | jq -r .ttl)" == "30" ]] &&
  [[ "$(cd "$dir" && HANDOFF_QUOTA_MODE=live "$HANDOFF" quota --json | jq -r .mode)" == "live" ]]; then
  printf 'ok   %s\n' "quota settings are machine-wide and env overrides them"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota settings are machine-wide and env overrides them\n'
  FAIL=$((FAIL + 1))
fi

# A repo may override the machine, deliberately (a shared repo that must not
# probe), and only with the key it already supports.
(cd "$dir" && "$HANDOFF" config set quota.mode local >/dev/null 2>&1)
if [[ "$(cd "$dir" && HANDOFF_QUOTA_MODE=live "$HANDOFF" quota --json | jq -r .mode)" == "live" ]] &&
  [[ "$(cd "$dir" && "$HANDOFF" quota --json | jq -r .mode)" == "local" ]]; then
  printf 'ok   %s\n' "a repo can override the machine setting"
  PASS=$((PASS + 1))
else
  printf 'FAIL a repo can override the machine setting\n'
  FAIL=$((FAIL + 1))
fi
rm -f "$XDG_CONFIG_HOME/handoff/config.json"

# `config --user` writes the machine file without needing a repository, and
# refuses a key that belongs to a repo.
set +e
(cd "$TEST_HOME" && "$HANDOFF" config --user set quota.mode live >"$TEST_HOME/u1.txt" 2>&1)
rc_user=$?
(cd "$TEST_HOME" && "$HANDOFF" config --user set branch_prefix wip/ >"$TEST_HOME/u2.txt" 2>&1)
rc_bad=$?
set -e
if [[ "$rc_user" -eq 0 && "$rc_bad" -eq 3 ]] &&
  jq -e '.quota.mode == "live"' "$XDG_CONFIG_HOME/handoff/config.json" >/dev/null 2>&1 &&
  grep -qF "describes one repo" "$TEST_HOME/u2.txt"; then
  printf 'ok   %s\n' "config --user writes the machine-wide file and refuses a repo key"
  PASS=$((PASS + 1))
else
  printf 'FAIL config --user writes the machine-wide quota file: %s %s\n' "$rc_user" "$rc_bad"
  sed 's/^/    /' "$TEST_HOME/u1.txt" "$TEST_HOME/u2.txt"
  FAIL=$((FAIL + 1))
fi
rm -f "$XDG_CONFIG_HOME/handoff/config.json"

# An unknown key is refused rather than written, like every other config key.
set +e
(cd "$dir" && "$HANDOFF" config set quota.mode sideways >"$dir/q.txt" 2>&1)
rc=$?
set -e
(cd "$dir" && "$HANDOFF" config set quota.mode live >/dev/null 2>&1)
(cd "$dir" && "$HANDOFF" config set quota.ttl 90 >/dev/null 2>&1)
if [[ "$rc" -eq 3 ]] && grep -qF "quota.mode takes local or live" "$dir/q.txt" &&
  jq -e '.quota.mode == "live" and .quota.ttl == 90' "$dir/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "config writes quota.mode and quota.ttl"
  PASS=$((PASS + 1))
else
  printf 'FAIL config writes quota.mode and quota.ttl: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/q.txt" "$dir/.handoff.json"
  FAIL=$((FAIL + 1))
fi

# --- credits -----------------------------------------------------------------
# A subscription has no meter to query, so this is the one place where a number
# may come from the user. It lives in the machine file, is dated when entered, and
# falls back to the machine ledger of what handoff itself spent.

cdir="$(new_repo)"
cmcfg="$(mktemp -d)"
TMPDIRS+=("$cmcfg")
mkdir -p "$cmcfg/handoff"
cstate="$(mktemp -d)"
TMPDIRS+=("$cstate")

set +e
(cd "$cdir" && XDG_CONFIG_HOME="$cmcfg" "$HANDOFF" config set credits.mistral.monthly_usd 150 \
  >"$cdir/cr1.txt" 2>&1)
rc_repo=$?
set -e
(cd "$TEST_HOME" && XDG_CONFIG_HOME="$cmcfg" "$HANDOFF" config --user set \
  credits.mistral.monthly_usd 150 >/dev/null 2>&1)
(cd "$TEST_HOME" && XDG_CONFIG_HOME="$cmcfg" "$HANDOFF" config --user set \
  credits.mistral.used_usd 7 >/dev/null 2>&1)
(cd "$TEST_HOME" && XDG_CONFIG_HOME="$cmcfg" "$HANDOFF" config --user set \
  credits.mistral.reset_day 1 >/dev/null 2>&1)
if [[ "$rc_repo" -eq 3 ]] && grep -qF "describes your account" "$cdir/cr1.txt" &&
  jq -e '.credits.mistral.monthly_usd == 150 and .credits.mistral.used_usd == 7
    and (.credits.mistral.used_at | length) > 0 and .credits.mistral.reset_day == 1' \
    "$cmcfg/handoff/config.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "credits live on the machine, not in a repo"
  PASS=$((PASS + 1))
else
  printf 'FAIL credits live on the machine, not in a repo: exit %s\n' "$rc_repo"
  sed 's/^/    /' "$cdir/cr1.txt" "$cmcfg/handoff/config.json"
  FAIL=$((FAIL + 1))
fi

# A typed figure becomes a monthly window: the percentage, what is left, and when
# the cycle turns over.
cj="$(cd "$cdir" && XDG_CONFIG_HOME="$cmcfg" XDG_STATE_HOME="$cstate" \
  "$HANDOFF" quota --json 2>&1)"
if jq -e '[.workers[] | select(.name == "vibe") | .windows[]
      | select(.kind == "monthly")] | length == 1' <<<"$cj" >/dev/null 2>&1 &&
  jq -e '.workers[] | select(.name == "vibe") | .windows[]
    | select(.kind == "monthly")
    | .used == 7 and .limit == 150 and .remaining == 143
      and .unit == "usd" and .manual
      and (.remaining_percentage - 95.33 | fabs) < 0.02
      and (.resets_at | test("-01T00:00:00Z$"))
      and (.note | test("you entered this"))' <<<"$cj" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a typed figure becomes a monthly window"
  PASS=$((PASS + 1))
else
  printf 'FAIL a typed figure becomes a monthly window\n'
  jq -c '.workers[] | select(.name == "vibe")' <<<"$cj" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Without a typed figure the machine ledger is summed instead, and it says so.
ledger="$cstate/handoff/spend.csv"
mkdir -p "$(dirname "$ledger")"
printf 'timestamp,repo,worker,provider,model,cost_usd,total_tokens,acceptance\n' >"$ledger"
printf '%s,%s,vibe,mistral,default,3.5,1000,PASS\n' \
  "$(date -u +%Y-%m-01T00:00:01Z)" >>"$ledger"
jq 'del(.credits.mistral.used_usd, .credits.mistral.used_at)' \
  "$cmcfg/handoff/config.json" >"$cmcfg/c.tmp" && mv "$cmcfg/c.tmp" "$cmcfg/handoff/config.json"
cj="$(cd "$cdir" && XDG_CONFIG_HOME="$cmcfg" XDG_STATE_HOME="$cstate" \
  "$HANDOFF" quota --json 2>&1)"
if jq -e '.workers[] | select(.name == "vibe") | .windows[]
    | select(.kind == "monthly")
    | .used == 3.5 and .limit == 150 and (.manual | not)
      and (.note | test("handoff runs only"))' <<<"$cj" >/dev/null 2>&1; then
  printf 'ok   %s\n' "without a typed figure the machine ledger is summed"
  PASS=$((PASS + 1))
else
  printf 'FAIL without a typed figure the machine ledger is summed\n'
  jq -c '.workers[] | select(.name == "vibe")' <<<"$cj" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A run writes that ledger, which is what makes the sum possible at all.
rm -f "$ledger"
crepo="$(new_repo)"
cbrief="$(write_brief "true")"
set +e
(cd "$crepo" && XDG_STATE_HOME="$cstate" FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" --worker agy "$cbrief" >"$crepo/out.txt" 2>&1)
rc_led=$?
set -e
if [[ "$rc_led" -eq 0 && -f "$ledger" ]] &&
  jq -Rn --arg repo "$crepo" '[inputs | select(length > 0) | split(",")
    | select(.[1] == $repo)] | length > 0' <"$ledger" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a run appends to the machine ledger"
  PASS=$((PASS + 1))
else
  printf 'FAIL a run appends to the machine ledger: exit %s\n' "$rc_led"
  sed 's/^/    /' "$crepo/out.txt" 2>/dev/null | tail -5
  cat "$ledger" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The bar reaches the screen for a subscription too: $3.50 of $150 spent through
# vibe leaves 97.67%, which the bar draws as 98% left.
printf '%s,%s,vibe,mistral,default,3.5,1000,PASS\n' \
  "$(date -u +%Y-%m-01T00:00:01Z)" "$cdir" >>"$ledger"
cout="$(cd "$cdir" && HANDOFF_ASCII=1 XDG_CONFIG_HOME="$cmcfg" XDG_STATE_HOME="$cstate" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump overview 2>&1)"
if grep -qF "monthly" <<<"$cout" && grep -qF "98%" <<<"$cout"; then
  printf 'ok   %s\n' "tui draws the monthly credits bar"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui draws the monthly credits bar\n'
  printf '%s\n' "$cout" | sed -n '/QUOTA/,/USAGE/p' | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if command -v script >/dev/null 2>&1; then
  out="$(printf 'q' | TERM=xterm-256color timeout 30 script -qec \
    "$ROOT/bin/handoff-tui" /dev/null 2>&1 | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF "handoff " <<<"$out" && ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "tui runs under a pty"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui runs under a pty\n'
    printf '%s\n' "$out" | tail -20 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
  # Keys that act (doctor, prune) must not crash either.
  out="$(printf 'dpq' | TERM=xterm-256color timeout 40 script -qec \
    "$ROOT/bin/handoff-tui" /dev/null 2>&1 | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "tui actions do not crash"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui actions do not crash\n'
    printf '%s\n' "$out" | tail -20 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi

  # The Workers tab acts through the core, so its result lives in the config:
  # d sets the default on the selected worker, e disables it.
  (cd "$cfg_dir" && "$HANDOFF" config set default_worker vibe >/dev/null 2>&1)
  out="$(printf '2deq' | PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 40 \
    script -qec "cd '$cfg_dir' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if jq -e '.default_worker == "agy" and .workers.agy.enabled == false' \
    "$cfg_dir/.handoff.json" >/dev/null 2>&1 && ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "tui workers tab writes through the core"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui workers tab writes through the core\n'
    printf '%s\n' "$out" | tail -20 | sed 's/^/    /'
    sed 's/^/    /' "$cfg_dir/.handoff.json"
    FAIL=$((FAIL + 1))
  fi
  (cd "$cfg_dir" && "$HANDOFF" config enable agy >/dev/null 2>&1)

  # The Run view's gate: reaching the confirmation screen and answering n must
  # leave no worktree and no usage row. This is the test that proves a run
  # cannot start by accident from the UI.
  rm -rf "$run_dir/.handoff/worktrees" "$run_dir/.handoff/usage.csv"
  out="$(printf '4\rnq' | PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 40 \
    script -qec "cd '$run_dir' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF "CONFIRM" <<<"$out" &&
    grep -qF "handoff .handoff/task.md" <<<"$out" &&
    grep -qF "cancelled" <<<"$out" &&
    [[ ! -f "$run_dir/.handoff/usage.csv" && ! -d "$run_dir/.handoff/worktrees" ]]; then
    printf 'ok   %s\n' "tui run confirm gate refuses to spend"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui run confirm gate refuses to spend\n'
    printf '%s\n' "$out" | tail -30 | sed 's/^/    /'
    ls "$run_dir/.handoff" | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi

  # And y must run the real core to completion, streaming its report and then
  # reloading status (the usage row is the proof, not the word PASS on screen).
  out="$( (printf '4\ry'; sleep 8; printf 'q') | PATH="$FAKE_BIN:$PATH" \
    TERM=xterm-256color timeout 90 \
    script -qec "cd '$run_dir' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF "PASS" <<<"$out" && ! grep -q "Traceback" <<<"$out" &&
    grep -q ",PASS," "$run_dir/.handoff/usage.csv"; then
    printf 'ok   %s\n' "tui run goes through the core"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui run goes through the core\n'
    printf '%s\n' "$out" | tail -30 | sed 's/^/    /'
    sed 's/^/    /' "$run_dir/.handoff/usage.csv" 2>/dev/null
    FAIL=$((FAIL + 1))
  fi

  # The Benchmarks tab's own gate: b picks a brief, enter asks the core to plan
  # every combination, and cancelling must leave no sweep and no usage row. Only
  # the two fake workers are enabled here, so nothing real can be started.
  pty_bench="$(new_repo)"
  mkdir -p "$pty_bench/.handoff"
  cp "$run_brief" "$pty_bench/.handoff/task.md"
  set_config "$pty_bench" '.workers.claude = {"enabled": false}
    | .workers.codex = {"enabled": false}
    | .workers.copilot = {"enabled": false}
    | .workers.opencode = {"enabled": false}'
  out="$(printf '5b\rqq' | PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 40 \
    script -qec "cd '$pty_bench' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF "handoff benchmark .handoff/task.md --workers agy,vibe" <<<"$out" &&
    grep -qF "every sample is a real run" <<<"$out" &&
    grep -qF "cancelled" <<<"$out" &&
    [[ ! -e "$pty_bench/.handoff/benchmarks" && ! -f "$pty_bench/.handoff/usage.csv" ]]; then
    printf 'ok   %s\n' "tui sweep gate refuses to spend"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui sweep gate refuses to spend\n'
    printf '%s\n' "$out" | tail -30 | sed 's/^/    /'
    ls "$pty_bench/.handoff" | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi

  # And y runs the sweep through the core: two stored samples, two usage rows,
  # and no traceback.
  out="$( (printf '5b\r'; sleep 2; printf 'y'; sleep 8; printf 'q') | \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 90 \
    script -qec "cd '$pty_bench' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  pty_bench_id="$(ls -1 "$pty_bench/.handoff/benchmarks" 2>/dev/null | head -1)"
  if grep -qF "SWEEPING" <<<"$out" && [[ -n "$pty_bench_id" ]] &&
    [[ "$(ls -1 "$pty_bench/.handoff/benchmarks/$pty_bench_id/runs"/*.json 2>/dev/null | wc -l)" == "2" ]] &&
    [[ "$(awk -F, 'NR > 1 && $2 ~ /bench-/ { n++ } END { print n + 0 }' \
      "$pty_bench/.handoff/usage.csv")" == "2" ]] &&
    ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "tui sweep goes through the core"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui sweep goes through the core\n'
    printf '%s\n' "$out" | tail -30 | sed 's/^/    /'
    ls "$pty_bench/.handoff" | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi

  # The first run of `handoff` on a terminal: a machine that has never been set
  # up meets the setup screen before the interface (§5), and the interface
  # follows — in the same window, so q leaves the screen and the second q leaves
  # the interface. "setup closed" is the message the interface draws once it has
  # the terminal back, which is the proof that it carried on rather than a
  # second curses session being opened.
  pty_first="$(new_repo)"
  pty_first_home="$pty_first/.home"
  out="$( (printf 'q'; sleep 3; printf 'q') | \
    XDG_CONFIG_HOME="$pty_first_home/config" XDG_CACHE_HOME="$pty_first_home/cache" \
    XDG_STATE_HOME="$pty_first_home/state" HANDOFF_QUOTA_MODE=local \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 60 \
    script -qec "cd '$pty_first' && '$ROOT/bin/handoff'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF 'SETUP' <<<"$out" &&
    grep -qF '1 Environment' <<<"$out" &&
    grep -qF 'nothing is written until the review stage' <<<"$out" &&
    grep -qF 'setup closed' <<<"$out" &&
    grep -qF 'w setup' <<<"$out" &&
    grep -qF '6 Planned' <<<"$out" &&
    ! grep -qF 'Settings' <<<"$out" &&
    [[ -f "$pty_first/.handoff.json" ]] &&
    ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "the first run meets the wizard before the interface"
    PASS=$((PASS + 1))
  else
    printf 'FAIL the first run meets the wizard before the interface\n'
    printf '%s\n' "$out" | tail -30 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi

  # `handoff-tui --setup` is the wizard and nothing else: one q and the program
  # is gone, with no interface frame behind it (that is what a first run uses
  # --first-run for).
  pty_only="$(new_repo)"
  pty_only_home="$pty_only/.home"
  out="$(printf 'q' | \
    XDG_CONFIG_HOME="$pty_only_home/config" XDG_CACHE_HOME="$pty_only_home/cache" \
    XDG_STATE_HOME="$pty_only_home/state" HANDOFF_QUOTA_MODE=local \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 60 \
    script -qec "cd '$pty_only' && '$ROOT/bin/handoff-tui' --setup" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF '1 Environment' <<<"$out" &&
    ! grep -qF 'setup closed' <<<"$out" &&
    ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "handoff-tui --setup is the wizard alone"
    PASS=$((PASS + 1))
  else
    printf 'FAIL handoff-tui --setup is the wizard alone\n'
    printf '%s\n' "$out" | tail -30 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi

  # `w` opens the setup screen from any view (6 is the last one now that the
  # settings tab is gone), and q comes back to where the screen was. The
  # interview is a form here, not a line of questions.
  pty_wiz="$(new_repo)"
  pty_wiz_home="$pty_wiz/.home"
  out="$( (printf '6'; sleep 1; printf 'w'; sleep 2; printf 'q'; sleep 2; printf 'q') | \
    XDG_CONFIG_HOME="$pty_wiz_home/config" XDG_CACHE_HOME="$pty_wiz_home/cache" \
    XDG_STATE_HOME="$pty_wiz_home/state" HANDOFF_QUOTA_MODE=local \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 90 \
    script -qec "cd '$pty_wiz' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  # No grep for the header word here: the screen redraws on top of the frame
  # that was already there, so the terminal diff can carry only the tail of it.
  if grep -qF '1 Environment' <<<"$out" &&
    grep -qF 'setup closed' <<<"$out" &&
    grep -qF 'w setup' <<<"$out" &&
    ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "w opens the setup screen and q comes back"
    PASS=$((PASS + 1))
  else
    printf 'FAIL w opens the setup screen and q comes back\n'
    printf '%s\n' "$out" | tail -40 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi

  # W keeps the line-based interview for anyone who prefers typing answers, from
  # the same view.
  out="$( (printf '6'; sleep 1; printf 'W'; sleep 2; printf 'q\r'; sleep 2; printf 'q') | \
    XDG_CONFIG_HOME="$pty_wiz_home/config" XDG_CACHE_HOME="$pty_wiz_home/cache" \
    XDG_STATE_HOME="$pty_wiz_home/state" HANDOFF_QUOTA_MODE=local \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 90 \
    script -qec "cd '$pty_wiz' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF '1/7  what this machine has' <<<"$out" &&
    ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "W hands the terminal to the line-based wizard"
    PASS=$((PASS + 1))
  else
    printf 'FAIL W hands the terminal to the line-based wizard\n'
    printf '%s\n' "$out" | tail -40 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
else
  printf 'skip tui pty tests (no script(1))\n'
fi

# --- Batch: handoff-report token tally ---------------------------------------
# The tally is a fact, not an estimate: tokens a non-claude worker spent are
# tokens claude never saw. Two claude rows and two delegated rows, one of each
# on each side of the --since line.
savings_repo() {
  local dir
  dir="$(new_repo)"
  mkdir -p "$dir/.handoff"
  cat >"$dir/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,agy_status,worker_status,duration_s,input_tokens,output_tokens,thinking_tokens,total_tokens,files_changed,acceptance,cache_read_tokens,steps,rounds
2026-12-01T10:00:00Z,handoff/a,claude:sonnet,SUCCESS,done,100,1000,100,0,2000,3,PASS,500,10,1
2026-12-01T11:00:00Z,handoff/b,vibe:m1,SUCCESS,done,200,2000,200,0,4000,2,PASS,1000,20,2
2026-12-02T10:00:00Z,handoff/c,claude:opus,SUCCESS,done,50,500,50,0,1000,1,PASS,0,,1
2026-12-02T11:00:00Z,handoff/d,agy:m2,SUCCESS,done,70,700,70,0,3000,2,PASS,0,,1
CSV
  printf '%s\n' "$dir"
}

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

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]

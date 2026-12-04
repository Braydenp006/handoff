# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: a run in progress, and the stage it is on ------------------------
# A run writes its own stage into .handoff/runs/<branch>/state.json, and both
# read-only surfaces show the runs whose pid is still alive. Nothing here calls
# a provider: the pid below is a plain sleep.
live_repo="$(new_repo)"
mkdir -p "$live_repo/.handoff/runs/handoff_live-demo"
sleep 120 &
live_pid=$!
live_now="$(date +%s)"
cat >"$live_repo/.handoff/runs/handoff_live-demo/state.json" <<JSON
{"pid": $live_pid, "worker": "agy", "model": "fake-model",
 "branch": "handoff/live-demo", "stage": "worker", "round": 2,
 "started": $((live_now - 65)), "stage_started": $live_now}
JSON
live_json="$(cd "$live_repo" && "$HANDOFF" status --json 2>/dev/null)"
live_out="$(cd "$live_repo" && "$HANDOFF" tui --dump overview --width 100 2>&1)"
live_narrow="$(cd "$live_repo" && "$HANDOFF" tui --dump overview --width 40 2>&1)"
kill "$live_pid" 2>/dev/null || true
wait "$live_pid" 2>/dev/null || true
if jq -e '(.running | length) == 1
    and .running[0].worker == "agy" and .running[0].model == "fake-model"
    and .running[0].stage == "worker" and .running[0].round == 2
    and .running[0].branch == "handoff/live-demo"
    and .running[0].elapsed_s >= 60' <<<"$live_json" >/dev/null 2>&1 &&
  grep -qF 'RUNNING' <<<"$live_out" &&
  grep -qF 'fake-model' <<<"$live_out" &&
  grep -qF 'worker 2' <<<"$live_out" &&
  grep -qF 'RUNNING' <<<"$live_narrow" &&
  [[ "$(printf '%s\n' "$live_narrow" | awk 'length > 40 { n++ } END { print n + 0 }')" == "0" ]]; then
  printf 'ok   %s\n' "a live run is listed, with the stage and round it is on"
  PASS=$((PASS + 1))
else
  printf 'FAIL a live run is listed, with the stage and round it is on\n'
  jq -c '.running' <<<"$live_json" 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' <<<"$live_out" | head -20
  sed 's/^/    /' <<<"$live_narrow" | head -20
  FAIL=$((FAIL + 1))
fi

# A dead pid is a run that never cleaned up: skipped, never listed.
dead_repo="$(new_repo)"
mkdir -p "$dead_repo/.handoff/runs/handoff_dead-demo"
sleep 120 &
dead_pid=$!
kill "$dead_pid" 2>/dev/null || true
wait "$dead_pid" 2>/dev/null || true
dead_now="$(date +%s)"
cat >"$dead_repo/.handoff/runs/handoff_dead-demo/state.json" <<JSON
{"pid": $dead_pid, "worker": "agy", "model": "fake-model",
 "branch": "handoff/dead-demo", "stage": "worker", "round": 1,
 "started": $((dead_now - 30)), "stage_started": $dead_now}
JSON
dead_json="$(cd "$dead_repo" && "$HANDOFF" status --json 2>/dev/null)"
dead_out="$(cd "$dead_repo" && "$HANDOFF" tui --dump overview --width 100 2>&1)"
if jq -e '(.running | length) == 0' <<<"$dead_json" >/dev/null 2>&1 &&
  ! grep -qF 'RUNNING' <<<"$dead_out" &&
  ! grep -qF 'dead-demo' <<<"$dead_out"; then
  printf 'ok   %s\n' "a run whose pid is gone is not listed"
  PASS=$((PASS + 1))
else
  printf 'FAIL a run whose pid is gone is not listed\n'
  jq -c '.running' <<<"$dead_json" 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' <<<"$dead_out" | head -20
  FAIL=$((FAIL + 1))
fi

# A finished run leaves no state.json behind: a stale one would be read as a run
# still going, which is the one thing this field must never say.
fin_repo="$(new_repo)"
fin_brief="$(write_brief "test -f hello.txt")"
set +e
(cd "$fin_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$fin_brief" >"$fin_repo/out.txt" 2>&1)
fin_rc=$?
set -e
fin_dir="$(ls -d "$fin_repo"/.handoff/runs/*/ 2>/dev/null | head -1)"
if [[ "$fin_rc" -eq 0 && -n "$fin_dir" && -f "${fin_dir}last-report.md" ]] &&
  [[ -z "$(ls "$fin_repo"/.handoff/runs/*/state.json 2>/dev/null)" ]]; then
  printf 'ok   %s\n' "a finished run leaves no state.json"
  PASS=$((PASS + 1))
else
  printf 'FAIL a finished run leaves no state.json: exit %s\n' "$fin_rc"
  ls -l "$fin_repo"/.handoff/runs/*/ 2>/dev/null | sed 's/^/    /'
  tail -5 "$fin_repo/out.txt" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi


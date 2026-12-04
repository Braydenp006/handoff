# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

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

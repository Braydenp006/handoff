# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: handoff wait blocks until the runs end ---------------------------
# A run writes .handoff/runs/<branch>/state.json while it goes and its result
# into .handoff/usage.csv when it ends, so `handoff wait` has one thing to read
# either side of the end. Nothing here calls a provider: FAKE_SLEEP is the run.

# A run still going: wait must not answer before it has ended, and then must
# read the row that run left behind.
w_repo="$(new_repo)"
w_brief="$(write_brief "test -f hello.txt")"
(cd "$w_repo" && FAKE_SLEEP=3 FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$w_brief" >"$w_repo/run.txt" 2>&1) &
w_bg=$!
sleep 1
# The run writes state.json before its worker starts; wait reads it once, so
# give it that moment rather than racing the worktree setup.
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 \
  27 28 29 30 31 32 33 34 35 36 37 38 39 40; do
  compgen -G "$w_repo/.handoff/runs/*/state.json" >/dev/null && break
  sleep 0.1
done
w_start="$(date +%s)"
set +e
w_out="$(cd "$w_repo" && "$HANDOFF" wait 2>&1)"
w_rc=$?
set -e
w_elapsed=$(($(date +%s) - w_start))
wait "$w_bg" 2>/dev/null || true
w_branch="$(awk -F, 'NR == 2 { print $2 }' "$w_repo/.handoff/usage.csv" 2>/dev/null)"
if [[ "$w_rc" -eq 0 && "$w_elapsed" -ge 1 && -n "$w_branch" ]] &&
  grep -qF "$w_branch" <<<"$w_out" && grep -qF 'PASS' <<<"$w_out"; then
  printf 'ok   %s\n' "handoff wait answers only once the run ended, with its PASS"
  PASS=$((PASS + 1))
else
  printf 'FAIL handoff wait answers only once the run ended: exit %s after %ss\n' \
    "$w_rc" "$w_elapsed"
  sed 's/^/    /' <<<"$w_out" | head -10
  FAIL=$((FAIL + 1))
fi

# A branch that already finished is not waited for: the answer is immediate,
# and a run that failed makes the exit 2.
f_repo="$(new_repo)"
f_brief="$(write_brief "test -f hello.txt")"
set +e
(cd "$f_repo" && FAKE_MODE=fail PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$f_brief" >"$f_repo/run.txt" 2>&1)
set -e
f_branch="$(awk -F, 'NR == 2 { print $2 }' "$f_repo/.handoff/usage.csv" 2>/dev/null)"
f_start="$(date +%s)"
set +e
f_out="$(cd "$f_repo" && "$HANDOFF" wait "$f_branch" 2>&1)"
f_rc=$?
set -e
f_elapsed=$(($(date +%s) - f_start))
if [[ "$f_rc" -eq 2 && "$f_elapsed" -le 2 && -n "$f_branch" ]] &&
  grep -qF "$f_branch" <<<"$f_out"; then
  printf 'ok   %s\n' "waiting on a finished branch answers at once, exit 2 on a FAIL"
  PASS=$((PASS + 1))
else
  printf 'FAIL waiting on a finished branch: exit %s after %ss\n' "$f_rc" "$f_elapsed"
  sed 's/^/    /' <<<"$f_out" | head -10
  FAIL=$((FAIL + 1))
fi

# Nothing going and no branch named is not an error: it says so and exits 0.
n_repo="$(new_repo)"
set +e
n_out="$(cd "$n_repo" && "$HANDOFF" wait 2>&1)"
n_rc=$?
set -e
if [[ "$n_rc" -eq 0 && "$n_out" == "nothing running" ]]; then
  printf 'ok   %s\n' "handoff wait with nothing running says so and exits 0"
  PASS=$((PASS + 1))
else
  printf 'FAIL handoff wait with nothing running: exit %s\n' "$n_rc"
  sed 's/^/    /' <<<"$n_out" | head -10
  FAIL=$((FAIL + 1))
fi

# --timeout gives up on a run that outlasts it, with its own exit code.
t_repo="$(new_repo)"
t_brief="$(write_brief "test -f hello.txt")"
(cd "$t_repo" && FAKE_SLEEP=5 FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$t_brief" >"$t_repo/run.txt" 2>&1) &
t_bg=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 \
  27 28 29 30 31 32 33 34 35 36 37 38 39 40; do
  compgen -G "$t_repo/.handoff/runs/*/state.json" >/dev/null && break
  sleep 0.1
done
set +e
t_out="$(cd "$t_repo" && "$HANDOFF" wait --timeout 1 2>&1)"
t_rc=$?
set -e
wait "$t_bg" 2>/dev/null || true
if [[ "$t_rc" -eq 4 ]] && grep -qF 'timed out' <<<"$t_out"; then
  printf 'ok   %s\n' "handoff wait --timeout 1 exits 4 while the run is still going"
  PASS=$((PASS + 1))
else
  printf 'FAIL handoff wait --timeout 1: exit %s\n' "$t_rc"
  sed 's/^/    /' <<<"$t_out" | head -10
  FAIL=$((FAIL + 1))
fi

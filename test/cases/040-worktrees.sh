# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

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

# prune never removes a worktree a run is still using, even with --force: its
# state.json names a pid that is alive. Once that pid is gone, prune may.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --branch handoff/live --commit "$brief" >/dev/null 2>&1)
sleep 60 &
live_pid=$!
mkdir -p "$dir/.handoff/runs/handoff_live"
printf '{"pid": %s, "branch": "handoff/live", "stage": "worker"}\n' "$live_pid" \
  >"$dir/.handoff/runs/handoff_live/state.json"
(cd "$dir" && "$HANDOFF" prune --force >"$dir/prune1.txt" 2>&1) || true
kept_live=0
[[ -d "$dir/.handoff/worktrees/handoff_live" ]] && grep -qF "a run is still using it" "$dir/prune1.txt" && kept_live=1
kill "$live_pid" 2>/dev/null || true
wait "$live_pid" 2>/dev/null || true
(cd "$dir" && "$HANDOFF" prune >"$dir/prune2.txt" 2>&1) || true
if [[ "$kept_live" -eq 1 && ! -d "$dir/.handoff/worktrees/handoff_live" ]]; then
  printf 'ok   %s\n' "prune keeps a worktree a run is still using"
  PASS=$((PASS + 1))
else
  printf 'FAIL prune keeps a worktree a run is still using\n'
  sed 's/^/    /' "$dir/prune1.txt" "$dir/prune2.txt"
  FAIL=$((FAIL + 1))
fi

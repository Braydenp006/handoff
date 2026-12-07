# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- handoff merge: a run's work lands here, and its acceptance re-runs ---
# The worktree is the run's, the tree is ours: merge applies the diff, copies
# the files git does not track, and re-runs the acceptance the run recorded.
merge_repo="$(new_repo)"
merge_brief="$(write_brief 'test -f hello.txt')"
(cd "$merge_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$merge_brief" >"$merge_repo/run.txt" 2>&1) || true
merge_branch="$(tail -n +2 "$merge_repo/.handoff/usage.csv" | tail -1 | awk -F, '{print $2}')"
merge_rc=0
out="$(cd "$merge_repo" && PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" merge "$merge_branch" --mark clean ok 2>&1)" || merge_rc=$?
merged_list="$(cd "$merge_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" mark --list 2>&1)"
if [[ "$merge_rc" -eq 0 ]] && [[ "$(cat "$merge_repo/hello.txt")" == "done" ]] &&
  grep -q '^merged handoff/' <<<"$out" && grep -q "clean" <<<"$merged_list"; then
  printf 'ok   %s\n' "merge applies a passing run's diff, copies new files and marks it"
  PASS=$((PASS + 1))
else
  printf 'FAIL merge applies a passing run\x27s diff, copies new files and marks it\n'
  printf '%s\n' "$out" | tail -20 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A run that failed its acceptance is not merged without --force.
fail_repo="$(new_repo)"
fail_brief="$(write_brief 'test -f hello.txt')"
(cd "$fail_repo" && FAKE_MODE=fail PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$fail_brief" >"$fail_repo/run.txt" 2>&1) || true
fail_branch="$(tail -n +2 "$fail_repo/.handoff/usage.csv" | tail -1 | awk -F, '{print $2}')"
fail_rc=0
fail_out="$(cd "$fail_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" merge "$fail_branch" 2>&1)" ||
  fail_rc=$?
missing_rc=0
missing_out="$(cd "$fail_repo" && PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" merge handoff/never-ran 2>&1)" || missing_rc=$?
if [[ "$fail_rc" -eq 3 ]] && grep -q "did not pass" <<<"$fail_out" &&
  [[ "$(cat "$fail_repo/hello.txt")" == "hello" ]] &&
  [[ "$missing_rc" -eq 3 ]] && grep -q "no worktree for branch" <<<"$missing_out"; then
  printf 'ok   %s\n' "merge refuses a failed acceptance and an unknown branch"
  PASS=$((PASS + 1))
else
  printf 'FAIL merge refuses a failed acceptance and an unknown branch\n'
  printf '%s\n' "$fail_out" "$missing_out" | grep -v '^\s*$' | tail -20 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A run that only added files has an empty tracked diff: its new files still
# land (this used to stop at "No valid patches in input"), and a run that
# changed nothing at all is refused with a clear line.
add_repo="$(new_repo)"
add_brief="$(write_brief 'test -f hello.txt')"
(cd "$add_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$add_brief" >"$add_repo/run.txt" 2>&1) || true
add_branch="$(tail -n +2 "$add_repo/.handoff/usage.csv" | tail -1 | awk -F, '{print $2}')"
add_wt="$add_repo/.handoff/worktrees/${add_branch//\//_}"
git -C "$add_wt" checkout -q -- hello.txt
mkdir -p "$add_wt/fixtures/one"
printf 'new\n' >"$add_wt/fixtures/one/a.txt"
add_rc=0
add_out="$(cd "$add_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" merge "$add_branch" 2>&1)" || add_rc=$?
rm -f "$add_wt/fixtures/one/a.txt"
empty_rc=0
empty_out="$(cd "$add_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" merge "$add_branch" --force 2>&1)" || empty_rc=$?
if [[ "$add_rc" -eq 0 ]] && [[ "$(cat "$add_repo/fixtures/one/a.txt" 2>/dev/null)" == "new" ]] &&
  [[ "$empty_rc" -ne 0 ]] && grep -qF 'nothing to merge' <<<"$empty_out"; then
  printf 'ok   %s\n' "merge lands a run that only added files, and refuses one that changed nothing"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "merge lands a run that only added files, and refuses one that changed nothing"
  printf '%s\n' "$add_out" | tail -6 | sed 's/^/    add:   /'
  printf '%s\n' "$empty_out" | tail -6 | sed 's/^/    empty: /'
  FAIL=$((FAIL + 1))
fi

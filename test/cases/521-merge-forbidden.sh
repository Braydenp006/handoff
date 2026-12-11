# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# A run that touched a forbidden path records no PASS, even when its acceptance
# would have passed, and merge refuses it without --force.
fb_repo="$(new_repo)"
fb_brief="$(write_brief 'true')"
(cd "$fb_repo" && FAKE_MODE=forbidden PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$fb_brief" >"$fb_repo/run.txt" 2>&1) || true
fb_branch="$(tail -n +2 "$fb_repo/.handoff/usage.csv" | tail -1 | awk -F, '{print $2}')"
fb_rc=0
fb_out="$(cd "$fb_repo" && "$HANDOFF" merge "$fb_branch" 2>&1)" || fb_rc=$?
if [[ "$fb_rc" -eq 3 ]] && ! grep -q ',PASS' "$fb_repo/.handoff/usage.csv" &&
  grep -q "accept: SKIPPED (forbidden change)" "$fb_repo/run.txt" && [[ ! -e "$fb_repo/secret/x" ]]; then
  printf 'ok   %s\n' "a forbidden run records no PASS and merge refuses it"
  PASS=$((PASS + 1))
else
  printf 'FAIL a forbidden run records no PASS and merge refuses it: exit %s\n' "$fb_rc"
  printf '%s\n' "$fb_out" | sed 's/^/    /'
  sed 's/^/    /' "$fb_repo/run.txt"
  FAIL=$((FAIL + 1))
fi

# A passing run whose worktree gained a forbidden file afterwards is refused
# too: merge checks the worktree itself, not only the recorded verdict.
late_repo="$(new_repo)"
late_brief="$(write_brief 'test -f hello.txt')"
(cd "$late_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$late_brief" >"$late_repo/run.txt" 2>&1) || true
late_branch="$(tail -n +2 "$late_repo/.handoff/usage.csv" | tail -1 | awk -F, '{print $2}')"
late_wt="$late_repo/.handoff/worktrees/${late_branch//\//_}"
mkdir -p "$late_wt/secret"
printf 'x\n' >"$late_wt/secret/late"
late_rc=0
late_out="$(cd "$late_repo" && "$HANDOFF" merge "$late_branch" 2>&1)" || late_rc=$?
force_rc=0
force_out="$(cd "$late_repo" && "$HANDOFF" merge "$late_branch" --force 2>&1)" || force_rc=$?
if [[ "$late_rc" -eq 3 ]] && grep -q "changed forbidden paths (secret/late)" <<<"$late_out" &&
  [[ "$force_rc" -eq 0 ]] && grep -q "merging forbidden paths on --force" <<<"$force_out" &&
  [[ -f "$late_repo/secret/late" ]]; then
  printf 'ok   %s\n' "merge checks forbidden paths itself, and --force overrides"
  PASS=$((PASS + 1))
else
  printf 'FAIL merge checks forbidden paths itself: exit %s then %s\n' "$late_rc" "$force_rc"
  printf '%s\n' "$late_out" "$force_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

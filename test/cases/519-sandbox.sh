# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# Without the sandbox, a worker that writes the repo's git config is caught
# after the fact: exit 4, whatever the diff says.
dir="$(new_repo)"
brief="$(write_brief "true")"
set +e
(cd "$dir" && FAKE_MODE=escape PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 4 ]] && grep -q "git hooks or config" "$dir/out.txt"; then
  printf 'ok   %s\n' "git config change fails the run"
  PASS=$((PASS + 1))
else
  printf 'FAIL git config change fails the run: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# The flags contradict each other, and a bad HANDOFF_SANDBOX value is refused.
dir="$(new_repo)"
brief="$(write_brief "true")"
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" --sandbox --no-sandbox "$brief" >"$dir/out1.txt" 2>&1)
rc1=$?
(cd "$dir" && HANDOFF_SANDBOX=maybe PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out2.txt" 2>&1)
rc2=$?
set -e
if [[ "$rc1" -eq 3 && "$rc2" -eq 3 ]] && grep -q "contradict" "$dir/out1.txt" &&
  grep -q "auto, on or off" "$dir/out2.txt"; then
  printf 'ok   %s\n' "sandbox flags validated"
  PASS=$((PASS + 1))
else
  printf 'FAIL sandbox flags validated: exit %s and %s\n' "$rc1" "$rc2"
  sed 's/^/    /' "$dir/out1.txt" "$dir/out2.txt"
  FAIL=$((FAIL + 1))
fi

# With the sandbox on, the same worker can only write its worktree: the file
# outside and the git config stay as they were, and the run passes.
if command -v bwrap >/dev/null 2>&1 && bwrap --ro-bind / / --dev /dev --proc /proc true >/dev/null 2>&1; then
  dir="$(new_repo)"
  outside="$(mktemp -d)"
  TMPDIRS+=("$outside")
  brief="$(write_brief "test -f hello.txt && ! touch $outside/accept")"
  set +e
  (cd "$dir" && FAKE_MODE=escape FAKE_ESCAPE="$outside/escaped" HANDOFF_SANDBOX=on \
    PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
  rc=$?
  set -e
  if [[ "$rc" -eq 0 && ! -e "$outside/escaped" && ! -e "$outside/accept" ]] &&
    ! grep -q escape "$dir/.git/config" && grep -q "accept: PASS" "$dir/out.txt"; then
    printf 'ok   %s\n' "sandbox keeps the worker in its worktree"
    PASS=$((PASS + 1))
  else
    printf 'FAIL sandbox keeps the worker in its worktree: exit %s\n' "$rc"
    sed 's/^/    /' "$dir/out.txt"
    FAIL=$((FAIL + 1))
  fi
else
  printf 'skip %s\n' "sandbox keeps the worker in its worktree (bwrap cannot run here)"
fi

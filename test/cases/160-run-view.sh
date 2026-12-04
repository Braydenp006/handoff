# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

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

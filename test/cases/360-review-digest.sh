# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the prose report lists each changed file with its counts and Scope flag -

# The fake worker writes hello.txt; with hello.txt in Scope the changed list
# prints its path with its one added and one deleted line.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt" "hello.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>"$dir/err.txt")
rc=$?
set -e
if grep -qE '^  hello\.txt  \+1 -1$' "$dir/out.txt" 2>/dev/null; then
  printf 'ok   %s\n' "prose changed lists the file with its counts"
  PASS=$((PASS + 1))
else
  printf 'FAIL prose changed lists the file with its counts: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# A brief whose Scope names another file still lists hello.txt, flagged as
# outside Scope.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt" "other.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>"$dir/err.txt")
rc=$?
set -e
if grep -qE '^  hello\.txt  \+1 -1   outside Scope$' "$dir/out.txt" 2>/dev/null; then
  printf 'ok   %s\n' "prose changed flags a change outside scope"
  PASS=$((PASS + 1))
else
  printf 'FAIL prose changed flags a change outside scope: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

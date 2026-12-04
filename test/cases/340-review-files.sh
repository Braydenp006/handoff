# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the report lists each changed file with its counts and Scope flag ------

# The fake worker writes hello.txt; with hello.txt in Scope the run's files
# entry carries its one added and one deleted line, marked in scope.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt" "hello.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --json "$brief" >"$dir/out.json" 2>"$dir/err.txt")
rc=$?
set -e
if jq -e '.files == [{path: "hello.txt", added: 1, deleted: 1, in_scope: true}]' \
  "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "files lists the changed file, in scope"
  PASS=$((PASS + 1))
else
  printf 'FAIL files lists the changed file, in scope: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# A brief whose Scope names another file still lists hello.txt, flagged as
# out of scope.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt" "other.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --json "$brief" >"$dir/out.json" 2>"$dir/err.txt")
rc=$?
set -e
if jq -e '(.files | length) == 1 and .files[0].in_scope == false' \
  "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "files flags a change outside scope"
  PASS=$((PASS + 1))
else
  printf 'FAIL files flags a change outside scope: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

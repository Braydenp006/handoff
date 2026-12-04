# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- a run warns when the tree changes outside the brief's Scope ------------

# The fake worker writes hello.txt; a brief whose Scope names another file must
# say so in its warnings.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt" "other.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --json "$brief" >"$dir/out.json" 2>"$dir/err.txt")
rc=$?
set -e
if jq -e '.warnings | map(select(startswith("changed outside Scope: hello.txt"))) | length == 1' \
  "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "changed outside scope warns"
  PASS=$((PASS + 1))
else
  printf 'FAIL changed outside scope warns: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# With hello.txt in Scope there is no such warning, and the JSON carries the
# diffstat of the run.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt" "hello.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --json "$brief" >"$dir/out.json" 2>"$dir/err.txt")
rc=$?
set -e
if jq -e '[.warnings[] | select(startswith("changed outside Scope"))] | length == 0' \
  "$dir/out.json" >/dev/null 2>&1 &&
  jq -e '.diffstat == {files: 1, insertions: 1, deletions: 1}' "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "in scope, with diffstat"
  PASS=$((PASS + 1))
else
  printf 'FAIL in scope, with diffstat: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- a worker's findings reach the JSON report and the prose report ---------

# The fake worker reports two review findings; the JSON carries them as given.
dir="$(new_repo)"
brief="$(write_brief "true" "hello.txt")"
set +e
(cd "$dir" && FAKE_MODE=findings PATH="$FAKE_BIN:$PATH" "$HANDOFF" --json "$brief" >"$dir/out.json" 2>"$dir/err.txt")
rc=$?
set -e
if jq -e '.findings | length == 2' "$dir/out.json" >/dev/null 2>&1 &&
  jq -e '.findings[0].severity == "high"' "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "findings in JSON"
  PASS=$((PASS + 1))
else
  printf 'FAIL findings in JSON: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# The same run in prose lists each finding before the warnings.
dir="$(new_repo)"
brief="$(write_brief "true" "hello.txt")"
set +e
(cd "$dir" && FAKE_MODE=findings PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>"$dir/err.txt")
rc=$?
set -e
if grep -qxF '  [high] hello.txt:1  greets nobody' "$dir/out.txt"; then
  printf 'ok   %s\n' "findings in prose"
  PASS=$((PASS + 1))
else
  printf 'FAIL findings in prose: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# A worker that reports no findings leaves the field an empty array.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt" "hello.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --json "$brief" >"$dir/out.json" 2>"$dir/err.txt")
rc=$?
set -e
if jq -e '.findings == []' "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "no findings is an empty array"
  PASS=$((PASS + 1))
else
  printf 'FAIL no findings is an empty array: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

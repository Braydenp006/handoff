# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- a failed run shows the failing lines of its acceptance log -------------

# A failing acceptance with a long log: the failing line survives, and the
# summary stays a short list rather than the whole tail.
dir="$(new_repo)"
brief="$(write_brief "seq 1 40; echo 'FAIL widget renders'; seq 41 80; exit 1")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 1 ]] && grep -qF "FAIL widget renders" "$dir/out.txt"; then
  printf 'ok   %s\n' "accept summary prose"
  PASS=$((PASS + 1))
else
  printf 'FAIL accept summary prose: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# The same run in JSON carries the summary as an array.
dir="$(new_repo)"
brief="$(write_brief "seq 1 40; echo 'FAIL widget renders'; seq 41 80; exit 1")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --json "$brief" >"$dir/out.json" 2>"$dir/err.txt")
rc=$?
set -e
if [[ "$rc" -eq 1 ]] &&
  jq -e '.acceptance.summary | index("FAIL widget renders")' "$dir/out.json" >/dev/null 2>&1 &&
  jq -e '(.acceptance.summary | length) <= 13' "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "accept summary json"
  PASS=$((PASS + 1))
else
  printf 'FAIL accept summary json: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# A passing acceptance adds nothing to the summary.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --json "$brief" >"$dir/out.json" 2>"$dir/err.txt")
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && jq -e '.acceptance.summary == []' "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "accept summary empty on pass"
  PASS=$((PASS + 1))
else
  printf 'FAIL accept summary empty on pass: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# A branch with a comma would shift every column of usage.csv for every reader
# that splits on commas, so it is refused before anything runs.
cb_repo="$(new_repo)"
cb_brief="$(write_brief 'test -f hello.txt')"
cb_rc=0
(cd "$cb_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" --branch 'handoff/a,b' "$cb_brief" >"$cb_repo/out.txt" 2>&1) || cb_rc=$?
if [[ "$cb_rc" -eq 3 ]] && grep -q 'cannot contain a comma' "$cb_repo/out.txt" &&
  ! git -C "$cb_repo" show-ref --quiet 'refs/heads/handoff/a,b' &&
  [[ ! -s "$cb_repo/.handoff/usage.csv" ]]; then
  printf 'ok   %s\n' "a branch name with a comma is refused"
  PASS=$((PASS + 1))
else
  printf 'FAIL a branch name with a comma is refused: exit %s\n' "$cb_rc"
  sed 's/^/    /' "$cb_repo/out.txt"
  FAIL=$((FAIL + 1))
fi

# Every row of usage.csv has as many fields as its header.
(cd "$cb_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" --branch 'handoff/plain' "$cb_brief" >"$cb_repo/out2.txt" 2>&1) || true
if awk -F, 'NR == 1 { n = NF; next } NF != n { bad = 1 } END { exit (NR >= 2 && !bad) ? 0 : 1 }' \
  "$cb_repo/.handoff/usage.csv"; then
  printf 'ok   %s\n' "usage.csv rows have as many fields as the header"
  PASS=$((PASS + 1))
else
  printf 'FAIL usage.csv rows have as many fields as the header\n'
  sed 's/^/    /' "$cb_repo/.handoff/usage.csv" "$cb_repo/out2.txt"
  FAIL=$((FAIL + 1))
fi

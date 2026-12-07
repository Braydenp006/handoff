# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- handoff merge: names the test files that mention what it merged ---
# The reviewer greps by hand for the tests covering a merge; the merge names
# them, leaves out the tests it merged itself, and says nothing when there are
# none.
cover_repo="$(new_repo)"
mkdir -p "$cover_repo/test/cases"
printf '# checks hello.txt\n' >"$cover_repo/test/cases/hello-check.sh"
printf '# unrelated\n' >"$cover_repo/test/cases/other.sh"
git -C "$cover_repo" add test/cases/hello-check.sh test/cases/other.sh
git -C "$cover_repo" -c user.name=handoff -c user.email=handoff@example.invalid \
  commit -qm 'test files that mention hello.txt' || true
cover_brief="$(write_brief 'test -f hello.txt')"
(cd "$cover_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$cover_brief" >"$cover_repo/run.txt" 2>&1) || true
cover_branch="$(tail -n +2 "$cover_repo/.handoff/usage.csv" | tail -1 | awk -F, '{print $2}')"
cover_rc=0
cover_out="$(cd "$cover_repo" && PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" merge "$cover_branch" 2>&1)" || cover_rc=$?
if [[ "$cover_rc" -eq 0 ]] &&
  grep -qxF 'tests that mention these files: test/cases/hello-check.sh' <<<"$cover_out" &&
  ! grep -qF 'other.sh' <<<"$cover_out" &&
  [[ "$(head -1 <<<"$cover_out")" == merged\ handoff/* ]]; then
  printf 'ok   %s\n' "merge names the test files that mention what it merged"
  PASS=$((PASS + 1))
else
  printf 'FAIL merge names the test files that mention what it merged\n'
  printf '%s\n' "$cover_out" | tail -20 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A merge nothing covers says nothing about tests.
quiet_repo="$(new_repo)"
quiet_brief="$(write_brief 'test -f hello.txt')"
(cd "$quiet_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$quiet_brief" >"$quiet_repo/run.txt" 2>&1) || true
quiet_branch="$(tail -n +2 "$quiet_repo/.handoff/usage.csv" | tail -1 | awk -F, '{print $2}')"
quiet_rc=0
quiet_out="$(cd "$quiet_repo" && PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" merge "$quiet_branch" 2>&1)" || quiet_rc=$?
if [[ "$quiet_rc" -eq 0 ]] && ! grep -qF 'tests that mention' <<<"$quiet_out" &&
  grep -qx 'merged handoff/.*' <<<"$(head -1 <<<"$quiet_out")"; then
  printf 'ok   %s\n' "merge prints no test line when no test mentions the files"
  PASS=$((PASS + 1))
else
  printf 'FAIL merge prints no test line when no test mentions the files\n'
  printf '%s\n' "$quiet_out" | tail -20 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# More than fifteen hits: the first fifteen, and a trailing comment with the rest,
# so the line still pastes into a shell.
many_repo="$(new_repo)"
mkdir -p "$many_repo/test/cases"
for n in $(seq -w 1 17); do printf '# checks hello.txt\n' >"$many_repo/test/cases/t$n.sh"; done
git -C "$many_repo" add test/cases
git -C "$many_repo" -c user.name=handoff -c user.email=handoff@example.invalid \
  commit -qm 'seventeen tests that mention hello.txt' || true
many_brief="$(write_brief 'test -f hello.txt')"
(cd "$many_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$many_brief" >"$many_repo/run.txt" 2>&1) || true
many_branch="$(tail -n +2 "$many_repo/.handoff/usage.csv" | tail -1 | awk -F, '{print $2}')"
many_rc=0
many_out="$(cd "$many_repo" && PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" merge "$many_branch" 2>&1)" || many_rc=$?
many_line="$(grep -F 'tests that mention' <<<"$many_out" || true)"
if [[ "$many_rc" -eq 0 ]] && grep -qF ' # +2 more' <<<"$many_line" &&
  [[ "$(grep -o 'test/cases/t[0-9]*\.sh' <<<"$many_line" | wc -l)" -eq 15 ]]; then
  printf 'ok   %s\n' "merge caps the test list at fifteen and counts the rest"
  PASS=$((PASS + 1))
else
  printf 'FAIL merge caps the test list at fifteen and counts the rest\n'
  printf '%s\n' "$many_out" | tail -20 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

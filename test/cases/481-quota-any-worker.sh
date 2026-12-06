# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- any worker that runs out of usage is a quota stop, not a fail ------------
# The fake agy prints a provider's usage-limit error and exits 1; its adapter
# has no quota outcome of its own, so the harness has to recognise the words.
# A plain failure must stay an error.
quota_stop() { # <FAKE_MODE> -> the stop column of the run's usage.csv row
  local repo brief
  repo="$(new_repo)"
  brief="$(write_brief 'test -f hello.txt')"
  (cd "$repo" && FAKE_MODE="$1" PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >/dev/null 2>&1) || true
  awk -F, 'NR == 1 { for (i = 1; i <= NF; i++) c[$i] = i; next } { print $c["stop"] }' \
    "$repo/.handoff/usage.csv"
}
quota_got="$(quota_stop quota)"
fail_got="$(quota_stop fail)"
if [[ "$quota_got" == quota_limit && "$fail_got" == error ]]; then
  printf 'ok   %s\n' "a worker out of usage is a quota stop; a plain failure stays an error"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota stop for any worker: quota mode -> %s, fail mode -> %s\n' \
    "$quota_got" "$fail_got"
  FAIL=$((FAIL + 1))
fi

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- a worker's session must not get the plan-and-delegate hint --------------
# handoff starts claude and agy workers with the user's plugins enabled, so the
# plugin's SessionStart hook would run in them: HANDOFF_WORKER silences it.
guard_repo="$(new_repo)"
guard_hook="$ROOT/bin/handoff-session-hint"
guard_conf="$(mktemp -d)"
TMPDIRS+=("$guard_conf")
guard_on="$(cd "$guard_repo" && XDG_CONFIG_HOME="$guard_conf" "$guard_hook")"
guard_off="$(cd "$guard_repo" && XDG_CONFIG_HOME="$guard_conf" HANDOFF_WORKER=1 "$guard_hook")"; guard_rc=$?
if grep -qF "plans and delegates by default" <<<"$guard_on" && [[ -z "$guard_off" && "$guard_rc" -eq 0 ]]; then
  printf 'ok   %s\n' "the hint is silent inside a worker and still prints outside one"
  PASS=$((PASS + 1))
else
  printf 'FAIL the hint is silent inside a worker: rc %s, output %s\n' "$guard_rc" "$guard_off"
  FAIL=$((FAIL + 1))
fi

# The worker process really gets the variable: the fake claude records it.
guard_brief="$(write_brief "test -f hello.txt")"
guard_dir="$(new_repo)"
(cd "$guard_dir" && FAKE_ENV_FILE="$guard_dir/env.txt" FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$guard_brief" --worker claude >/dev/null 2>&1) || true
if grep -qxF 'HANDOFF_WORKER=1' "$guard_dir/env.txt" 2>/dev/null &&
  grep -qxF 'CLAUDE_CODE_DISABLE_AUTO_MEMORY=1' "$guard_dir/env.txt" 2>/dev/null; then
  printf 'ok   %s\n' "a claude worker runs with HANDOFF_WORKER=1 and the user's auto-memory off"
  PASS=$((PASS + 1))
else
  printf 'FAIL a claude worker runs with HANDOFF_WORKER=1 and auto-memory off: %s\n' "$(cat "$guard_dir/env.txt" 2>&1)"
  FAIL=$((FAIL + 1))
fi

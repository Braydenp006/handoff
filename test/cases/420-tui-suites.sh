# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the Benchmarks tab's suite gate: s, a suite, the core's plan, no spend ---
# The same gate as a sweep: s lists the shipped suites, enter asks the core for
# a dry run, and n must leave no suite behind. Only the fake workers are enabled.
if command -v script >/dev/null 2>&1; then
  suite_repo="$(new_repo)"
  set_config "$suite_repo" '.workers.claude = {"enabled": false}
    | .workers.codex = {"enabled": false}
    | .workers.copilot = {"enabled": false}
    | .workers.opencode = {"enabled": false}'
  # `s` opens the model picker now, so enter twice: pick the pair, then plan it.
  out="$( (printf '5s'; sleep 3; printf '\r'; sleep 2; printf '\r'; sleep 3
    printf 'nq') | \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 60 \
    script -qec "cd '$suite_repo' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF "handoff benchmark --suite all" <<<"$out" &&
    grep -qF "every sample is a real run" <<<"$out" &&
    grep -qF "cancelled" <<<"$out" && ! grep -q "Traceback" <<<"$out" &&
    [[ ! -e "$XDG_STATE_HOME/handoff/suites" ]]; then
    printf 'ok   %s\n' "tui suite gate plans a suite and spends nothing on n"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui suite gate plans a suite and spends nothing on n\n'
    printf '%s\n' "$out" | grep -v '^\s*$' | tail -30 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
else
  printf 'ok   %s\n' "tui suite gate (skipped: no script(1))"
  PASS=$((PASS + 1))
fi

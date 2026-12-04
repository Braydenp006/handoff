# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the Benchmarks tab's presets: the shipped suites are the rows ----------
# The tab lists the shipped presets (all, then one per category) above the
# repo's own sweeps. enter on a preset picks a worker:model, then the core's
# own --dry-run, then y. Nothing is spent before y, so n must leave no suite.
if command -v script >/dev/null 2>&1; then
  pres_repo="$(new_repo)"
  set_config "$pres_repo" '.workers.claude = {"enabled": false}
    | .workers.codex = {"enabled": false}
    | .workers.copilot = {"enabled": false}
    | .workers.opencode = {"enabled": false}'
  out="$( (printf '5'; sleep 4; printf 'j'; sleep 1; printf '\r'; sleep 2
    printf '\r'; sleep 2; printf 'nq') | \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 60 \
    script -qec "cd '$pres_repo' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  spent="$(find "$XDG_STATE_HOME/handoff/suites" -maxdepth 1 -name 'suite-*' \
    2>/dev/null | head -1 || true)"
  if grep -qE 'all \(8 benchmark' <<<"$out" &&
    grep -qE 'data \(1 benchmark' <<<"$out" &&
    grep -qF "vibe:default" <<<"$out" &&
    grep -qF "handoff benchmark --suite bugfix" <<<"$out" &&
    grep -qF -- "--jobs 3" <<<"$out" &&
    grep -qF "cancelled" <<<"$out" && ! grep -q "Traceback" <<<"$out" &&
    [[ -z "$spent" ]]; then
    printf 'ok   %s\n' "tui presets list the shipped suites and run one on y"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui presets list the shipped suites and run one on y\n'
    printf '%s\n' "$out" | grep -v '^\s*$' | tail -30 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
else
  printf 'ok   %s\n' "tui presets (skipped: no script(1))"
  PASS=$((PASS + 1))
fi

# y runs the chosen preset and the results stay under the list, so the numbers
# sit next to the choice that produced them. The `data` preset is one fixture
# with three fake samples, so this stays quick.
if command -v script >/dev/null 2>&1; then
  run_repo="$(new_repo)"
  set_config "$run_repo" '.workers.claude = {"enabled": false}
    | .workers.codex = {"enabled": false}
    | .workers.copilot = {"enabled": false}
    | .workers.opencode = {"enabled": false}'
  out="$( (printf '5'; sleep 4; printf 'jj'; sleep 1; printf '\r'; sleep 2
    printf '\r'; sleep 1; printf 'y'; sleep 20; printf 'q') | \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 90 \
    script -qec "cd '$run_repo' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF "handoff benchmark --suite data" <<<"$out" &&
    grep -qF "results" <<<"$out" &&
    ! grep -q "Traceback" <<<"$out" &&
    [[ -n "$(find "$XDG_STATE_HOME/handoff/suites" -maxdepth 1 -name 'suite-*' \
      2>/dev/null | head -1 || true)" ]]; then
    printf 'ok   %s\n' "tui preset keeps its results under the list after y"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui preset keeps its results under the list after y\n'
    printf '%s\n' "$out" | grep -v '^\s*$' | tail -20 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
fi

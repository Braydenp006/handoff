# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the Benchmarks tab's presets: the shipped suites are the rows ----------
# The tab lists the shipped presets (all, then one per category) above the
# repo's own sweeps. enter on a preset picks a worker:model, then the core's
# own --dry-run, then y. Nothing is spent before y, so n must leave no suite.
# --dump benchmarks needs no terminal, and it is the one frame a test can read
# without a pty. It also caught a real break: 2a added `suites` to bench_fetch's
# dict and the dump still unpacked four names from it, so it raised ValueError
# and took the whole suite down with it.
dump_repo="$(new_repo)"
set_config "$dump_repo" '.workers.claude = {"enabled": false}
  | .workers.codex = {"enabled": false}
  | .workers.copilot = {"enabled": false}
  | .workers.opencode = {"enabled": false}'
dump_out="$( (cd "$dump_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump benchmarks) 2>&1)"
if grep -qE 'all \([0-9]+ benchmark' <<<"$dump_out" &&
  grep -qF "presets:" <<<"$dump_out" && ! grep -q "Traceback" <<<"$dump_out"; then
  printf 'ok   %s\n' "tui benchmarks dump renders the presets without a terminal"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui benchmarks dump renders the presets without a terminal\n'
  printf '%s\n' "$dump_out" | tail -20 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if command -v script >/dev/null 2>&1; then
  pres_repo="$(new_repo)"
  set_config "$pres_repo" '.workers.claude = {"enabled": false}
    | .workers.codex = {"enabled": false}
    | .workers.copilot = {"enabled": false}
    | .workers.opencode = {"enabled": false}'
  # Which category sits under `all` is the shipped set's business, not this
  # case's: read the order off the dump the first check already took, so a new
  # category (api, devops, vision) does not silently rewrite this assertion.
  presets="$(grep -oE '^ +[^()]+ \([0-9]+ benchmark' <<<"$dump_out" \
    | sed -E 's/^ +//; s/ \([0-9]+ benchmark$//')"
  first_cat="$(sed -n 2p <<<"$presets")"
  out="$( (printf '5'; sleep 4; printf 'j'; sleep 1; printf '\r'; sleep 2
    printf '\r'; sleep 2; printf 'nq') | \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 60 \
    script -qec "cd '$pres_repo' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  spent="$(find "$XDG_STATE_HOME/handoff/suites" -maxdepth 1 -name 'suite-*' \
    2>/dev/null | head -1 || true)"
  # The count is data, not behaviour: this asserted a literal 8 and broke the
  # moment a ninth benchmark shipped. One category row, any number of rows.
  if grep -qE 'all \([0-9]+ benchmark' <<<"$out" &&
    grep -qE 'data \(1 benchmark' <<<"$out" &&
    grep -qF "vibe:default" <<<"$out" &&
    grep -qF "handoff benchmark --suite $first_cat" <<<"$out" &&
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
  # `data` is one fixture with three fake samples: the cheapest preset to run
  # for real, wherever the shipped categories have moved it to.
  data_row="$(grep -nxF data <<<"$presets" | cut -d: -f1)"
  pages="$(printf '%*s' "$(( ${data_row:-1} - 1 ))" '' | tr ' ' 'j')"
  out="$( (printf '5'; sleep 4; printf '%s' "$pages"; sleep 1; printf '\r'; sleep 2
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

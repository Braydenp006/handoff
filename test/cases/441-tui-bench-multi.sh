# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- marking rows runs one core process per pair, side by side ---------------
# space marks a worker:model and enter plans one sweep per mark, so two marked
# pairs are two processes with their own worker and model — never a cross
# product. Both carry the preset's --jobs 3, and the finished screen counts
# them and keeps each pair's results in its own block under the list.
if command -v script >/dev/null 2>&1; then
  multi_repo="$(new_repo)"
  set_config "$multi_repo" '.workers.claude = {"enabled": false}
    | .workers.codex = {"enabled": false}
    | .workers.copilot = {"enabled": false}
    | .workers.opencode = {"enabled": false}'
  # Its own state home: two pairs really run here, and a later case that
  # asserts "nothing was spent" must not find these suites.
  multi_state="$(mktemp -d)"
  TMPDIRS+=("$multi_state")
  # `docs` is one fixture with three fake samples: the cheapest preset to run
  # twice (`data` now holds the SQL engines, whose checks outlast the wait). Its row depends on what the shipped set holds today, so read the
  # order off the dump instead of pressing `j` a fixed number of times — api,
  # architecture, database and research have all landed under `all` in a day.
  multi_dump="$( (cd "$multi_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" \
    tui --dump run) 2>&1)"
  multi_presets="$(grep -oE '^ +[^()]+ \([0-9]+ benchmark' <<<"$multi_dump" \
    | sed -E 's/^ +([+-] )?//; s/ \([0-9]+ benchmark$//' || true)"
  multi_row="$(grep -nxF docs <<<"$multi_presets" | cut -d: -f1 || true)"
  # Row 0 is `your briefs`, row 1 `benchmarks`: the preset list starts at 2.
  multi_keys="$(printf '%*s' "$(( ${multi_row:-1} + 1 ))" '' | tr ' ' 'j')"
  out="$( (printf '4'; sleep 4; printf '%s' "$multi_keys"; sleep 1; printf '\r'; sleep 2
    printf ' '; printf 'j'; printf ' '; printf '\r'; sleep 2
    printf 'y'; sleep 30; printf '\033'; printf 'q') | \
    PATH="$FAKE_BIN:$PATH" XDG_STATE_HOME="$multi_state" TERM=xterm-256color \
    timeout 90 \
    script -qec "cd '$multi_repo' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  # Only the confirmation's own `1/2 handoff ...` lines count: the header chip
  # draws the same argv clipped to 48 columns, so grepping the whole frame found
  # `--workers a…` and counted three pairs out of two.
  # `set -o pipefail` makes a grep that matches nothing fail the substitution and
  # end the whole suite silently, so both of these end in `|| true`.
  argv_lines="$(tr '\r' '\n' <<<"$out" \
    | grep -E '[0-9]+/[0-9]+ handoff benchmark --suite docs' || true)"
  workers="$(grep -oE -- '--workers [a-z]+' <<<"$argv_lines" \
    | sort -u | wc -l | tr -d ' ' || true)"
  if [[ "$workers" == "2" ]] &&
    grep -qF -- "--jobs 3" <<<"$out" &&
    grep -qF "2 pair(s) finished" <<<"$out" &&
    grep -qF "1/2" <<<"$out" && grep -qF "2/2" <<<"$out" &&
    grep -qF "results" <<<"$out" && ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "tui marked pairs run one core process each and both report"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui marked pairs run one core process each and both report\n'
    printf '%s\n' "$out" | grep -v '^\s*$' | tail -30 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
else
  printf 'ok   %s\n' "tui marked pairs (skipped: no script(1))"
  PASS=$((PASS + 1))
fi

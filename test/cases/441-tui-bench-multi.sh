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
  out="$( (printf '5'; sleep 4; printf 'jj'; sleep 1; printf '\r'; sleep 2
    printf ' '; printf 'j'; printf ' '; printf '\r'; sleep 2
    printf 'y'; sleep 30; printf '\033'; printf 'q') | \
    PATH="$FAKE_BIN:$PATH" XDG_STATE_HOME="$multi_state" TERM=xterm-256color \
    timeout 90 \
    script -qec "cd '$multi_repo' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  # The confirmation screen repeats on every frame, so the assertion is about
  # how many *distinct* workers it named: two pairs, two --workers values.
  workers="$(grep -F 'handoff benchmark --suite data' <<<"$out" \
    | grep -oE -- '--workers [^ ]+' | sort -u | wc -l | tr -d ' ')"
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

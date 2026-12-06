# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- credits -----------------------------------------------------------------
# A subscription has no meter to query, so this is the one place where a number
# may come from the user. It lives in the machine file, is dated when entered, and
# falls back to the machine ledger of what handoff itself spent.

cdir="$(new_repo)"
cmcfg="$(mktemp -d)"
TMPDIRS+=("$cmcfg")
mkdir -p "$cmcfg/handoff"
cstate="$(mktemp -d)"
TMPDIRS+=("$cstate")

set +e
(cd "$cdir" && XDG_CONFIG_HOME="$cmcfg" "$HANDOFF" config set credits.mistral.monthly_usd 150 \
  >"$cdir/cr1.txt" 2>&1)
rc_repo=$?
set -e
(cd "$TEST_HOME" && XDG_CONFIG_HOME="$cmcfg" "$HANDOFF" config --user set \
  credits.mistral.monthly_usd 150 >/dev/null 2>&1)
(cd "$TEST_HOME" && XDG_CONFIG_HOME="$cmcfg" "$HANDOFF" config --user set \
  credits.mistral.used_usd 7 >/dev/null 2>&1)
(cd "$TEST_HOME" && XDG_CONFIG_HOME="$cmcfg" "$HANDOFF" config --user set \
  credits.mistral.reset_day 1 >/dev/null 2>&1)
if [[ "$rc_repo" -eq 3 ]] && grep -qF "describes your account" "$cdir/cr1.txt" &&
  jq -e '.credits.mistral.monthly_usd == 150 and .credits.mistral.used_usd == 7
    and (.credits.mistral.used_at | length) > 0 and .credits.mistral.reset_day == 1' \
    "$cmcfg/handoff/config.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "credits live on the machine, not in a repo"
  PASS=$((PASS + 1))
else
  printf 'FAIL credits live on the machine, not in a repo: exit %s\n' "$rc_repo"
  sed 's/^/    /' "$cdir/cr1.txt" "$cmcfg/handoff/config.json"
  FAIL=$((FAIL + 1))
fi

# A typed figure becomes a monthly window: the percentage, what is left, and when
# the cycle turns over.
cj="$(cd "$cdir" && XDG_CONFIG_HOME="$cmcfg" XDG_STATE_HOME="$cstate" \
  "$HANDOFF" quota --json 2>&1)"
if jq -e '[.workers[] | select(.name == "vibe") | .windows[]
      | select(.kind == "monthly")] | length == 1' <<<"$cj" >/dev/null 2>&1 &&
  jq -e '.workers[] | select(.name == "vibe") | .windows[]
    | select(.kind == "monthly")
    | .used == 7 and .limit == 150 and .remaining == 143
      and .unit == "usd" and .manual
      and (.remaining_percentage - 95.33 | fabs) < 0.02
      and (.resets_at | test("-01T00:00:00Z$"))
      and (.note | test("you entered this"))' <<<"$cj" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a typed figure becomes a monthly window"
  PASS=$((PASS + 1))
else
  printf 'FAIL a typed figure becomes a monthly window\n'
  jq -c '.workers[] | select(.name == "vibe")' <<<"$cj" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Without a typed figure the machine ledger is summed instead, and it says so.
ledger="$cstate/handoff/spend.csv"
mkdir -p "$(dirname "$ledger")"
printf 'timestamp,repo,worker,provider,model,cost_usd,total_tokens,acceptance\n' >"$ledger"
printf '%s,%s,vibe,mistral,default,3.5,1000,PASS\n' \
  "$(date -u +%Y-%m-01T00:00:01Z)" >>"$ledger"
jq 'del(.credits.mistral.used_usd, .credits.mistral.used_at)' \
  "$cmcfg/handoff/config.json" >"$cmcfg/c.tmp" && mv "$cmcfg/c.tmp" "$cmcfg/handoff/config.json"
cj="$(cd "$cdir" && XDG_CONFIG_HOME="$cmcfg" XDG_STATE_HOME="$cstate" \
  "$HANDOFF" quota --json 2>&1)"
if jq -e '.workers[] | select(.name == "vibe") | .windows[]
    | select(.kind == "monthly")
    | .used == 3.5 and .limit == 150 and (.manual | not)
      and (.note | test("handoff runs only"))' <<<"$cj" >/dev/null 2>&1; then
  printf 'ok   %s\n' "without a typed figure the machine ledger is summed"
  PASS=$((PASS + 1))
else
  printf 'FAIL without a typed figure the machine ledger is summed\n'
  jq -c '.workers[] | select(.name == "vibe")' <<<"$cj" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A run writes that ledger, which is what makes the sum possible at all.
rm -f "$ledger"
crepo="$(new_repo)"
cbrief="$(write_brief "true")"
set +e
(cd "$crepo" && XDG_STATE_HOME="$cstate" FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" --worker agy "$cbrief" >"$crepo/out.txt" 2>&1)
rc_led=$?
set -e
if [[ "$rc_led" -eq 0 && -f "$ledger" ]] &&
  jq -Rn --arg repo "$crepo" '[inputs | select(length > 0) | split(",")
    | select(.[1] == $repo)] | length > 0' <"$ledger" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a run appends to the machine ledger"
  PASS=$((PASS + 1))
else
  printf 'FAIL a run appends to the machine ledger: exit %s\n' "$rc_led"
  sed 's/^/    /' "$crepo/out.txt" 2>/dev/null | tail -5
  cat "$ledger" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The bar reaches the screen for a subscription too: $3.50 of $150 spent through
# vibe leaves 97.67%, which the bar draws as 98% left.
printf '%s,%s,vibe,mistral,default,3.5,1000,PASS\n' \
  "$(date -u +%Y-%m-01T00:00:01Z)" "$cdir" >>"$ledger"
cout="$(cd "$cdir" && HANDOFF_ASCII=1 XDG_CONFIG_HOME="$cmcfg" XDG_STATE_HOME="$cstate" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump overview 2>&1)"
if grep -qF "monthly" <<<"$cout" && grep -qF "98%" <<<"$cout"; then
  printf 'ok   %s\n' "tui draws the monthly credits bar"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui draws the monthly credits bar\n'
  printf '%s\n' "$cout" | sed -n '/QUOTA/,/USAGE/p' | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if command -v script >/dev/null 2>&1; then
  out="$(printf 'q' | TERM=xterm-256color timeout 30 script -qec \
    "$ROOT/bin/handoff-tui" /dev/null 2>&1 | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF "handoff " <<<"$out" && ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "tui runs under a pty"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui runs under a pty\n'
    printf '%s\n' "$out" | tail -20 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
  # Keys that act (doctor, prune) must not crash either.
  out="$(printf 'dpq' | TERM=xterm-256color timeout 40 script -qec \
    "$ROOT/bin/handoff-tui" /dev/null 2>&1 | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "tui actions do not crash"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui actions do not crash\n'
    printf '%s\n' "$out" | tail -20 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi

  # Run on its own, this file has no config repo from 150-config.sh; make the same one.
  if [[ -z "${cfg_dir:-}" ]]; then
    cfg_dir="$(new_repo)"
    (cd "$cfg_dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config add-worker vibe --model m1 >/dev/null 2>&1) || true
  fi
  # The Workers tab acts through the core, so its result lives in the config:
  # d opens the default chooser (k to the top is agy, enter sets it), e disables it.
  (cd "$cfg_dir" && "$HANDOFF" config set default_worker vibe >/dev/null 2>&1)
  out="$(printf '2dkkkkkk\req' | PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 40 \
    script -qec "cd '$cfg_dir' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if jq -e '.default_worker == "agy" and .workers.agy.enabled == false' \
    "$cfg_dir/.handoff.json" >/dev/null 2>&1 && ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "tui workers tab writes through the core"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui workers tab writes through the core\n'
    printf '%s\n' "$out" | tail -20 | sed 's/^/    /'
    sed 's/^/    /' "$cfg_dir/.handoff.json"
    FAIL=$((FAIL + 1))
  fi
  (cd "$cfg_dir" && "$HANDOFF" config enable agy >/dev/null 2>&1)

  # The Run view's gate: reaching the confirmation screen and answering n must
  # leave no worktree and no usage row. This is the test that proves a run
  # cannot start by accident from the UI.
  # Run on its own, this file has no repo from 160-run-view.sh; make the same one.
  [[ -n "${run_brief:-}" ]] || run_brief="$(write_brief 'test -f hello.txt')"
  if [[ -z "${run_dir:-}" ]]; then
    run_dir="$(new_repo)"
    mkdir -p "$run_dir/.handoff"
    cp "$run_brief" "$run_dir/.handoff/task.md"
  fi
  rm -rf "$run_dir/.handoff/worktrees" "$run_dir/.handoff/usage.csv"
  out="$(printf '4\rnq' | PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 40 \
    script -qec "cd '$run_dir' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF "CONFIRM" <<<"$out" &&
    grep -qF "handoff .handoff/task.md" <<<"$out" &&
    grep -qF "cancelled" <<<"$out" &&
    [[ ! -f "$run_dir/.handoff/usage.csv" && ! -d "$run_dir/.handoff/worktrees" ]]; then
    printf 'ok   %s\n' "tui run confirm gate refuses to spend"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui run confirm gate refuses to spend\n'
    printf '%s\n' "$out" | tail -30 | sed 's/^/    /'
    ls "$run_dir/.handoff" | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi

  # And y must run the real core to completion, streaming its report and then
  # reloading status (the usage row is the proof, not the word PASS on screen).
  out="$( (printf '4\ry'; sleep 8; printf 'q') | PATH="$FAKE_BIN:$PATH" \
    TERM=xterm-256color timeout 90 \
    script -qec "cd '$run_dir' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF "PASS" <<<"$out" && ! grep -q "Traceback" <<<"$out" &&
    grep -q ",PASS," "$run_dir/.handoff/usage.csv"; then
    printf 'ok   %s\n' "tui run goes through the core"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui run goes through the core\n'
    printf '%s\n' "$out" | tail -30 | sed 's/^/    /'
    sed 's/^/    /' "$run_dir/.handoff/usage.csv" 2>/dev/null
    FAIL=$((FAIL + 1))
  fi

  # The Run tab's sweep gate: b on a brief, enter asks the core to plan
  # every combination, and cancelling must leave no sweep and no usage row. Only
  # the two fake workers are enabled here, so nothing real can be started.
  pty_bench="$(new_repo)"
  mkdir -p "$pty_bench/.handoff"
  cp "$run_brief" "$pty_bench/.handoff/task.md"
  set_config "$pty_bench" '.workers.claude = {"enabled": false}
    | .workers.codex = {"enabled": false}
    | .workers.copilot = {"enabled": false}
    | .workers.opencode = {"enabled": false}'
  out="$(printf '4b\rqq' | PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 40 \
    script -qec "cd '$pty_bench' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF "handoff benchmark .handoff/task.md --workers agy,vibe" <<<"$out" &&
    grep -qF "every sample is a real run" <<<"$out" &&
    grep -qF "cancelled" <<<"$out" &&
    [[ ! -e "$pty_bench/.handoff/benchmarks" && ! -f "$pty_bench/.handoff/usage.csv" ]]; then
    printf 'ok   %s\n' "tui sweep gate refuses to spend"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui sweep gate refuses to spend\n'
    printf '%s\n' "$out" | tail -30 | sed 's/^/    /'
    ls "$pty_bench/.handoff" | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi

  # And y runs the sweep through the core: two stored samples, two usage rows,
  # and no traceback.
  out="$( (printf '4b\r'; sleep 2; printf 'y'; sleep 8; printf 'q') | \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 90 \
    script -qec "cd '$pty_bench' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  pty_bench_id="$(ls -1 "$pty_bench/.handoff/benchmarks" 2>/dev/null | head -1)"
  if grep -qF "SWEEPING" <<<"$out" && [[ -n "$pty_bench_id" ]] &&
    [[ "$(ls -1 "$pty_bench/.handoff/benchmarks/$pty_bench_id/runs"/*.json 2>/dev/null | wc -l)" == "2" ]] &&
    [[ "$(awk -F, 'NR > 1 && $2 ~ /bench-/ { n++ } END { print n + 0 }' \
      "$pty_bench/.handoff/usage.csv")" == "2" ]] &&
    ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "tui sweep goes through the core"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui sweep goes through the core\n'
    printf '%s\n' "$out" | tail -30 | sed 's/^/    /'
    ls "$pty_bench/.handoff" | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi

  # The first run of `handoff` on a terminal: a machine that has never been set
  # up meets the setup screen before the interface (§5), and the interface
  # follows — in the same window, so q leaves the screen and the second q leaves
  # the interface. "setup closed" is the message the interface draws once it has
  # the terminal back, which is the proof that it carried on rather than a
  # second curses session being opened.
  pty_first="$(new_repo)"
  pty_first_home="$pty_first/.home"
  out="$( (printf 'q'; sleep 3; printf 'q') | \
    XDG_CONFIG_HOME="$pty_first_home/config" XDG_CACHE_HOME="$pty_first_home/cache" \
    XDG_STATE_HOME="$pty_first_home/state" HANDOFF_QUOTA_MODE=local \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 60 \
    script -qec "cd '$pty_first' && '$ROOT/bin/handoff'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF 'SETUP' <<<"$out" &&
    grep -qF '1 Environment' <<<"$out" &&
    grep -qF 'nothing is written until the review stage' <<<"$out" &&
    grep -qF 'setup closed' <<<"$out" &&
    grep -qF 'w setup' <<<"$out" &&
    grep -qF '6 Planned' <<<"$out" &&
    ! grep -qF '7 Settings' <<<"$out" &&
    [[ -f "$pty_first/.handoff.json" ]] &&
    ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "the first run meets the wizard before the interface"
    PASS=$((PASS + 1))
  else
    printf 'FAIL the first run meets the wizard before the interface\n'
    printf '%s\n' "$out" | tail -30 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi

  # `handoff-tui --setup` is the wizard and nothing else: one q and the program
  # is gone, with no interface frame behind it (that is what a first run uses
  # --first-run for).
  pty_only="$(new_repo)"
  pty_only_home="$pty_only/.home"
  out="$(printf 'q' | \
    XDG_CONFIG_HOME="$pty_only_home/config" XDG_CACHE_HOME="$pty_only_home/cache" \
    XDG_STATE_HOME="$pty_only_home/state" HANDOFF_QUOTA_MODE=local \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 60 \
    script -qec "cd '$pty_only' && '$ROOT/bin/handoff-tui' --setup" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF '1 Environment' <<<"$out" &&
    ! grep -qF 'setup closed' <<<"$out" &&
    ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "handoff-tui --setup is the wizard alone"
    PASS=$((PASS + 1))
  else
    printf 'FAIL handoff-tui --setup is the wizard alone\n'
    printf '%s\n' "$out" | tail -30 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi

  # `w` opens the setup screen from any view (6 is the last one now that the
  # settings tab is gone), and q comes back to where the screen was. The
  # interview is a form here, not a line of questions.
  pty_wiz="$(new_repo)"
  pty_wiz_home="$pty_wiz/.home"
  out="$( (printf '6'; sleep 1; printf 'w'; sleep 2; printf 'q'; sleep 2; printf 'q') | \
    XDG_CONFIG_HOME="$pty_wiz_home/config" XDG_CACHE_HOME="$pty_wiz_home/cache" \
    XDG_STATE_HOME="$pty_wiz_home/state" HANDOFF_QUOTA_MODE=local \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 90 \
    script -qec "cd '$pty_wiz' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  # No grep for the header word here: the screen redraws on top of the frame
  # that was already there, so the terminal diff can carry only the tail of it.
  if grep -qF '1 Environment' <<<"$out" &&
    grep -qF 'setup closed' <<<"$out" &&
    grep -qF 'w setup' <<<"$out" &&
    ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "w opens the setup screen and q comes back"
    PASS=$((PASS + 1))
  else
    printf 'FAIL w opens the setup screen and q comes back\n'
    printf '%s\n' "$out" | tail -40 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi

  # W keeps the line-based interview for anyone who prefers typing answers, from
  # the same view.
  out="$( (printf '6'; sleep 1; printf 'W'; sleep 2; printf 'q\r'; sleep 2; printf 'q') | \
    XDG_CONFIG_HOME="$pty_wiz_home/config" XDG_CACHE_HOME="$pty_wiz_home/cache" \
    XDG_STATE_HOME="$pty_wiz_home/state" HANDOFF_QUOTA_MODE=local \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 90 \
    script -qec "cd '$pty_wiz' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  if grep -qF '1/7  what this machine has' <<<"$out" &&
    ! grep -q "Traceback" <<<"$out"; then
    printf 'ok   %s\n' "W hands the terminal to the line-based wizard"
    PASS=$((PASS + 1))
  else
    printf 'FAIL W hands the terminal to the line-based wizard\n'
    printf '%s\n' "$out" | tail -40 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
else
  printf 'skip tui pty tests (no script(1))\n'
fi

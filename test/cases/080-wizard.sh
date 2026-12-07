# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: the setup wizard -------------------------------------------------
# §5: one question at a time, every answer written through `handoff config` as it
# is given. The wizard runs here through --wizard, which is the same code path a
# terminal takes; stdin is a pipe, so the answers below are the only input.
wiz_repo="$(mktemp -d)"
TMPDIRS+=("$wiz_repo")
git -C "$wiz_repo" init -q
git -C "$wiz_repo" config user.email test@example.com
git -C "$wiz_repo" config user.name Test
printf 'hello\n' >"$wiz_repo/hello.txt"
printf '.handoff/\n' >"$wiz_repo/.gitignore"
git -C "$wiz_repo" add .
git -C "$wiz_repo" commit -qm init
wiz_home="$wiz_repo/.home"
mkdir -p "$wiz_home/bin"
# agy's allowance is only readable through this helper, and its absence is a
# question about installing it — which needs npm. A fake that answers keeps this
# case about the wizard, not about what this machine happens to have installed.
cat >"$wiz_home/bin/antigravity-usage" <<'SH'
#!/usr/bin/env bash
printf '%s\n' '{"timestamp":"2026-12-03T00:00:00Z","method":"local","email":"a@b.c",
"promptCredits":{"available":true,"monthly":100,"usedPercentage":0.4,"remainingPercentage":0.6},
"models":[]}'
SH
chmod +x "$wiz_home/bin/antigravity-usage"
# The case expects every adapter on PATH, a runner has none and a dev machine has
# the real ones, so the case brings its own.
for wiz_fake in codex copilot opencode; do
  cat >"$wiz_home/bin/$wiz_fake" <<SH
#!/usr/bin/env bash
echo "fake $wiz_fake 1.0"
SH
  chmod +x "$wiz_home/bin/$wiz_fake"
done
wiz_path="$wiz_home/bin:$FAKE_BIN:/usr/bin:/bin"
# The reference rate comes from a fixture: a test may not depend on the network,
# and the point here is what the wizard does with the number it is given.
cat >"$wiz_home/ecb.xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<Cube>
 <Cube time='2026-12-01'>
  <Cube currency='USD' rate='1.25'/>
  <Cube currency='CAD' rate='1.75'/>
 </Cube>
</Cube>
XML
wiz_env() {
  printf '%s\n' "XDG_CONFIG_HOME=$wiz_home/config" "XDG_CACHE_HOME=$wiz_home/cache" \
    "XDG_STATE_HOME=$wiz_home/state" "HANDOFF_QUOTA_MODE=local" \
    "HANDOFF_ANTIGRAVITY_USAGE=$wiz_home/bin/antigravity-usage" \
    "HANDOFF_FX_URL=file://$wiz_home/ecb.xml" "PATH=$wiz_path"
}
# The answers, in the order the questions come: every adapter on PATH (agy,
# claude, codex, copilot, opencode, vibe), each model, then the defaults, then
# the allowance copilot is on, then the paths a run may not touch.
# The model question differs per CLI now: agy can be asked for its list, so the
# answer is numbers (1,2) and then which one is the default; the rest have no
# listing command and take ids (or nothing). Everything else is unchanged.
wiz_answers="$(printf '%s\n' \
  y 1,2 2 \
  y '' \
  n \
  y copilot-1 \
  n \
  y '' \
  copilot 200 0 \
  CAD 1.37 \
  '' '' 25 5 10 \
  '' \
  'secret/, vendor' .env 'wf/')"
set +e
(cd "$wiz_repo" && env $(wiz_env) "$HANDOFF" init --wizard <<<"$wiz_answers" >"$wiz_repo/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.default_worker == "copilot"
    and .forbidden == ["secret/", "vendor"] and .refuse_if_exists == [".env"]
    and .branch_prefix == "wf/"
    and .workers.agy.models == ["fake-high", "fake-low"] and .workers.agy.default == "fake-low"
    and .workers.copilot.models == ["copilot-1"] and .workers.copilot.default == "copilot-1"
    and .workers.codex.enabled == false and .workers.opencode.enabled == false
    and .timeouts.worker == 200' "$wiz_repo/.handoff.json" >/dev/null 2>&1 &&
  jq -e '.credits.copilot.monthly_usd == 25 and .credits.copilot.used_usd == 5
    and .credits.copilot.reset_day == 10
    and .currency.code == "CAD" and .currency.per_usd == 1.37
    and (.setup.completed_at | length) > 0' \
    "$wiz_home/config/handoff/config.json" >/dev/null 2>&1 &&
  grep -qF '7/7  checking it' "$wiz_repo/out.txt" &&
  grep -qF 'wrote    config --user set setup.completed_at' "$wiz_repo/out.txt"; then
  printf 'ok   %s\n' "the wizard writes what it asks"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard writes what it asks: exit %s\n' "$rc"
  sed 's/^/    /' "$wiz_repo/out.txt" | tail -25
  jq -c . "$wiz_repo/.handoff.json" 2>/dev/null | sed 's/^/    /'
  jq -c . "$wiz_home/config/handoff/config.json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# claude is not only the reviewer: step 2 says it can take an edit as a worker,
# so nobody has to find that out from the config reference.
if grep -qF 'claude can also do the edit as a worker' "$wiz_repo/out.txt"; then
  printf 'ok   %s\n' "the wizard says claude can be a worker"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard says claude can be a worker\n'
  sed -n '/claude code/,/plugin:/p' "$wiz_repo/out.txt" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The same wizard again, keeping every answer: nothing in the config moves, and
# the run says so instead of rewriting it.
wiz_before="$(sha256sum "$wiz_repo/.handoff.json" | awk '{print $1}')"
# Forty empty lines: every question keeps its current value. A file, not `yes |
# head` (pipefail would report the killed `yes`) and not a here-string (a command
# substitution strips the newlines).
wiz_keep="$wiz_repo/keep.txt"
printf '\n%.0s' {1..40} >"$wiz_keep"
set +e
(cd "$wiz_repo" && env $(wiz_env) "$HANDOFF" init --wizard <"$wiz_keep" \
  >"$wiz_repo/again.txt" 2>&1)
rc=$?
set -e
wiz_after="$(sha256sum "$wiz_repo/.handoff.json" | awk '{print $1}')"
if [[ "$rc" -eq 0 && "$wiz_before" == "$wiz_after" ]] &&
  grep -qF 'kept     default_worker = copilot' "$wiz_repo/again.txt" &&
  grep -qF 'kept     forbidden = secret/, vendor' "$wiz_repo/again.txt" &&
  ! grep -qE 'wrote    config set (default_worker|forbidden|timeouts)' "$wiz_repo/again.txt"; then
  printf 'ok   %s\n' "the wizard keeps every answer on a second run"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard keeps every answer on a second run: exit %s\n' "$rc"
  grep -E '^(  wrote|  kept|  skipped|  failed)' "$wiz_repo/again.txt" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# `q` stops where it was asked: what is already written stays, and the machine
# is not marked as set up.
wiz_q="$(mktemp -d)"
TMPDIRS+=("$wiz_q")
git -C "$wiz_q" init -q
git -C "$wiz_q" config user.email test@example.com
git -C "$wiz_q" config user.name Test
printf 'hello\n' >"$wiz_q/hello.txt"
git -C "$wiz_q" add .
git -C "$wiz_q" commit -qm init
set +e
(cd "$wiz_q" && printf '%s\n' y 1 q | \
  XDG_CONFIG_HOME="$wiz_q/config" XDG_CACHE_HOME="$wiz_q/cache" \
  XDG_STATE_HOME="$wiz_q/state" HANDOFF_QUOTA_MODE=local PATH="$wiz_path" \
  "$HANDOFF" init --wizard >"$wiz_q/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF 'stopped: what is written stays written' "$wiz_q/out.txt" &&
  [[ -f "$wiz_q/.handoff.json" ]] &&
  [[ "$(jq -r '.workers.agy.default // ""' "$wiz_q/.handoff.json")" == "fake-high" ]] &&
  { [[ ! -f "$wiz_q/config/handoff/config.json" ]] ||
    [[ -z "$(jq -r '.setup.completed_at // ""' "$wiz_q/config/handoff/config.json")" ]]; }; then
  printf 'ok   %s\n' "the wizard stops at q and keeps what it wrote"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard stops at q and keeps what it wrote: exit %s\n' "$rc"
  sed 's/^/    /' "$wiz_q/out.txt" | tail -20
  FAIL=$((FAIL + 1))
fi

# The rate question offers the fetched number, so the answer to "how many CAD per
# USD" is already filled in: pressing enter takes it, and the machine file says
# the number came from the reference table rather than from a person.
printf '%s\n' '' '' '' '' '' '' '' '' '' '' '' '' '' CAD '' '' '' '' '' '' '' \
  >"$wiz_repo/rate.txt"
set +e
(cd "$wiz_repo" && env $(wiz_env) "$HANDOFF" init --wizard <"$wiz_repo/rate.txt" \
  >"$wiz_repo/rate-out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF '= 1 USD = 1.4 CAD' "$wiz_repo/rate-out.txt" &&
  jq -e '.currency.code == "CAD" and .currency.per_usd == 1.4
    and .currency.source == "ecb"' \
    "$wiz_home/config/handoff/config.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "the wizard offers the fetched rate, and enter takes it"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard offers the fetched rate, and enter takes it: exit %s\n' "$rc"
  grep -E '1 USD|how many' "$wiz_repo/rate-out.txt" | sed 's/^/    /' | head -4
  jq -c '.currency' "$wiz_home/config/handoff/config.json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# --json puts one object on stdout and the questions on stderr, so a caller can
# read the result without reading the interview.
set +e
(cd "$wiz_repo" && env $(wiz_env) "$HANDOFF" init --wizard --json <"$wiz_keep" \
  >"$wiz_repo/json.txt" 2>/dev/null)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '(.setup.state | startswith("done")) and (.setup.completed_at | length) > 0
    and .doctor.checked == true and .doctor.failed == 0
    and (.wrote | map(select(startswith("config --user set setup.completed_at"))) | length) == 1
    and .repo == "'"$wiz_repo"'"' "$wiz_repo/json.txt" >/dev/null 2>&1; then
  printf 'ok   %s\n' "the wizard reports itself as one object"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard reports itself as one object: exit %s\n' "$rc"
  sed 's/^/    /' "$wiz_repo/json.txt" | tail -10
  FAIL=$((FAIL + 1))
fi

# Outside a repository there is no per-repo file to write, so the answers land in
# the machine file and the repo half is skipped rather than invented.
wiz_nr="$(mktemp -d)"
TMPDIRS+=("$wiz_nr")
set +e
(cd "$wiz_nr" && printf '%s\n' n n n n n y '' vibe '' '' '' '' | \
  XDG_CONFIG_HOME="$wiz_nr/config" XDG_CACHE_HOME="$wiz_nr/cache" \
  XDG_STATE_HOME="$wiz_nr/state" HANDOFF_QUOTA_MODE=local PATH="$wiz_path" \
  "$HANDOFF" init --wizard >"$wiz_nr/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.default_worker == "vibe" and (.workers | has("vibe"))
    and .workers.claude.enabled == false
    and (.setup.completed_at | length) > 0' \
    "$wiz_nr/config/handoff/config.json" >/dev/null 2>&1 &&
  grep -qF 'not in a git repository' "$wiz_nr/out.txt" &&
  [[ ! -f "$wiz_nr/.handoff.json" ]]; then
  printf 'ok   %s\n' "without a repository the wizard writes the machine file"
  PASS=$((PASS + 1))
else
  printf 'FAIL without a repository the wizard writes the machine file: exit %s\n' "$rc"
  sed 's/^/    /' "$wiz_nr/out.txt" | tail -20
  FAIL=$((FAIL + 1))
fi

# The model question is answered from a list when the CLI can be asked, and the
# default is picked from what was chosen - not typed from memory. A CLI with no
# listing command gets its adapter's instructions instead of a guess.
wiz_models="$(mktemp -d)"
TMPDIRS+=("$wiz_models")
git -C "$wiz_models" init -q
git -C "$wiz_models" config user.email test@example.com
git -C "$wiz_models" config user.name Test
printf 'hello\n' >"$wiz_models/hello.txt"
printf '.handoff/\n' >"$wiz_models/.gitignore"
git -C "$wiz_models" add .
git -C "$wiz_models" commit -qm init
# agy: use it, pick 1 and 2, default 2. Everything else off, then vibe with ids.
printf '%s\n' y '1,2' 2 n n n n y 'mistral-large-4-0' vibe \
  '' '' '' '' '' '' >"$wiz_models/answers.txt"
set +e
(cd "$wiz_models" && XDG_CONFIG_HOME="$wiz_models/config" XDG_CACHE_HOME="$wiz_models/cache" \
  XDG_STATE_HOME="$wiz_models/state" HANDOFF_QUOTA_MODE=local \
  HANDOFF_ANTIGRAVITY_USAGE="$wiz_home/bin/antigravity-usage" PATH="$wiz_path" \
  "$HANDOFF" init --wizard <"$wiz_models/answers.txt" >"$wiz_models/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF 'agy offers 2 model(s):' "$wiz_models/out.txt" &&
  grep -qF '1. fake-high' "$wiz_models/out.txt" &&
  grep -qF '2. fake-low' "$wiz_models/out.txt" &&
  grep -qF 'which one should a run use by default?' "$wiz_models/out.txt" &&
  grep -qF 'handoff cannot ask vibe for its models' "$wiz_models/out.txt" &&
  grep -qF 'workers.vibe.default <alias>' "$wiz_models/out.txt" &&
  jq -e '.workers.agy.models == ["fake-high", "fake-low"]
    and .workers.agy.default == "fake-low"
    and .workers.vibe.models == ["mistral-large-4-0"]
    and .workers.vibe.default == "mistral-large-4-0"' \
    "$wiz_models/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "the wizard picks models from the list, or prints how"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard picks models from the list, or prints how: exit %s\n' "$rc"
  sed -n '/3\/7/,/4\/7/p' "$wiz_models/out.txt" | sed 's/^/    /' | head -20
  jq -c '.workers' "$wiz_models/.handoff.json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A number that is not on the list is asked again, then the configured value is
# kept. Silently reading "9" as something else would be worse than asking twice.
before_models="$(sha256sum "$wiz_models/.handoff.json" | awk '{print $1}')"
# Three bad numbers at the agy question, then every other answer empty, so the
# only thing this run could change is what the bad input would have set.
printf '%s\n' '' 9 9 9 '' '' '' '' '' '' '' '' '' '' '' '' '' '' '' '' '' '' \
  >"$wiz_models/bad.txt"
set +e
(cd "$wiz_models" && XDG_CONFIG_HOME="$wiz_models/config" XDG_CACHE_HOME="$wiz_models/cache" \
  XDG_STATE_HOME="$wiz_models/state" HANDOFF_QUOTA_MODE=local \
  HANDOFF_ANTIGRAVITY_USAGE="$wiz_home/bin/antigravity-usage" PATH="$wiz_path" \
  "$HANDOFF" init --wizard <"$wiz_models/bad.txt" >"$wiz_models/bad-out.txt" 2>&1)
rc=$?
set -e
after_models="$(sha256sum "$wiz_models/.handoff.json" | awk '{print $1}')"
if [[ "$rc" -eq 0 ]] &&
  [[ "$(grep -o 'enter numbers from 1 to 2' "$wiz_models/bad-out.txt" | wc -l | tr -d ' ')" -eq 2 ]] &&
  grep -qF 'not a number on that list; kept fake-low' "$wiz_models/bad-out.txt" &&
  [[ "$before_models" == "$after_models" ]]; then
  printf 'ok   %s\n' "the wizard re-asks a number that is not on the list"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard re-asks a number that is not on the list: exit %s\n' "$rc"
  grep -E 'enter numbers|not a number' "$wiz_models/bad-out.txt" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A required check that fails must not leave a machine that claims to be set up.
# The config here already breaks doctor's continue-rounds check (the fake vibe
# has no --help, so the resume token cannot be verified) and every empty answer
# keeps it: the wizard walks to the end, doctor refuses, and the mark stays off.
wiz_bad="$(mktemp -d)"
TMPDIRS+=("$wiz_bad")
git -C "$wiz_bad" init -q
git -C "$wiz_bad" config user.email test@example.com
git -C "$wiz_bad" config user.name Test
printf 'hello\n' >"$wiz_bad/hello.txt"
printf '.handoff/\n' >"$wiz_bad/.gitignore"
cat >"$wiz_bad/.handoff.json" <<'JSON'
{
  "forbidden": [".handoff.json"],
  "refuse_if_exists": [],
  "branch_prefix": "handoff/",
  "default_worker": "vibe",
  "workers": { "vibe": { "default": "fake-model" } },
  "timeouts": { "worker": 420, "accept": 600 },
  "continue": { "rounds": 2 }
}
JSON
git -C "$wiz_bad" add .
git -C "$wiz_bad" commit -qm init
printf '\n%.0s' {1..60} >"$wiz_bad/keep.txt"
set +e
(cd "$wiz_bad" && XDG_CONFIG_HOME="$wiz_bad/config" XDG_CACHE_HOME="$wiz_bad/cache" \
  XDG_STATE_HOME="$wiz_bad/state" HANDOFF_QUOTA_MODE=local \
  HANDOFF_ANTIGRAVITY_USAGE="$wiz_home/bin/antigravity-usage" PATH="$wiz_path" \
  "$HANDOFF" init --wizard <"$wiz_bad/keep.txt" >"$wiz_bad/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] &&
  grep -qF '7/7  checking it' "$wiz_bad/out.txt" &&
  grep -qF 'continue rounds' "$wiz_bad/out.txt" &&
  grep -qF 'setup: incomplete' "$wiz_bad/out.txt" &&
  { [[ ! -f "$wiz_bad/config/handoff/config.json" ]] ||
    [[ -z "$(jq -r '.setup.completed_at // ""' "$wiz_bad/config/handoff/config.json")" ]]; } &&
  [[ "$(jq -r '.continue.rounds // 0' "$wiz_bad/.handoff.json")" == "2" ]]; then
  printf 'ok   %s\n' "the wizard refuses to mark setup when a required check fails"
  PASS=$((PASS + 1))
else
  printf 'FAIL the wizard refuses to mark setup when a required check fails: exit %s\n' "$rc"
  sed 's/^/    /' "$wiz_bad/out.txt" | tail -14
  jq -c '{setup}' "$wiz_bad/config/handoff/config.json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# ... and the same run says so in one object, with doctor's numbers beside the
# state, so a caller never has to parse the prose.
set +e
(cd "$wiz_bad" && XDG_CONFIG_HOME="$wiz_bad/config2" XDG_CACHE_HOME="$wiz_bad/cache" \
  XDG_STATE_HOME="$wiz_bad/state" HANDOFF_QUOTA_MODE=local \
  HANDOFF_ANTIGRAVITY_USAGE="$wiz_home/bin/antigravity-usage" PATH="$wiz_path" \
  "$HANDOFF" init --wizard --json <"$wiz_bad/keep.txt" >"$wiz_bad/json.txt" 2>/dev/null)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] &&
  jq -e '.setup.state == "incomplete" and .setup.completed_at == null
    and .doctor.checked == true and .doctor.failed > 0' "$wiz_bad/json.txt" >/dev/null 2>&1; then
  printf 'ok   %s\n' "an incomplete setup reports itself as one object"
  PASS=$((PASS + 1))
else
  printf 'FAIL an incomplete setup reports itself as one object: exit %s\n' "$rc"
  tail -3 "$wiz_bad/json.txt" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The two keys the wizard needs and the config never had: a list of paths, and a
# refusal of an absolute one (a prefix match against repo-relative writes could
# never match it, so writing it would be a lie).
if (cd "$wiz_repo" && "$HANDOFF" config set forbidden "a/, b c" >/dev/null 2>&1) &&
  jq -e '.forbidden == ["a/", "b", "c"]' "$wiz_repo/.handoff.json" >/dev/null 2>&1 &&
  (cd "$wiz_repo" && "$HANDOFF" config set refuse_if_exists "data/" >/dev/null 2>&1) &&
  jq -e '.refuse_if_exists == ["data/"]' "$wiz_repo/.handoff.json" >/dev/null 2>&1 &&
  (cd "$wiz_repo" && "$HANDOFF" config set forbidden "" >/dev/null 2>&1) &&
  jq -e '.forbidden == [".handoff.json"]' "$wiz_repo/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "config writes forbidden and refuse_if_exists"
  PASS=$((PASS + 1))
else
  printf 'FAIL config writes forbidden and refuse_if_exists\n'
  jq -c '{forbidden, refuse_if_exists}' "$wiz_repo/.handoff.json" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi
set +e
(cd "$wiz_repo" && "$HANDOFF" config set forbidden "/etc" >"$wiz_repo/abs.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF 'paths relative to the repo root' "$wiz_repo/abs.txt"; then
  printf 'ok   %s\n' "config refuses an absolute forbidden path"
  PASS=$((PASS + 1))
else
  printf 'FAIL config refuses an absolute forbidden path: exit %s\n' "$rc"
  sed 's/^/    /' "$wiz_repo/abs.txt"
  FAIL=$((FAIL + 1))
fi

# status carries the setup state, so a screen never has to guess it.
if (cd "$wiz_repo" && env $(wiz_env) "$HANDOFF" status --json) |
  jq -e '.setup.completed == true and (.setup.completed_at | length) > 0' >/dev/null 2>&1 &&
  (cd "$wiz_nr" && XDG_CONFIG_HOME="$wiz_nr/none" PATH="$wiz_path" "$HANDOFF" status --json) |
  jq -e '.setup.completed == false
    and (.setup.needs | map(select(startswith("this machine has no config"))) | length) == 1' \
  >/dev/null 2>&1; then
  printf 'ok   %s\n' "status reports whether setup is finished"
  PASS=$((PASS + 1))
else
  printf 'FAIL status reports whether setup is finished\n'
  (cd "$wiz_repo" && env $(wiz_env) "$HANDOFF" status --json) | jq -c .setup | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Two places say what an unfinished setup still wants: Overview names the key,
# and the setup screen's first stage lists the needs themselves.
wiz_over="$(cd "$wiz_nr" && XDG_CONFIG_HOME="$wiz_nr/none" PATH="$wiz_path" \
  "$HANDOFF" tui --dump overview 2>&1)"
# A machine with no config at all, so the setup screen has needs to list: this
# repo's own home is already marked.
wiz_set="$(cd "$wiz_nr" && XDG_CONFIG_HOME="$wiz_nr/none" PATH="$wiz_path" \
  "$HANDOFF" tui --dump setup --stage 1 2>&1)"
if grep -qF 'setup is not finished' <<<"$wiz_over" &&
  grep -qF 'run handoff init' <<<"$wiz_over" &&
  grep -qF 'still to do' <<<"$wiz_set" &&
  grep -qF 'never marked' <<<"$wiz_set"; then
  printf 'ok   %s\n' "the interface says which part of setup is missing"
  PASS=$((PASS + 1))
else
  printf 'FAIL the interface says which part of setup is missing\n'
  sed 's/^/    /' <<<"$wiz_over" | head -12
  sed 's/^/    /' <<<"$wiz_set" | head -12
  FAIL=$((FAIL + 1))
fi

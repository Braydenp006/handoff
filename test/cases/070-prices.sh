# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: prices, and the money you read them in ---------------------------
# A price is typed, never fetched: it carries the day it was typed, and a model a
# configured worker asks for but nobody priced is listed as "not priced" — that
# row is the point of the table. Every output is captured before it is grepped:
# `grep -q` closes the pipe, and pipefail would then report the writer's 141.
price_repo="$(new_repo)"
price_home="$price_repo/.home"
price_env() {
  printf '%s\n' "XDG_CONFIG_HOME=$price_home/config" "XDG_CACHE_HOME=$price_home/cache" \
    "XDG_STATE_HOME=$price_home/state" "HANDOFF_QUOTA_MODE=local" \
    "PATH=$FAKE_BIN:/usr/bin:/bin"
}
price_run() { (cd "$price_repo" && env $(price_env) "$HANDOFF" "$@"); }
price_run config --user set prices.claude-sonnet-4-5.in 3 >/dev/null
price_run config --user set prices.claude-sonnet-4-5.out 15 >/dev/null
price_run config --user set prices.claude-sonnet-4-5.cache_read 0.3 >/dev/null
prices_out="$(price_run prices)"
prices_json="$(price_run prices --json 2>/dev/null)"
if grep -qE '^  claude-sonnet-4-5 +\$3\.00 +\$15\.00 +\$0\.30 +[0-9-]+ +(today|[0-9]+d)$' <<<"$prices_out" &&
  grep -qE '^  fake +not priced' <<<"$prices_out" &&
  jq -e '.currency.code == "USD" and .currency.rate_at == null
    and ([.models[] | select(.model == "claude-sonnet-4-5")][0]
         | .in_usd == 3 and .out_usd == 15 and .cache_read_usd == 0.3
           and (.as_of | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$")))
    and ([.models[] | select(.model == "fake")][0].priced == false)' <<<"$prices_json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "prices lists what is typed and what is missing"
  PASS=$((PASS + 1))
else
  printf 'FAIL prices lists what is typed and what is missing\n'
  sed 's/^/    /' <<<"$prices_out"
  printf '%s\n' "$prices_json" | jq -c '[.models[] | {model, priced}]' 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The estimate is arithmetic on a typed fact: tokens x price, in and out and
# cache read priced separately, and it says whose price and which day.
est_out="$(price_run prices --json --model claude-sonnet-4-5 --tokens 40000,3000 \
  --cache-read 500000 2>/dev/null)"
est_text="$(price_run prices --model claude-sonnet-4-5 --tokens 40000,3000)"
set +e
price_run prices --model fake --tokens 1000,1000 >"$price_repo/unpriced.txt" 2>&1
rc=$?
set -e
if jq -e '.estimate.usd == 0.315 and .estimate.display == "$0.3150"
    and ([.estimate.lines[] | .usd] == [0.12, 0.045, 0.15])' <<<"$est_out" >/dev/null 2>&1 &&
  grep -qE 'estimate: 40,000 in \+ 3,000 out on claude-sonnet-4-5' <<<"$est_text" &&
  [[ "$rc" -eq 3 ]] &&
  grep -qF 'no price is typed for fake' "$price_repo/unpriced.txt"; then
  printf 'ok   %s\n' "prices computes an estimate, and refuses an unpriced model"
  PASS=$((PASS + 1))
else
  printf 'FAIL prices computes an estimate, and refuses an unpriced model (exit %s)\n' "$rc"
  printf '%s\n' "$est_out" | jq -c .estimate 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' "$price_repo/unpriced.txt"
  FAIL=$((FAIL + 1))
fi

# Your own currency is a presentation of those USD numbers: the rate is typed and
# stamped like a price, and with a code but no rate the amounts stay in USD (and
# keep the USD symbol) instead of being converted 1:1.
price_run config --user set currency.code CAD >/dev/null
cad_no_rate="$(price_run prices)"
price_run config --user set currency.per_usd 1.37 >/dev/null
cad_out="$(price_run prices)"
cad_json="$(price_run prices --json --model claude-sonnet-4-5 --tokens 40000,3000 2>/dev/null)"
usd_out="$(price_run prices --usd)"
if grep -qF 'no rate is typed for CAD' <<<"$cad_no_rate" &&
  grep -qE '^  claude-sonnet-4-5 +\$3\.00' <<<"$cad_no_rate" &&
  grep -qE '^  claude-sonnet-4-5 +CA\$4\.11 +CA\$20\.55 +CA\$0\.41' <<<"$cad_out" &&
  jq -e '.currency.code == "CAD" and .currency.per_usd == 1.37
    and (.currency.rate_at | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$"))
    and .estimate.display == "CA$0.2261"' <<<"$cad_json" >/dev/null 2>&1 &&
  grep -qE '^  claude-sonnet-4-5 +\$3\.00' <<<"$usd_out"; then
  printf 'ok   %s\n' "prices converts to the currency you typed, and only then"
  PASS=$((PASS + 1))
else
  printf 'FAIL prices converts to the currency you typed, and only then\n'
  sed 's/^/    /' <<<"$cad_no_rate"
  sed 's/^/    /' <<<"$cad_out"
  printf '%s\n' "$cad_json" | jq -c '{currency, estimate: .estimate.display}' 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The writer guards: a price and a currency are facts about this machine, not
# about a repo, and a code is three letters while a rate is above zero.
set +e
(cd "$price_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config set prices.x.in 3 >"$price_repo/g1.txt" 2>&1)
rc1=$?
(cd "$price_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config --user set currency.code "canadian" >"$price_repo/g2.txt" 2>&1)
rc2=$?
(cd "$price_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config --user set currency.per_usd 0 >"$price_repo/g3.txt" 2>&1)
rc3=$?
set -e
if [[ "$rc1" -eq 3 && "$rc2" -eq 3 && "$rc3" -eq 3 ]] &&
  grep -qF 'is a price for this machine' "$price_repo/g1.txt" &&
  grep -qF 'three-letter code' "$price_repo/g2.txt" &&
  grep -qF 'greater than zero' "$price_repo/g3.txt"; then
  printf 'ok   %s\n' "prices and currency are machine facts, and are validated"
  PASS=$((PASS + 1))
else
  printf 'FAIL prices and currency are machine facts, and are validated: %s %s %s\n' "$rc1" "$rc2" "$rc3"
  sed 's/^/    /' "$price_repo/g1.txt" "$price_repo/g2.txt" "$price_repo/g3.txt"
  FAIL=$((FAIL + 1))
fi

# The screens read it from status, so nothing is guessed: the currency, its age,
# and how many models are priced.
status_out="$(price_run status --json 2>/dev/null)"
# There is no settings view: the read-only facts are the first stage of the
# setup screen, next to the wizard that writes them.
settings_out="$(price_run tui --dump setup --stage 1 --width 120 2>&1)"
if jq -e '.currency.code == "CAD" and .currency.per_usd == 1.37
    and (.currency.rate_at | length) > 0 and .prices.priced == 1' <<<"$status_out" >/dev/null 2>&1 &&
  grep -qF 'CAD at 1.37 per USD' <<<"$settings_out" &&
  grep -qF '1 model(s) priced' <<<"$settings_out"; then
  printf 'ok   %s\n' "status carries the currency, and setup shows it"
  PASS=$((PASS + 1))
else
  printf 'FAIL status carries the currency, and setup shows it\n'
  printf '%s\n' "$status_out" | jq -c '{currency, prices}' 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' <<<"$settings_out" | head -12
  FAIL=$((FAIL + 1))
fi

# An old price says so rather than aging quietly.
price_run config --user set prices.old-model.in 1 >/dev/null
jq '.prices["old-model"].as_of = "2020-01-01"' "$price_home/config/handoff/config.json" \
  >"$price_home/tmp.json" && mv "$price_home/tmp.json" "$price_home/config/handoff/config.json"
old_out="$(price_run prices)"
old_json="$(price_run prices --json 2>/dev/null)"
if grep -qE '^  old-model +.*!' <<<"$old_out" &&
  grep -qF 'older than 90 days' <<<"$old_out" &&
  jq -e '([.models[] | select(.model == "old-model")][0].stale == true)' <<<"$old_json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a stale price is flagged with its age"
  PASS=$((PASS + 1))
else
  printf 'FAIL a stale price is flagged with its age\n'
  sed 's/^/    /' <<<"$old_out"
  FAIL=$((FAIL + 1))
fi

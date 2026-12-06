# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: handoff recommend prints the measured pick ------------------------
# A report JSON written by hand is what the report would print; nothing here
# calls a provider. HANDOFF_RECOMMEND_FROM is the seam that reads that file
# instead of running `handoff-report --global`.
rec_repo="$(new_repo)"
rec_json="$rec_repo/report.json"
cat >"$rec_json" <<'JSON'
{
  "picks": [
    {"category": "api", "model": "vibe:mistral-large", "runs": 6,
     "pass_rate": 1, "median_s": 42, "reason": "100% of 6 runs"},
    {"category": "tests", "model": "agy:gemini-2.5-pro", "runs": 5,
     "pass_rate": 0.8, "median_s": 30, "reason": "80% of 5 runs"}
  ]
}
JSON
rec_home="$rec_repo/cfg-home"

# Before anything is routed, both rows print and each one carries the command
# that would route its pick.
rec_before="$(cd "$rec_repo" && HANDOFF_RECOMMEND_FROM="$rec_json" \
  "$HANDOFF" recommend 2>&1)"
rec_api_before="$(grep -E '^api ' <<<"$rec_before")"
rec_tests_before="$(grep -E '^tests ' <<<"$rec_before")"
if grep -qF 'routed: -' <<<"$rec_api_before" &&
  grep -qF 'routed: -' <<<"$rec_tests_before" &&
  grep -qF 'to use it: handoff config --user set routing.api vibe:mistral-large' <<<"$rec_before" &&
  grep -qF 'to use it: handoff config --user set routing.tests agy:gemini-2.5-pro' <<<"$rec_before" &&
  grep -qxF 'A pick is a suggestion; nothing is routed until you run the command.' <<<"$rec_before"; then
  printf 'ok   %s\n' "recommend prints both picks and the command that would route each"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "recommend prints both picks and the command that would route each"
  sed 's/^/    /' <<<"$rec_before" | head -20
  FAIL=$((FAIL + 1))
fi

# Once the pick is routed, that row says so and no longer offers the command.
(cd "$rec_repo" && XDG_CONFIG_HOME="$rec_home" \
  "$HANDOFF" config --user set routing.api vibe:mistral-large >/dev/null 2>&1) || true
rec_after="$(cd "$rec_repo" && HANDOFF_RECOMMEND_FROM="$rec_json" \
  XDG_CONFIG_HOME="$rec_home" "$HANDOFF" recommend 2>&1)"
rec_api_after="$(grep -E '^api ' <<<"$rec_after")"
if grep -qF 'routed: vibe:mistral-large' <<<"$rec_api_after" &&
  ! grep -qF 'routing.api' <<<"$rec_after" &&
  grep -qF 'routing.tests' <<<"$rec_after"; then
  printf 'ok   %s\n' "a routed pick shows as routed and offers no command"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "a routed pick shows as routed and offers no command"
  sed 's/^/    /' <<<"$rec_after" | head -20
  FAIL=$((FAIL + 1))
fi

# --category narrows the list, and --json is the machine form of the same pick.
rec_one="$(cd "$rec_repo" && HANDOFF_RECOMMEND_FROM="$rec_json" \
  "$HANDOFF" recommend --category tests --json 2>&1)"
if [[ "$(jq '.recommendations | length' <<<"$rec_one" 2>/dev/null)" == 1 ]] &&
  [[ "$(jq -r '.recommendations[0].category' <<<"$rec_one" 2>/dev/null)" == tests ]] &&
  [[ "$(jq -r '.recommendations[0].pick' <<<"$rec_one" 2>/dev/null)" == agy:gemini-2.5-pro ]]; then
  printf 'ok   %s\n' "recommend --category tests --json is one entry"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "recommend --category tests --json is one entry"
  sed 's/^/    /' <<<"$rec_one" | head -10
  FAIL=$((FAIL + 1))
fi

# Printing a recommendation routes nothing: both config files are unchanged.
cp "$rec_repo/.handoff.json" "$rec_repo/repo.before"
cp "$rec_home/handoff/config.json" "$rec_repo/user.before"
(cd "$rec_repo" && HANDOFF_RECOMMEND_FROM="$rec_json" \
  XDG_CONFIG_HOME="$rec_home" "$HANDOFF" recommend >/dev/null 2>&1) || true
if cmp -s "$rec_repo/repo.before" "$rec_repo/.handoff.json" &&
  cmp -s "$rec_repo/user.before" "$rec_home/handoff/config.json"; then
  printf 'ok   %s\n' "recommend writes no config: nothing is routed by printing it"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "recommend writes no config: nothing is routed by printing it"
  diff "$rec_repo/user.before" "$rec_home/handoff/config.json" | sed 's/^/    /' | head -10
  FAIL=$((FAIL + 1))
fi

# No report data at all is an error, not an empty list.
rec_none_rc=0
rec_none="$(HANDOFF_RECOMMEND_FROM="$rec_repo/missing.json" \
  "$HANDOFF" recommend 2>&1)" || rec_none_rc=$?
if [[ "$rec_none_rc" -eq 3 ]] && grep -qxF 'error: no run data' <<<"$rec_none"; then
  printf 'ok   %s\n' "no report data is error: no run data and exit 3"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "no report data is error: no run data and exit 3"
  sed 's/^/    /' <<<"$rec_none" | head -10
  FAIL=$((FAIL + 1))
fi

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- quota -------------------------------------------------------------------
# Every reading here comes from a file the CLI would have written, or from a fake
# `curl` on PATH. No test touches the network, a real credential or a real quota.

# A PATH directory whose `curl` answers with $FAKE_CURL_BODY and counts calls,
# so the probe mapping and the cache can be tested without a provider.
quota_curl_bin() {
  local dir
  dir="$(mktemp -d)"
  TMPDIRS+=("$dir")
  cat >"$dir/curl" <<'SH'
#!/usr/bin/env bash
if [[ -n "${FAKE_CURL_LOG:-}" ]]; then printf 'call\n' >>"$FAKE_CURL_LOG"; fi
cat "${FAKE_CURL_BODY:?}"
printf '\n%s\n' "${FAKE_CURL_CODE:-200}"
SH
  chmod +x "$dir/curl"
  printf '%s\n' "$dir"
}

# One codex rollout carrying the provider's own rate-limit snapshot: the exact
# fields codex-cli 0.172.0 writes (used_percent, window_minutes, resets_at).
quota_codex_home() {
  local home day
  home="$(mktemp -d)"
  TMPDIRS+=("$home")
  mkdir -p "$home/sessions/2026/12/03"
  cat >"$home/sessions/2026/12/03/rollout-2026-12-03T10-00-00-test.jsonl" <<'JSON'
{"timestamp":"2026-12-03T10:00:00.000Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":37.0,"window_minutes":300,"resets_at":1796310000},"secondary":{"used_percent":88.0,"window_minutes":10080,"resets_at":1796700000}}}}
JSON
  printf '%s\n' "$home"
}

dir="$(new_repo)"
codex_home="$(quota_codex_home)"
qcache="$dir/qcache"

# An offline reading: the 5-hour and weekly windows, from codex's own file.
qjson="$(cd "$dir" && XDG_CACHE_HOME="$qcache" CODEX_HOME="$codex_home" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" quota --json --refresh 2>&1)"
if jq -e '
    (.workers | length) > 0
    and (.workers | map(.name) | index("codex"))
    and (.workers[] | select(.name == "codex")
         | .available and .source == "codex rollout"
           and (.windows | map(.label) | index("5h"))
           and (.windows | map(.label) | index("weekly"))
           and (.windows[] | select(.label == "5h") | .remaining_percentage == 63)
           and (.windows[] | select(.label == "weekly") | .remaining_percentage == 12)
           and (.windows[] | select(.label == "5h") | .resets_at | test("Z$")))
    and (.workers[] | select(.name == "agy") | .available == false and (.reason | length) > 0)' \
  <<<"$qjson" >/dev/null 2>&1; then
  printf 'ok   %s\n' "quota reads codex's own rate limits"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota reads codex'"'"'s own rate limits\n'
  jq -c '.workers[] | {name, available, source, windows}' <<<"$qjson" 2>/dev/null | sed 's/^/    /' ||
    printf '%s\n' "$qjson" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The pace: what this reading projects to at the reset. The arithmetic is the
# point, so the fixture is built from the clock. 20% used with four fifths of a
# 5h window gone projects to 25%, and the reading was taken ten minutes ago, so a
# projection that measured its elapsed time at "now" would come out lower.
quota_pace_home() { # <primary resets in> <secondary resets in>
  local home now
  home="$(mktemp -d)"
  TMPDIRS+=("$home")
  now="$(date -u +%s)"
  mkdir -p "$home/sessions/2026/12/04"
  cat >"$home/sessions/2026/12/04/rollout-2026-12-04T10-00-00-pace.jsonl" <<JSON
{"timestamp":"$(date -u -d "@$((now - 600))" +%Y-%m-%dT%H:%M:%S.000Z)","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":20.0,"window_minutes":300,"resets_at":$((now + $1))},"secondary":{"used_percent":20.0,"window_minutes":10080,"resets_at":$((now + $2))}}}}
JSON
  printf '%s\n' "$home"
}

# primary: one hour left of five, so 4h of 5h elapsed at the reading.
# secondary: 100s of a week elapsed - under 5%, so no rate can be read from it.
pace_home="$(quota_pace_home 3600 604100)"
pacejson="$(cd "$dir" && XDG_CACHE_HOME="$(mktemp -d)" CODEX_HOME="$pace_home" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" quota --json --refresh 2>&1)"
if jq -e '
    (.workers[] | select(.name == "codex")).windows[] | select(.label == "5h")
    | .pace.available and .pace.status == "comfortable"
      # 20% used at 4h of 5h, so 26% projected; a few seconds of slack because
      # the fixture is stamped from the clock and the command runs after it.
      and (.pace.projected_used_pct > 25.9 and .pace.projected_used_pct < 26.3)
      and (.pace.elapsed_s > 13790 and .pace.elapsed_s < 13810)
      and (.pace.elapsed_pct > 76.6 and .pace.elapsed_pct < 77.1)' <<<"$pacejson" >/dev/null 2>&1 &&
  jq -e '
    (.workers[] | select(.name == "codex")).windows[] | select(.label == "weekly")
    | (.pace.available | not) and (.pace.reason | startswith("too early"))' \
    <<<"$pacejson" >/dev/null 2>&1; then
  printf 'ok   %s\n' "quota projects the pace of a reading, and says when it is too early"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota pace projection\n'
  jq -c '.workers[] | select(.name == "codex") | .windows[] | {label, pace}' \
    <<<"$pacejson" 2>/dev/null | sed 's/^/    /' ||
    printf '%s\n' "$pacejson" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A window whose reset has passed and a prepaid balance have no pace to give, and
# each says which of the two it is: a number here would be invented.
rolled_home="$(quota_pace_home -120 604100)"
rolledjson="$(cd "$dir" && XDG_CACHE_HOME="$(mktemp -d)" CODEX_HOME="$rolled_home" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" quota --json --refresh 2>&1)"
if jq -e '
    (.workers[] | select(.name == "codex")).windows[] | select(.label == "5h")
    | (.pace.available | not) and .pace.reason == "this window has rolled over"' \
    <<<"$rolledjson" >/dev/null 2>&1; then
  printf 'ok   %s\n' "quota gives no pace for a window that has rolled over"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota pace on a rolled-over window\n'
  jq -c '.workers[] | select(.name == "codex") | .windows[] | {label, pace}' \
    <<<"$rolledjson" 2>/dev/null | sed 's/^/    /' || printf '%s\n' "$rolledjson" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The table is prose for a human, so the column and the sentence under it are part
# of the interface. Both come from the same JSON, so nothing is computed twice.
pacetext="$(cd "$dir" && XDG_CACHE_HOME="$(mktemp -d)" CODEX_HOME="$pace_home" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" quota --refresh 2>&1)"
if grep -q "PACE" <<<"$pacetext" && grep -qE "26% comfortable" <<<"$pacetext" &&
  grep -qF "a projection, not a forecast" <<<"$pacetext"; then
  printf 'ok   %s\n' "quota text shows the pace column and explains it"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota text pace column\n'
  printf '%s\n' "$pacetext" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The TUI is a view: the number it draws must be the core's, so this asserts the
# same 26% arrives on screen, in its own column, with the legend that decodes it.
pacetsv="$(cd "$dir" && XDG_CACHE_HOME="$(mktemp -d)" CODEX_HOME="$pace_home" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump overview --width 100 2>&1)"
if grep -qE "pace" <<<"$pacetsv" && grep -qE "26%" <<<"$pacetsv" &&
  grep -qF "comfortable" <<<"$pacetsv"; then
  printf 'ok   %s\n' "tui overview shows the pace column"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui overview pace column\n'
  printf '%s\n' "$pacetsv" | sed -n '/QUOTA/,+12p' | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# agy's allowance is reachable through a third-party CLI (antigravity-usage). The
# fake on PATH prints the documented --json shape, so the mapping is tested without
# touching Google, and the percentages are FRACTIONS there: 0.246 is 24.6%.
agbin="$(mktemp -d)"
TMPDIRS+=("$agbin")
cat >"$agbin/antigravity-usage" <<'SH'
#!/usr/bin/env bash
# Assert the invocation the docs give, so a changed argument list fails here
# rather than silently reading nothing in the real world.
[[ "$1" == quota && "$2" == "--json" ]] || {
  echo "unexpected args: $*" >&2
  exit 2
}
cat "${FAKE_AGY_USAGE_JSON:?}"
SH
chmod +x "$agbin/antigravity-usage"
agjson="$(mktemp)"
TMPDIRS+=("$agjson")
cat >"$agjson" <<'JSON'
{"timestamp":"2026-12-03T03:20:00Z","method":"google","email":"me@example.com","planType":"Pro",
 "promptCredits":{"available":3770,"monthly":5000,"usedPercentage":0.246,"remainingPercentage":0.754},
 "models":[{"modelId":"claude-sonnet-4-5","label":"Claude Sonnet 4.5","remainingPercentage":0.62,"isExhausted":false,"resetTime":"2026-12-03T08:10:00Z"},
           {"modelId":"gemini-3-flash","label":"Gemini 3 Flash","remainingPercentage":0.15,"isExhausted":false,"resetTime":"2026-12-03T08:20:00Z"}]}
JSON
agq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" FAKE_AGY_USAGE_JSON="$agjson" \
  HANDOFF_ANTIGRAVITY_USAGE="$agbin/antigravity-usage" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" quota --json --live --worker agy --refresh 2>&1)"
if jq -e '.workers[0] | .available and .source == "antigravity-usage"
    and ([.windows[] | select(.kind == "monthly")] | length) == 1
    and ([.windows[] | select(.label == "plan credits")][0]
         | .used_percentage == 24.6 and .limit == 5000 and .remaining == 3770
           and .unit == "credits" and (.note | test("me@example.com")))
    and ([.windows[] | select(.label == "gemini-3-flash")][0]
         | .used_percentage == 85 and .resets_at == "2026-12-03T08:20:00Z")' \
  <<<"$agq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "agy reads antigravity-usage and converts its fractions"
  PASS=$((PASS + 1))
else
  printf 'FAIL agy reads antigravity-usage and converts its fractions\n'
  jq -c '.workers[0]' <<<"$qjson" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Without the helper it states the command that would fill the gap, rather than
# installing anything or inventing a number.
agq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" \
  HANDOFF_ANTIGRAVITY_USAGE="$agbin/not-installed" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" quota --json --live --worker agy --refresh 2>&1)"
if jq -e '.workers[0] | (.available | not)
    and (.reason | test("npm install -g antigravity-usage"))' <<<"$agq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "agy names the install command when the helper is missing"
  PASS=$((PASS + 1))
else
  printf 'FAIL agy names the install command when the helper is missing\n'
  jq -c '.workers[0]' <<<"$qjson" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# What the helper actually prints on this account's `google` method: no
# promptCredits, no remainingPercentage, only exhaustion and a reset time. The
# helper prints N/A for that state and EXHAUSTED for a spent model, and this
# adapter reads N/A as no usage remaining: 0% left, with the note saying so.
cat >"$agjson" <<'JSON'
{"timestamp":"2026-12-03T04:15:07.510Z","method":"google","email":"me@example.com",
 "models":[{"label":"Gemini 3 Flash","modelId":"gemini-3-flash","isExhausted":false,
            "resetTime":"2026-12-08T13:06:43Z","isAutocompleteOnly":false},
           {"label":"Gemini 3.5 Flash Lite","modelId":"gemini-2.5-flash","isExhausted":false,
            "resetTime":"2026-12-08T13:06:43Z","isAutocompleteOnly":true},
           {"label":"gemini-3.8-flash-tiered","modelId":"gemini-3.8-flash-tiered","isExhausted":false,
            "resetTime":"2026-12-08T13:06:43Z","isAutocompleteOnly":false}]}
JSON
agq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" FAKE_AGY_USAGE_JSON="$agjson" \
  HANDOFF_ANTIGRAVITY_USAGE="$agbin/antigravity-usage" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" quota --json --live --worker agy --refresh 2>&1)"
if jq -e '.workers[0] | .available and (.windows | length) == 1
    and (.windows[0] | .label == "gemini-3-flash" and .used_percentage == 100
         and .remaining_percentage == 0
         and .resets_at == "2026-12-08T13:06:43Z"
         and (.note | test("n/a"))
         # the autocomplete-only model is not one of the three real ones
         and (.note | test("2 model\\(s\\)")))' <<<"$agq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "agy reads n/a as no quota left, at 0% left"
  PASS=$((PASS + 1))
else
  printf 'FAIL agy reads n/a as no quota left, at 0%% left\n'
  jq -c '.workers[0]' <<<"$agq" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# An exhausted model is the one real percentage the helper does publish: it is
# 100% used, and it has to win over a model that still has room.
cat >"$agjson" <<'JSON'
{"timestamp":"2026-12-03T04:15:07.510Z","method":"local","email":"me@example.com",
 "models":[{"modelId":"gemini-3-flash","isExhausted":false,"remainingPercentage":0.62,
            "resetTime":"2026-12-08T13:06:43Z"},
           {"modelId":"gemini-4-hydrogen","isExhausted":true,
            "resetTime":"2026-12-08T13:06:43Z"}]}
JSON
agq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" FAKE_AGY_USAGE_JSON="$agjson" \
  HANDOFF_ANTIGRAVITY_USAGE="$agbin/antigravity-usage" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" quota --json --live --worker agy --refresh 2>&1)"
if jq -e '.workers[0].windows[0] | .label == "gemini-4-hydrogen"
    and .used_percentage == 100 and .remaining_percentage == 0
    and (.note | test("exhausted"))' <<<"$agq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "an exhausted model is the window, at 100%% used"
  PASS=$((PASS + 1))
else
  printf 'FAIL an exhausted model is the window, at 100%% used\n'
  jq -c '.workers[0]' <<<"$agq" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Nothing usable in the answer: one sentence of ours, not jq's error text.
printf '{"timestamp":"2026-12-03T04:15:07.510Z","method":"google","models":[]}\n' >"$agjson"
agq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" FAKE_AGY_USAGE_JSON="$agjson" \
  HANDOFF_ANTIGRAVITY_USAGE="$agbin/antigravity-usage" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" quota --json --live --worker agy --refresh 2>&1)"
if jq -e '.workers[0] | (.available | not)
    and (.reason | test("printed no quota fields"))
    and (.reason | test("jq: error") | not)' <<<"$agq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "an empty answer is our sentence, not jq's"
  PASS=$((PASS + 1))
else
  printf 'FAIL an empty answer is our sentence, not jq (jq error leaked)\n'
  jq -c '.workers[0]' <<<"$agq" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# vibe's plan is readable through Mistral's own billing endpoint, with the key
# Vibe already uses. Its usage_percentage is a PERCENTAGE (4.586 = 4.59%), it is
# read from $VIBE_HOME/.env in dotenv form when the variable is not exported, and
# an unspent pay-as-you-go budget does not get a line of its own.
vhome="$(mktemp -d)"
TMPDIRS+=("$vhome")
printf 'export MISTRAL_API_KEY="fake-mistral-key-not-a-secret"\r\n' >"$vhome/.env"
vbody="$(mktemp)"
TMPDIRS+=("$vbody")
cat >"$vbody" <<'JSON'
{"vibe_budget":{"usage_percentage":4.586339888,"initial_budget":150.0,"currency":"USD","reset_at":"2027-01-01T00:00:00Z","payg_enabled":false},
 "api_budget":{"usage_percentage":0.0,"initial_budget":15.0,"currency":"USD","reset_at":"2027-01-01T00:00:00Z","payg_enabled":false},
 "usage_percentage":0.0,"initial_budget":15.0,"currency":"USD","reset_at":"2027-01-01T00:00:00Z"}
JSON
vbin="$(quota_curl_bin)"
vq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" VIBE_HOME="$vhome" FAKE_CURL_BODY="$vbody" \
  PATH="$vbin:$PATH" env -u MISTRAL_API_KEY \
  "$HANDOFF" quota --json --live --worker vibe --refresh 2>&1)"
if jq -e '.workers[0] | .available and .source == "api.mistral.ai/v1/billing/budget"
    and (.windows | length) == 1
    and (.windows[0] | .label == "vibe budget" and .kind == "monthly"
         and .used_percentage == 4.59 and .remaining_percentage == 95.41
         and .limit == 150 and .unit == "usd"
         # used and remaining must be the same dollars twice, not two guesses:
         # they add up to the limit, and used matches the percentage it came
         # from (the raw one, which is why this is a margin and not equality).
         and ((.used + .remaining - .limit) | fabs) < 0.001
         and ((.used - (.used_percentage * .limit / 100)) | fabs) < 0.011
         and .resets_at == "2027-01-01T00:00:00Z"
         and (.note | test("USD")))' <<<"$vq" >/dev/null 2>&1 &&
  ! grep -q "fake-mistral-key-not-a-secret" <<<"$vq"; then
  printf 'ok   %s\n' "vibe reads the mistral billing budget and never echoes the key"
  PASS=$((PASS + 1))
else
  printf 'FAIL vibe reads the mistral billing budget and never echoes the key\n'
  jq -c '.workers[0]' <<<"$vq" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A pay-as-you-go budget that has been spent does get one, as a second monthly
# window: that is the "pure api calls" case, kept apart from the subscription.
vbody2="$(mktemp)"
TMPDIRS+=("$vbody2")
cat >"$vbody2" <<'JSON'
{"vibe_budget":{"usage_percentage":10.0,"initial_budget":150.0,"currency":"USD","reset_at":"2027-01-01T00:00:00Z"},
 "api_budget":{"usage_percentage":40.0,"initial_budget":15.0,"currency":"USD","reset_at":"2027-01-01T00:00:00Z"}}
JSON
vq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" VIBE_HOME="$vhome" FAKE_CURL_BODY="$vbody2" \
  PATH="$vbin:$PATH" env -u MISTRAL_API_KEY \
  "$HANDOFF" quota --json --live --worker vibe --refresh 2>&1)"
if jq -e '.workers[0].windows | length == 2
    and ([.[] | select(.label == "api budget")][0]
         | .used == 6 and .remaining == 9 and .unit == "usd"
           and .used_percentage == 40)' <<<"$vq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a spent payg budget is its own window, apart from the plan"
  PASS=$((PASS + 1))
else
  printf 'FAIL a spent payg budget is its own window, apart from the plan\n'
  jq -c '.workers[0]' <<<"$vq" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# No key anywhere: a gap that says which variable to set, and no request made.
vempty="$(mktemp -d)"
TMPDIRS+=("$vempty")
vq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" VIBE_HOME="$vempty" PATH="$FAKE_BIN:$PATH" \
  env -u MISTRAL_API_KEY "$HANDOFF" quota --json --live --worker vibe --refresh 2>&1)"
if jq -e '.workers[0] | (.available | not) and (.reason | test("MISTRAL_API_KEY"))' \
  <<<"$vq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "vibe without a key names MISTRAL_API_KEY instead of guessing"
  PASS=$((PASS + 1))
else
  printf 'FAIL vibe without a key names MISTRAL_API_KEY instead of guessing\n'
  jq -c '.workers[0]' <<<"$vq" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A worker with no source says so; it never gets an invented zero.
if jq -e '.workers[] | select(.name == "vibe") | .available == false
    and (.reason | test("MISTRAL_API_KEY"))' <<<"$qjson" >/dev/null 2>&1; then
  printf 'ok   %s\n' "quota states a gap instead of a zero"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota states a gap instead of a zero\n'
  jq -c '.workers[] | select(.name == "vibe")' <<<"$qjson" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The reading is cached: a second call inside the ttl must not redo the work, and
# --refresh must. The probe counter is the proof.
cfg_home="$(mktemp -d)"
TMPDIRS+=("$cfg_home")
mkdir -p "$cfg_home/projects/x"
printf '{"claudeAiOauth":{"accessToken":"fake-token-not-a-secret","expiresAt":99999999999999}}\n' \
  >"$cfg_home/.credentials.json"
cbody="$(mktemp)"
TMPDIRS+=("$cbody")
cat >"$cbody" <<'JSON'
{"five_hour":{"utilization":12.0,"utilization_precise":12.5,"resets_at":"2026-12-04T18:00:00+00:00"},
 "seven_day":{"utilization":90.0,"utilization_precise":90.6,"resets_at":"2026-12-05T18:00:00+00:00"},
 "extra_usage":{"is_enabled":true,"monthly_limit":20.0,"used_credits":5.5,"utilization":27.5,"currency":"usd"}}
JSON
clog="$(mktemp)"
TMPDIRS+=("$clog")
qbin="$(quota_curl_bin)"
# Its own cache: a gap another test just cached lives for 15s, and a reused gap
# would answer here without probing - which is what this case measures.
qcache_probe="$(mktemp -d)"
TMPDIRS+=("$qcache_probe")
probe() {
  (cd "$dir" && XDG_CACHE_HOME="$qcache_probe" CLAUDE_CONFIG_DIR="$cfg_home" \
    FAKE_CURL_BODY="$cbody" FAKE_CURL_LOG="$clog" PATH="$qbin:$PATH" \
    "$HANDOFF" quota --json "$@" 2>&1)
}
qjson="$(probe --live --worker claude)"
probe --live --worker claude >/dev/null 2>&1
calls_before="$(wc -l <"$clog")"
probe --live --worker claude --refresh >/dev/null 2>&1
calls_after="$(wc -l <"$clog")"
if jq -e '
    .mode == "live"
    and (.workers | length) == 1
    and (.workers[0] | .name == "claude" and .available and .source == "api.anthropic.com/api/oauth/usage")
    and (.workers[0].windows | length) == 3
    and (.workers[0].windows[] | select(.label == "5h") | .remaining_percentage == 87.5)
    and (.workers[0].windows[] | select(.label == "weekly") | .remaining_percentage == 9.4)
    and (.workers[0].windows[] | select(.label == "monthly") | .unit == "usd" and .limit == 20 and .used == 5.5)' \
  <<<"$qjson" >/dev/null 2>&1 &&
  [[ "$calls_before" -eq 1 && "$calls_after" -eq 2 ]] &&
  ! grep -q "fake-token-not-a-secret" <<<"$qjson"; then
  printf 'ok   %s\n' "quota probe maps the claude windows and caches them ($calls_before/$calls_after calls)"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota probe maps the claude windows and caches them (calls %s then %s)\n' \
    "$calls_before" "$calls_after"
  jq -c '.workers[0] // .' <<<"$qjson" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A probe failure is reported as one, and the on-disk reading is not hidden.
cbody_bad="$(mktemp)"
TMPDIRS+=("$cbody_bad")
printf '{"error":"unauthorized"}\n' >"$cbody_bad"
qjson="$( (cd "$dir" && XDG_CACHE_HOME="$qcache" CLAUDE_CONFIG_DIR="$cfg_home" \
  FAKE_CURL_BODY="$cbody_bad" FAKE_CURL_CODE=401 PATH="$qbin:$PATH" \
  "$HANDOFF" quota --json --live --refresh --worker claude 2>&1) )"
if jq -e '.workers[0].available == false and (.workers[0].reason | test("401|not a quota"))' \
  <<<"$qjson" >/dev/null 2>&1; then
  printf 'ok   %s\n' "quota reports a failed probe instead of guessing"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota reports a failed probe instead of guessing\n'
  jq -c '.workers[0] // .' <<<"$qjson" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A throttled probe backs off instead of retrying on the next repaint: a 429 is
# the provider asking for quiet, and a TUI disarm-and-redraw must not hammer it.
cbad2="$(mktemp)"
TMPDIRS+=("$cbad2")
printf '{"error":"rate limited"}\n' >"$cbad2"
qcache2="$(mktemp -d)"
TMPDIRS+=("$qcache2")
: >"$clog"
(cd "$dir" && XDG_CACHE_HOME="$qcache2" CLAUDE_CONFIG_DIR="$cfg_home" \
  FAKE_CURL_BODY="$cbad2" FAKE_CURL_CODE=429 FAKE_CURL_LOG="$clog" PATH="$qbin:$PATH" \
  "$HANDOFF" quota --json --live --refresh --worker claude >/dev/null 2>&1) || true
n1="$(wc -l <"$clog")"
(cd "$dir" && XDG_CACHE_HOME="$qcache2" CLAUDE_CONFIG_DIR="$cfg_home" \
  FAKE_CURL_BODY="$cbad2" FAKE_CURL_CODE=429 FAKE_CURL_LOG="$clog" PATH="$qbin:$PATH" \
  "$HANDOFF" quota --json --live --worker claude >/dev/null 2>&1) || true
n2="$(wc -l <"$clog")"
if [[ "$n1" -eq 1 && "$n2" -eq 1 ]] &&
  jq -e '.workers.claude.cache_ttl_s == 300' "$qcache2/handoff/quota.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a throttled probe backs off for five minutes"
  PASS=$((PASS + 1))
else
  printf 'FAIL a throttled probe backs off for five minutes (requests %s then %s)\n' "$n1" "$n2"
  jq -c '.workers.claude | {reason, cache_ttl_s}' "$qcache2/handoff/quota.json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# status carries the same object, because the TUI reads nothing else.
if (cd "$dir" && XDG_CACHE_HOME="$qcache" CODEX_HOME="$codex_home" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" status --json 2>/dev/null |
  jq -e '.quota.workers | map(.name) | index("codex")' >/dev/null 2>&1); then
  printf 'ok   %s\n' "status carries the quota object"
  PASS=$((PASS + 1))
else
  printf 'FAIL status carries the quota object\n'
  FAIL=$((FAIL + 1))
fi

# Outside a repo the cache moves to the user cache dir, and the command still works.
bare="$(mktemp -d)"
TMPDIRS+=("$bare")
if (cd "$bare" && XDG_CACHE_HOME="$bare/cache" "$HANDOFF" quota --json 2>/dev/null |
  jq -e '(.workers | length) > 0' >/dev/null 2>&1) &&
  [[ -f "$bare/cache/handoff/quota.json" ]]; then
  printf 'ok   %s\n' "quota works outside a repo"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota works outside a repo\n'
  FAIL=$((FAIL + 1))
fi

# The bar reaches the screen: a bar with blocks, the percentage, and the reset.
out="$(cd "$dir" && XDG_CACHE_HOME="$qcache" CODEX_HOME="$codex_home" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" quota --refresh 2>&1)"
if grep -qE "#{6}" <<<"$out" && grep -qF "37% used" <<<"$out" &&
  grep -qF "resets in" <<<"$out" && grep -qF "no quota source" <<<"$out"; then
  printf 'ok   %s\n' "quota prints a bar, a percentage and a reset"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota prints a bar, a percentage and a reset\n'
  printf '%s\n' "$out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The TUI draws the same numbers, and falls back to ASCII when told to.
out="$(cd "$dir" && HANDOFF_ASCII=1 XDG_CACHE_HOME="$qcache" CODEX_HOME="$codex_home" \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump overview 2>&1)"
if grep -qF "QUOTA" <<<"$out" && grep -qE "#{6}" <<<"$out" &&
  grep -qF "37%" <<<"$out" && grep -qF "weekly" <<<"$out"; then
  printf 'ok   %s\n' "tui overview draws the quota bars"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui overview draws the quota bars\n'
  printf '%s\n' "$out" | sed -n '/QUOTA/,/USAGE/p' | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The Workers panel explains the selected worker's allowance. A dump can only
# show the first worker (agy, which publishes nothing), so this proves the gap
# wording; the full reading is exercised directly below.
out="$(cd "$dir" && XDG_CACHE_HOME="$qcache" CODEX_HOME="$codex_home" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" tui --dump workers 2>&1)"
if grep -qF "QUOTA" <<<"$out" && grep -qF "nothing published" <<<"$out" &&
  grep -qF "agy shows quota only in its own" <<<"$out"; then
  printf 'ok   %s\n' "tui workers panel names the gap"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui workers panel names the gap\n'
  printf '%s\n' "$out" | sed -n '/QUOTA/,$p' | head -12 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The panel's bar, percentage and source, called directly: this is the one place
# a reading with numbers can be rendered without a terminal or a live worker.
panel="$(python3 - "$ROOT/bin/handoff-tui" <<'PY'
import importlib.util
import sys
import time
from importlib.machinery import SourceFileLoader

sys.dont_write_bytecode = True  # no bin/__pycache__ in the repository

# SourceFileLoader, not spec_from_file_location: the file has no .py suffix.
loader = SourceFileLoader("tui", sys.argv[1])
tui = importlib.util.module_from_spec(importlib.util.spec_from_loader("tui", loader))
loader.exec_module(tui)
quota = {"mode": "live", "workers": [{
    "name": "codex", "source": "codex rollout", "available": True,
    "observed_epoch": time.time(), "stale": False,
    "windows": [{"label": "5h", "used_percentage": 37.0,
                 "remaining_percentage": 63.0, "resets_at": None}]}]}
print("\n".join(tui.strip_marks(tui.worker_quota("codex", quota, 100))))
PY
)"
if grep -qF "codex rollout" <<<"$panel" && grep -qF "37% used" <<<"$panel" &&
  grep -qF "5h" <<<"$panel" && grep -qF "live" <<<"$panel"; then
  printf 'ok   %s\n' "workers panel renders a reading with its source"
  PASS=$((PASS + 1))
else
  printf 'FAIL workers panel renders a reading with its source\n'
  printf '%s\n' "$panel" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A worker name with no adapter is a usage error, not an empty table.
set +e
(cd "$dir" && "$HANDOFF" quota --worker nosuch >"$dir/qn.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF "no adapter for nosuch" "$dir/qn.txt"; then
  printf 'ok   %s\n' "quota refuses an unknown worker"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota refuses an unknown worker: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/qn.txt"
  FAIL=$((FAIL + 1))
fi

# The setting is per machine: an environment variable beats a repo's override,
# and a repo override beats the user file. Each layer is checked without a probe.
mkdir -p "$XDG_CONFIG_HOME/handoff"
printf '{"quota":{"mode":"local","ttl":30}}\n' >"$XDG_CONFIG_HOME/handoff/config.json"
if [[ "$(cd "$dir" && "$HANDOFF" quota --json | jq -r .mode)" == "local" ]] &&
  [[ "$(cd "$dir" && "$HANDOFF" quota --json | jq -r .ttl)" == "30" ]] &&
  [[ "$(cd "$dir" && HANDOFF_QUOTA_MODE=live "$HANDOFF" quota --json | jq -r .mode)" == "live" ]]; then
  printf 'ok   %s\n' "quota settings are machine-wide and env overrides them"
  PASS=$((PASS + 1))
else
  printf 'FAIL quota settings are machine-wide and env overrides them\n'
  FAIL=$((FAIL + 1))
fi

# A repo may override the machine, deliberately (a shared repo that must not
# probe), and only with the key it already supports.
(cd "$dir" && "$HANDOFF" config set quota.mode local >/dev/null 2>&1)
if [[ "$(cd "$dir" && HANDOFF_QUOTA_MODE=live "$HANDOFF" quota --json | jq -r .mode)" == "live" ]] &&
  [[ "$(cd "$dir" && "$HANDOFF" quota --json | jq -r .mode)" == "local" ]]; then
  printf 'ok   %s\n' "a repo can override the machine setting"
  PASS=$((PASS + 1))
else
  printf 'FAIL a repo can override the machine setting\n'
  FAIL=$((FAIL + 1))
fi
rm -f "$XDG_CONFIG_HOME/handoff/config.json"

# `config --user` writes the machine file without needing a repository, and
# refuses a key that belongs to a repo.
set +e
(cd "$TEST_HOME" && "$HANDOFF" config --user set quota.mode live >"$TEST_HOME/u1.txt" 2>&1)
rc_user=$?
(cd "$TEST_HOME" && "$HANDOFF" config --user set branch_prefix wip/ >"$TEST_HOME/u2.txt" 2>&1)
rc_bad=$?
set -e
if [[ "$rc_user" -eq 0 && "$rc_bad" -eq 3 ]] &&
  jq -e '.quota.mode == "live"' "$XDG_CONFIG_HOME/handoff/config.json" >/dev/null 2>&1 &&
  grep -qF "describes one repo" "$TEST_HOME/u2.txt"; then
  printf 'ok   %s\n' "config --user writes the machine-wide file and refuses a repo key"
  PASS=$((PASS + 1))
else
  printf 'FAIL config --user writes the machine-wide quota file: %s %s\n' "$rc_user" "$rc_bad"
  sed 's/^/    /' "$TEST_HOME/u1.txt" "$TEST_HOME/u2.txt"
  FAIL=$((FAIL + 1))
fi
rm -f "$XDG_CONFIG_HOME/handoff/config.json"

# An unknown key is refused rather than written, like every other config key.
set +e
(cd "$dir" && "$HANDOFF" config set quota.mode sideways >"$dir/q.txt" 2>&1)
rc=$?
set -e
(cd "$dir" && "$HANDOFF" config set quota.mode live >/dev/null 2>&1)
(cd "$dir" && "$HANDOFF" config set quota.ttl 90 >/dev/null 2>&1)
if [[ "$rc" -eq 3 ]] && grep -qF "quota.mode takes local or live" "$dir/q.txt" &&
  jq -e '.quota.mode == "live" and .quota.ttl == 90' "$dir/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "config writes quota.mode and quota.ttl"
  PASS=$((PASS + 1))
else
  printf 'FAIL config writes quota.mode and quota.ttl: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/q.txt" "$dir/.handoff.json"
  FAIL=$((FAIL + 1))
fi

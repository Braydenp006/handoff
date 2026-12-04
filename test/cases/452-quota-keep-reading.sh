# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# A live probe that fails says nothing about the account, so the last good
# reading must survive it - and a probe that works must be trusted for five
# minutes, not one.

kq_bin="$(mktemp -d)"
TMPDIRS+=("$kq_bin")
cat >"$kq_bin/curl" <<'SH'
#!/usr/bin/env bash
[[ -n "${FAKE_CURL_LOG:-}" ]] && printf 'call\n' >>"$FAKE_CURL_LOG"
cat "${FAKE_CURL_BODY:?}"
printf '\n%s\n' "${FAKE_CURL_CODE:-200}"
SH
chmod +x "$kq_bin/curl"

kq_cfg="$(mktemp -d)"
TMPDIRS+=("$kq_cfg")
mkdir -p "$kq_cfg/projects/x"
cat >"$kq_cfg/.credentials.json" <<'JSON'
{"claudeAiOauth":{"accessToken":"fake-token-not-a-secret","expiresAt":99999999999999}}
JSON

kq_good="$(mktemp)"
cat >"$kq_good" <<'JSON'
{"five_hour":{"utilization":12.0,"utilization_precise":12.5,"resets_at":"2026-12-04T18:00:00+00:00"},"seven_day":{"utilization":90.0,"utilization_precise":90.6,"resets_at":"2026-12-05T18:00:00+00:00"}}
JSON
kq_bad="$(mktemp)"
printf '%s\n' '{"error":"rate limited"}' >"$kq_bad"
kq_cache="$(mktemp -d)"
kq_log="$(mktemp)"
TMPDIRS+=("$kq_good" "$kq_bad" "$kq_cache" "$kq_log")

kq_repo="$(new_repo)"

kq() {
  local b="$1" c="$2"
  shift 2
  (cd "$kq_repo" && XDG_CACHE_HOME="$kq_cache" CLAUDE_CONFIG_DIR="$kq_cfg" \
    FAKE_CURL_BODY="$b" FAKE_CURL_CODE="$c" FAKE_CURL_LOG="$kq_log" \
    PATH="$kq_bin:$PATH" "$HANDOFF" quota --json --live --worker claude "$@" 2>&1)
}

kq_cache_file="$kq_cache/handoff/quota.json"

# 1. A probe that worked is trusted for five minutes, whatever the ttl says.
out="$(kq "$kq_good" 200 --refresh)"
if jq -e '.workers.claude.cache_ttl_s >= 300
          and ((.workers.claude.windows | length) == 2)' \
  "$kq_cache_file" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a good probe is trusted for five minutes"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "a good probe is trusted for five minutes"
  jq -c '.workers.claude | {cache_ttl_s, windows: (.windows | length)}' \
    "$kq_cache_file" 2>&1 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# 2. A throttled probe keeps the last good reading and remembers the throttle.
out="$(kq "$kq_bad" 429 --refresh)"
now="$(date +%s)"
if printf '%s' "$out" |
    jq -e '(.workers[0].windows | length) == 2
           and (.workers[0].reason | test("429.*showing the last reading"))' >/dev/null 2>&1 &&
  jq -e --argjson now "$now" '.workers.claude.retry_after_epoch > $now' \
    "$kq_cache_file" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a throttled probe keeps the last good reading"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "a throttled probe keeps the last good reading"
  printf '%s' "$out" |
    jq -c '.workers[0] | {windows: (.windows | length), reason}' 2>&1 | sed 's/^/    /'
  jq -c --argjson now "$now" '.workers.claude | {retry_after_epoch, now: $now}' \
    "$kq_cache_file" 2>&1 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# 3. Throttled means quiet: no second request for five minutes.
: >"$kq_log"
out="$(kq "$kq_bad" 429)"
calls="$(wc -l <"$kq_log")"
if [[ "$calls" -eq 0 ]] &&
  printf '%s' "$out" | jq -e '(.workers[0].windows | length) == 2' >/dev/null 2>&1; then
  printf 'ok   %s\n' "a throttled probe is not retried for five minutes"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "a throttled probe is not retried for five minutes"
  printf '    curl calls: %s\n' "$calls"
  printf '%s' "$out" |
    jq -c '.workers[0] | {windows: (.windows | length), reason}' 2>&1 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A failure that is not passing (401: the login is gone) keeps nothing: its
# sentence is the fix, and an old bar would hide it.
kq "$kq_good" 200 --refresh >/dev/null
out="$(kq "$kq_bad" 401 --refresh)"
if jq -e '.workers[0] | (.windows | length) == 0 and (.reason | test("401")) and (.reason | test("last reading") | not)' \
  <<<"$out" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a probe that fails for good keeps no old reading"
  PASS=$((PASS + 1))
else
  printf 'FAIL a probe that fails for good keeps no old reading\n'
  jq -c '.workers[0] | {reason, windows: (.windows | length)}' <<<"$out" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

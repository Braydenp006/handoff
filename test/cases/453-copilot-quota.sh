# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# The Copilot CLI prints plain text, but the account's Copilot quota is on
# GitHub: copilot_internal/user answers with the plan and one snapshot per
# allowance. The token comes from the environment or from gh, and is never
# printed.

kq_bin="$(mktemp -d)"
TMPDIRS+=("$kq_bin")
cat >"$kq_bin/curl" <<'SH'
#!/usr/bin/env bash
[[ -n "${FAKE_CURL_LOG:-}" ]] && printf 'call\n' >>"$FAKE_CURL_LOG"
cat "${FAKE_CURL_BODY:?}"
printf '\n%s\n' "${FAKE_CURL_CODE:-200}"
SH
cat >"$kq_bin/copilot" <<'SH'
#!/usr/bin/env bash
exit 0
SH
cat >"$kq_bin/gh" <<'SH'
#!/usr/bin/env bash
[[ "${1:-}" == "auth" && "${2:-}" == "token" ]] && printf 'ghp-fake-not-a-secret\n'
exit 0
SH
chmod +x "$kq_bin/curl" "$kq_bin/copilot" "$kq_bin/gh"

# A second bin dir with the same fakes but no gh: the token then has to come
# from the environment, and when it does not, the probe says how to get one.
kq_bin_nogh="$(mktemp -d)"
TMPDIRS+=("$kq_bin_nogh")
cp "$kq_bin/curl" "$kq_bin/copilot" "$kq_bin_nogh/"
# A logged-out gh, not a missing one: a real gh further down PATH must not
# answer for this case.
printf '#!/usr/bin/env bash\nexit 1\n' >"$kq_bin_nogh/gh"
chmod +x "$kq_bin_nogh/gh"

kq_body="$(mktemp)"
cat >"$kq_body" <<'JSON'
{"copilot_plan":"individual","quota_reset_date_utc":"2027-01-01T00:00:00.000Z","quota_snapshots":{"chat":{"unlimited":true,"percent_remaining":100.0,"entitlement":0,"remaining":0},"premium_interactions":{"unlimited":false,"percent_remaining":75.0,"entitlement":200,"remaining":150}}}
JSON
kq_unlimited="$(mktemp)"
cat >"$kq_unlimited" <<'JSON'
{"copilot_plan":"business","quota_reset_date_utc":"2027-01-01T00:00:00.000Z","quota_snapshots":{"chat":{"unlimited":true,"percent_remaining":100.0,"entitlement":0,"remaining":0},"premium_interactions":{"unlimited":true,"percent_remaining":100.0,"entitlement":0,"remaining":0}}}
JSON
kq_cache="$(mktemp -d)"
kq_log="$(mktemp)"
TMPDIRS+=("$kq_body" "$kq_unlimited" "$kq_cache" "$kq_log")

kq_repo="$(new_repo)"

kq() { # <bin dir> <body file>
  local bin="$1" b="$2"
  (cd "$kq_repo" || exit 1
    unset COPILOT_GITHUB_TOKEN GH_TOKEN GITHUB_TOKEN
    XDG_CACHE_HOME="$kq_cache" FAKE_CURL_BODY="$b" FAKE_CURL_LOG="$kq_log" \
      PATH="$bin:$PATH" "$HANDOFF" quota --json --live --refresh --worker copilot 2>&1)
}

# 1. The premium-request allowance is read from the endpoint, and the token that
#    asked for it is nowhere in what handoff prints.
out="$(kq "$kq_bin" "$kq_body")"
if printf '%s' "$out" | jq -e '
     (.workers[0].windows | length) == 1
     and .workers[0].windows[0].label == "premium requests"
     and .workers[0].windows[0].remaining_percentage == 75
     and .workers[0].windows[0].limit == 200
     and .workers[0].windows[0].used == 50
     and .workers[0].windows[0].unit == "requests"
     and (.workers[0].windows[0].resets_at | startswith("2027-01-01"))' >/dev/null 2>&1 &&
  ! printf '%s' "$out" | grep -q 'ghp-fake-not-a-secret'; then
  printf 'ok   %s\n' "copilot quota reads premium requests"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "copilot quota reads premium requests"
  printf '%s' "$out" | jq -c '.workers[0] | {windows, reason}' 2>&1 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# 2. No token anywhere, and gh is logged out: the sentence is the fix, not a bar.
out="$(kq "$kq_bin_nogh" "$kq_body")"
if printf '%s' "$out" |
  jq -e '.workers[0].available == false and (.workers[0].reason | test("gh auth login"))' \
  >/dev/null 2>&1; then
  printf 'ok   %s\n' "copilot quota with no token says how to get one"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "copilot quota with no token says how to get one"
  printf '%s' "$out" |
    jq -c '.workers[0] | {available, reason}' 2>&1 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# 3. A plan where nothing is metered says so, instead of drawing an empty bar.
out="$(kq "$kq_bin" "$kq_unlimited")"
if printf '%s' "$out" |
  jq -e '.workers[0].reason | test("unlimited")' >/dev/null 2>&1; then
  printf 'ok   %s\n' "copilot quota on an unlimited plan says so"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "copilot quota on an unlimited plan says so"
  printf '%s' "$out" |
    jq -c '.workers[0] | {windows: (.windows | length), reason}' 2>&1 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

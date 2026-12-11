# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# A live quota probe hands its token to curl on stdin, never on the command
# line, where any user on the machine could read it in the process list.
qs_bin="$(mktemp -d)"
qs_log="$(mktemp -d)"
TMPDIRS+=("$qs_bin" "$qs_log")
cat >"$qs_bin/curl" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$QS_LOG/argv"
[[ -t 0 ]] || cat >>"$QS_LOG/stdin"
printf '{"quota_reset_date_utc":"2027-01-01T00:00:00.000Z","quota_snapshots":{"premium_interactions":{"unlimited":false,"percent_remaining":50.0,"entitlement":100,"remaining":50}}}'
printf '\n200\n'
SH
cat >"$qs_bin/gh" <<'SH'
#!/usr/bin/env bash
[[ "${1:-}" == "auth" && "${2:-}" == "token" ]] && printf 'ghp-fake-qs-token\n'
exit 0
SH
printf '#!/usr/bin/env bash\nexit 0\n' >"$qs_bin/copilot"
chmod +x "$qs_bin/curl" "$qs_bin/gh" "$qs_bin/copilot"
qs_repo="$(new_repo)"

qs_out="$(cd "$qs_repo" && unset COPILOT_GITHUB_TOKEN GH_TOKEN GITHUB_TOKEN &&
  XDG_CACHE_HOME="$qs_log/cache" QS_LOG="$qs_log" PATH="$qs_bin:$PATH" \
  "$HANDOFF" quota --json --live --refresh --worker copilot 2>&1)" || true
if grep -q 'copilot_internal' "$qs_log/argv" 2>/dev/null &&
  ! grep -q 'ghp-fake-qs-token' "$qs_log/argv" &&
  grep -q 'Authorization: token ghp-fake-qs-token' "$qs_log/stdin" 2>/dev/null &&
  printf '%s' "$qs_out" | jq -e '.workers[0].windows | length == 1' >/dev/null 2>&1; then
  printf 'ok   %s\n' "a quota probe keeps its token off the command line"
  PASS=$((PASS + 1))
else
  printf 'FAIL a quota probe keeps its token off the command line\n'
  sed 's/^/    argv: /' "$qs_log/argv" 2>/dev/null || true
  printf '%s\n' "$qs_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A worker whose CLI is not installed, or that is disabled, gets no live probe:
# its credential is not sent anywhere, and its line says why it has no reading.
rm -f "$qs_log/argv" "$qs_log/stdin"
set_config "$qs_repo" '.workers.copilot.command = "no-such-copilot-cli" | .workers.opencode.enabled = false'
qs_out="$(cd "$qs_repo" && unset COPILOT_GITHUB_TOKEN GH_TOKEN GITHUB_TOKEN &&
  XDG_CACHE_HOME="$qs_log/cache2" QS_LOG="$qs_log" PATH="$qs_bin:$PATH" \
  "$HANDOFF" quota --json --live --refresh 2>&1)" || true
if ! grep -qE 'copilot_internal|openrouter' "$qs_log/argv" 2>/dev/null &&
  printf '%s' "$qs_out" | jq -e '
    (.workers[] | select(.name == "copilot") | .reason | test("not installed, so it was not probed"))
    and (.workers[] | select(.name == "opencode") | .reason | test("disabled, so it was not probed"))' \
    >/dev/null 2>&1; then
  printf 'ok   %s\n' "a worker that is not installed or is disabled is not probed"
  PASS=$((PASS + 1))
else
  printf 'FAIL a worker that is not installed or is disabled is not probed\n'
  sed 's/^/    argv: /' "$qs_log/argv" 2>/dev/null || true
  printf '%s' "$qs_out" | jq -c '.workers[] | {name, reason}' 2>&1 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A probe that fails is not asked again on every repaint: it waits five minutes,
# then ten after a second failure, and a repaint inside that wait sends nothing.
qs_fail_bin="$(mktemp -d)"
TMPDIRS+=("$qs_fail_bin")
cp "$qs_bin/gh" "$qs_bin/copilot" "$qs_fail_bin/"
cat >"$qs_fail_bin/curl" <<'SH'
#!/usr/bin/env bash
printf 'call\n' >>"$QS_LOG/calls"
printf '{"message":"Bad credentials"}\n401\n'
SH
chmod +x "$qs_fail_bin/curl"
qs_fail() { # extra args
  (cd "$qs_repo" && unset COPILOT_GITHUB_TOKEN GH_TOKEN GITHUB_TOKEN &&
    XDG_CACHE_HOME="$qs_log/cache3" QS_LOG="$qs_log" PATH="$qs_fail_bin:$PATH" \
    "$HANDOFF" quota --json --live --worker copilot "$@" >/dev/null 2>&1) || true
}
rm -f "$qs_log/calls"
qs_now="$(date +%s)"
qs_fail --refresh
qs_first="$(jq -c '.workers.copilot | {probe_failures, retry_after_epoch}' "$qs_log/cache3/handoff/quota.json" 2>/dev/null)"
qs_fail
qs_fail
qs_calls_after_repaints="$(wc -l <"$qs_log/calls" 2>/dev/null | tr -d ' ')"
qs_fail --refresh
qs_second="$(jq -c '.workers.copilot | {probe_failures, retry_after_epoch}' "$qs_log/cache3/handoff/quota.json" 2>/dev/null)"
if [[ "$qs_calls_after_repaints" == "1" ]] &&
  jq -e --argjson now "$qs_now" '.probe_failures == 1 and .retry_after_epoch >= $now + 300 and .retry_after_epoch < $now + 400' <<<"$qs_first" >/dev/null 2>&1 &&
  jq -e --argjson now "$qs_now" '.probe_failures == 2 and .retry_after_epoch >= $now + 600 and .retry_after_epoch < $now + 700' <<<"$qs_second" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a failed quota probe waits longer each time it fails"
  PASS=$((PASS + 1))
else
  printf 'FAIL a failed quota probe waits longer each time it fails\n'
  printf '    calls after repaints: %s\n    first: %s\n    second: %s\n' \
    "$qs_calls_after_repaints" "$qs_first" "$qs_second"
  FAIL=$((FAIL + 1))
fi

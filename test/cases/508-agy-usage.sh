# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- agy's own usage ---------------------------------------------------------
# agy 1.5.22 prints the allowance itself: `agy usage --json` answers with groups
# of buckets carrying a remaining_fraction (a FRACTION, 0..1) and a reset time.
# The fake on PATH echoes the file named by FAKE_AGY_USAGE_OUT, so no Google
# account, no IDE and no helper are involved.

dir="$(new_repo)"
qcache="$(mktemp -d)"
TMPDIRS+=("$qcache")
file="$(mktemp)"
TMPDIRS+=("$file")
cat >"$file" <<'JSON'
{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[
 {"name":"Gemini Models","buckets":[
   {"id":"gemini-weekly","window":"weekly","remaining_fraction":0.9375558495521545,"reset_time":"2026-12-14T17:46:39Z"},
   {"id":"gemini-5h","window":"5h","remaining_fraction":0.7502234578132629,"reset_time":"2026-12-07T22:46:39Z"}]},
 {"name":"Claude and GPT models","buckets":[
   {"id":"3p-weekly","window":"weekly","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"},
   {"id":"3p-5h","window":"5h","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"}]}]}}}
JSON

# The fractions become percentages, the group name loses its trailing " models",
# and a 1970 reset_time is "never" rather than a date.
agq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" FAKE_AGY_USAGE_OUT="$file" PATH="$FAKE_BIN:$PATH" "$HANDOFF" quota --json --live --worker agy --refresh 2>&1)"
if jq -e '.workers[0] | .available and .source == "agy usage"
    and (.windows | length) == 4
    and ([.windows[] | select(.label == "Gemini 5h")][0]
         | .used_percentage == 24.98 and .resets_at == "2026-12-07T22:46:39Z"
           and .window_s == 18000 and .note == "agy usage")
    and ([.windows[] | select(.label == "Gemini weekly")][0]
         | .used_percentage == 6.24)
    and ([.windows[] | select(.label == "Claude and GPT 5h")][0]
         | .used_percentage == 0 and .resets_at == null)' <<<"$agq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "agy reads its own usage --json"
  PASS=$((PASS + 1))
else
  printf 'FAIL agy reads its own usage --json\n'
  jq -c '.workers[0]' <<<"$agq" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Without a usage answer it is the helper again, and a missing helper still names
# the command that would close the gap.
agq="$(cd "$dir" && XDG_CACHE_HOME="$qcache" \
  HANDOFF_ANTIGRAVITY_USAGE="$dir/not-installed" PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" quota --json --live --worker agy --refresh 2>&1)"
if jq -e '.workers[0] | (.available | not)
    and (.reason | test("npm install -g antigravity-usage"))' <<<"$agq" >/dev/null 2>&1; then
  printf 'ok   %s\n' "agy falls back to naming the antigravity-usage install command"
  PASS=$((PASS + 1))
else
  printf 'FAIL agy falls back to naming the antigravity-usage install command\n'
  jq -c '.workers[0]' <<<"$agq" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

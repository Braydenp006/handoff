# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- opencode free usage limit -----------------------------------------------
# `opencode run --format json` exits 0 when the provider refuses, so the events
# are the only place the refusal shows up. A free-limit error is a quota stop,
# not a success and not an anonymous error.
dir="$(mktemp -d)"
TMPDIRS+=("$dir")
mkdir -p "$dir/run"
cat >"$dir/run/last-run.events.json" <<'EV'
{"type":"step_start","sessionID":"ses_1","part":{}}
{"type":"error","timestamp":1796422129602,"sessionID":"ses_1","error":{"type":"provider.free-limit","message":"Free usage limit reached. Connect a provider or subscribe to OpenCode Go to keep going, or switch models.","status":429,"retryAfterMs":7600000}}
EV
set +e
RUN_DIR="$dir/run" WORKER_EXIT=0 MODEL="opencode/x" bash -c '
  source "$1/share/workers/opencode.sh"
  adapter_parse
' _ "$ROOT" >/dev/null 2>&1
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && jq -e '
  .status == "ERROR" and .outcome == "quota_limit"
  and (.response | contains("Free usage limit reached"))' "$dir/run/last-run.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "opencode free limit is a quota stop"
  PASS=$((PASS + 1))
else
  printf 'FAIL opencode free limit is a quota stop: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/run/last-run.json" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

# The stop reaches the report: one row with stop=quota_limit counts as one.
dir="$(new_repo)"
mkdir -p "$dir/.handoff"
printf 'timestamp,branch,model,agy_status,worker_status,duration_s,input_tokens,output_tokens,thinking_tokens,total_tokens,files_changed,acceptance,cache_read_tokens,steps,rounds,provider,model_requested,model_used,cost_usd,category,stop\n' \
  >"$dir/.handoff/usage.csv"
printf '2026-12-10T10:00:00Z,b1,opencode:x,ERROR,failed,5,0,0,0,0,0,SKIPPED (worker failed or not done),0,0,1,,,opencode:x,0,general,quota_limit\n' \
  >>"$dir/.handoff/usage.csv"
set +e
out="$(cd "$dir" && "$ROOT/bin/handoff-report" --json 2>&1)"
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && printf '%s' "$out" | jq -e \
  '.groups[0].stops.quota_limit == 1' >/dev/null 2>&1; then
  printf 'ok   %s\n' "report counts free-quota stops"
  PASS=$((PASS + 1))
else
  printf 'FAIL report counts free-quota stops: exit %s\n' "$rc"
  printf '%s\n' "$out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

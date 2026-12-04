# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- opencode turn cap -------------------------------------------------------
# `opencode run` has no step flag: the cap comes from an agent in the inline
# OPENCODE_CONFIG_CONTENT that --standalone makes opencode read.
dir="$(mktemp -d)"
TMPDIRS+=("$dir")
set +e
WORKER_CMD=opencode MAX_TURNS=7 MODEL=opencode/x bash -c '
  source "$1/share/workers/opencode.sh"
  adapter_args "do it" ""
  printf "%s\n" "${ARGS[@]}"
' _ "$ROOT" >"$dir/args.txt" 2>&1
rc=$?
set -e
cfg=""
[[ "$(head -n1 "$dir/args.txt")" == OPENCODE_CONFIG_CONTENT=* ]] &&
  cfg="$(head -n1 "$dir/args.txt" | sed 's/^OPENCODE_CONFIG_CONTENT=//')"
agent_ok=0
lines=()
while IFS= read -r line; do lines+=("$line"); done <"$dir/args.txt"
for i in "${!lines[@]}"; do
  [[ "${lines[$i]}" == "--agent" && "${lines[$((i + 1))]:-}" == "handoff" ]] && agent_ok=1
done
if [[ "$rc" -eq 0 && -n "$cfg" ]] &&
  jq -e '.agent.handoff.steps == 7
    and .agent.handoff.permission.webfetch == "deny"' <<<"$cfg" >/dev/null 2>&1 &&
  grep -qxF 'OPENCODE_DISABLE_CLAUDE_CODE=1' "$dir/args.txt" &&
  grep -qxF -- '--standalone' "$dir/args.txt" && [[ "$agent_ok" -eq 1 ]]; then
  printf 'ok   %s\n' "opencode args carry the turn cap"
  PASS=$((PASS + 1))
else
  printf 'FAIL opencode args carry the turn cap: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/args.txt"
  FAIL=$((FAIL + 1))
fi

# --max-turns is allowed now; only --max-price stays vibe-only.
set +e
MAX_TURNS_SET=1 MAX_PRICE_SET=0 EFFORT="" bash -c '
  source "$1/share/workers/opencode.sh"
  adapter_validate
' _ "$ROOT" >/dev/null 2>&1
ok_rc=$?
MAX_TURNS_SET=1 MAX_PRICE_SET=1 EFFORT="" bash -c '
  source "$1/share/workers/opencode.sh"
  adapter_validate
' _ "$ROOT" >"$dir/validate.txt" 2>&1
bad_rc=$?
set -e
if [[ "$ok_rc" -eq 0 && "$bad_rc" -eq 1 ]]; then
  printf 'ok   %s\n' "opencode validate"
  PASS=$((PASS + 1))
else
  printf 'FAIL opencode validate: turns exit %s, price exit %s\n' "$ok_rc" "$bad_rc"
  sed 's/^/    /' "$dir/validate.txt"
  FAIL=$((FAIL + 1))
fi

# A clean run that ends exactly on the step cap stopped because of the cap, not
# because it was done: seven step_finish events under a cap of seven.
mkdir -p "$dir/run"
{
  echo '{"type":"step_start","sessionID":"ses_1","part":{}}'
  for _ in 1 2 3 4 5 6 7; do
    echo '{"type":"step_finish","sessionID":"ses_1","part":{"tokens":{"input":1,"output":1},"cost":0}}'
  done
} >"$dir/run/last-run.events.json"
set +e
RUN_DIR="$dir/run" WORKER_EXIT=0 MAX_TURNS=7 bash -c '
  source "$1/share/workers/opencode.sh"
  adapter_parse
' _ "$ROOT" >/dev/null 2>&1
capped="$(jq -r '.outcome' "$dir/run/last-run.json" 2>/dev/null)"
RUN_DIR="$dir/run" WORKER_EXIT=0 MAX_TURNS=20 bash -c '
  source "$1/share/workers/opencode.sh"
  adapter_parse
' _ "$ROOT" >/dev/null 2>&1
uncapped="$(jq -r '.outcome' "$dir/run/last-run.json" 2>/dev/null)"
set -e
if [[ "$capped" == "turn_limit" && -z "$uncapped" ]]; then
  printf 'ok   %s\n' "opencode cap stop"
  PASS=$((PASS + 1))
else
  printf 'FAIL opencode cap stop: capped %s, uncapped %s\n' "$capped" "$uncapped"
  sed 's/^/    /' "$dir/run/last-run.json"
  FAIL=$((FAIL + 1))
fi

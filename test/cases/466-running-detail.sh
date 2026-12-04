# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: what a live run is for, and how far it has got ------------------
# A run writes its brief's title into state.json, and its session journal gains
# one record per step as it works. The Overview says both: the brief, the steps
# and the tokens so far. Nothing here calls a provider: the pid is a sleep.
live_repo="$(new_repo)"
live_run="$live_repo/.handoff/runs/handoff_live-demo"
mkdir -p "$live_run/vibe-out/session/journal"
sleep 120 &
live_pid=$!
live_now="$(date +%s)"
cat >"$live_run/state.json" <<JSON
{"pid": $live_pid, "worker": "vibe", "model": "m",
 "branch": "handoff/live-demo", "stage": "worker", "round": 1,
 "started": $((live_now - 30)), "stage_started": $live_now,
 "title": "make the thing", "brief": "x.md", "tokens": 0, "steps": 0}
JSON
cat >"$live_run/vibe-out/session/journal/0001.jsonl" <<'JSONL'
{"type":"action_result","payload":{"result":{"result":{"usage":{"total_tokens":1000}}}}}
{"type":"core_input","payload":{}}
{"type":"action_result","payload":{"result":{"result":{"usage":{"total_tokens":2500}}}}}
JSONL
live_json="$(cd "$live_repo" && "$HANDOFF" status --json 2>/dev/null)"
live_out="$(cd "$live_repo" && "$HANDOFF" tui --dump overview --width 120 2>&1)"
kill "$live_pid" 2>/dev/null || true
wait "$live_pid" 2>/dev/null || true
if jq -e '(.running | length) == 1
    and .running[0].title == "make the thing"
    and .running[0].tokens == 3500
    and .running[0].steps == 2
    and .running[0].live' <<<"$live_json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "status reads a live run's brief and journal"
  PASS=$((PASS + 1))
else
  printf 'FAIL status reads a live run'"'"'s brief and journal\n'
  jq -c '.running' <<<"$live_json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if grep -qF 'RUNNING · 1' <<<"$live_out" &&
  grep -qF 'make the thing' <<<"$live_out" &&
  grep -qF '3.5K' <<<"$live_out"; then
  printf 'ok   %s\n' "overview shows the brief, steps and tokens"
  PASS=$((PASS + 1))
else
  printf 'FAIL overview shows the brief, steps and tokens\n'
  sed 's/^/    /' <<<"$live_out" | head -20
  FAIL=$((FAIL + 1))
fi

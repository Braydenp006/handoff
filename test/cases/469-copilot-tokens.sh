# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- copilot session log -----------------------------------------------------
# copilot prints plain text, so its tokens, steps and session id can only come
# from its own session log: session.start names the cwd the run worked in,
# every assistant.turn_start is a step, session.shutdown carries the totals.
dir="$(mktemp -d)"
TMPDIRS+=("$dir")
mkdir -p "$dir/home/session-state/ses_ours" "$dir/home/session-state/ses_other" \
  "$dir/run" "$dir/wt"
cat >"$dir/home/session-state/ses_ours/events.jsonl" <<EV
{"type":"session.start","data":{"sessionId":"ses_ours","context":{"cwd":"$dir/wt"}}}
{"type":"assistant.turn_start","data":{}}
{"type":"assistant.turn_start","data":{}}
{"type":"session.shutdown","data":{"modelMetrics":{"claude-sonnet-4":{"requests":{"count":5},"usage":{"inputTokens":81397,"outputTokens":627,"cacheReadTokens":64736,"reasoningTokens":231}}}}}
EV
cat >"$dir/home/session-state/ses_other/events.jsonl" <<EV
{"type":"session.start","data":{"sessionId":"ses_other","context":{"cwd":"/somewhere/else"}}}
{"type":"assistant.turn_start","data":{}}
{"type":"session.shutdown","data":{"modelMetrics":{"other-model":{"requests":{"count":1},"usage":{"inputTokens":1,"outputTokens":1}}}}}
EV
printf 'did it\n' >"$dir/run/last-run.txt"
set +e
COPILOT_HOME="$dir/home" WT_PATH="$dir/wt" RUN_DIR="$dir/run" WORKER_EXIT=0 bash -c '
  source "$1/share/workers/copilot.sh"
  adapter_parse
' _ "$ROOT" >/dev/null 2>&1
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && jq -e '
  .status == "SUCCESS"
  and .usage.input_tokens == 81397 and .usage.output_tokens == 627
  and .usage.cache_read_tokens == 64736 and .usage.total_tokens == 82024
  and .usage.thinking_tokens == 231
  and .steps == 2 and .model_used == "claude-sonnet-4"
  and .conversation_id == "ses_ours"' "$dir/run/last-run.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "copilot parse reads its session totals"
  PASS=$((PASS + 1))
else
  printf 'FAIL copilot parse reads its session totals: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/run/last-run.json" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

# Without a session log for this worktree the text is all there is.
mkdir -p "$dir/empty" "$dir/run2"
printf 'did it\n' >"$dir/run2/last-run.txt"
set +e
COPILOT_HOME="$dir/empty" WT_PATH="$dir/wt" RUN_DIR="$dir/run2" WORKER_EXIT=0 bash -c '
  source "$1/share/workers/copilot.sh"
  adapter_parse
' _ "$ROOT" >/dev/null 2>&1
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && jq -e '
  .status == "SUCCESS" and (.response | contains("did it"))' \
  "$dir/run2/last-run.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "copilot parse without a session keeps the text"
  PASS=$((PASS + 1))
else
  printf 'FAIL copilot parse without a session keeps the text: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/run2/last-run.json" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

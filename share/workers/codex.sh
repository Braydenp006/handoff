# codex — OpenAI Codex CLI (`codex exec`). Flags read from codex-cli 0.172.0.
#
# Verified: the flags below come from `codex exec --help` on that version.
# Not verified: the JSONL event shape, which is parsed defensively below. Run one
# tiny task and check .handoff/runs/<branch>/last-run.json before trusting it.
#
# resume is a subcommand (`codex exec resume <id> <prompt>`), not a flag, so the
# harness's "does this worker resume" check looks for the word resume.

adapter_provider="openai"
adapter_resume_flag="resume"
adapter_help="exec" # `codex --help` lists subcommands; `codex exec --help` lists the token
adapter_effort_flag="-c model_reasoning_effort"
adapter_raw="last-run.events.json"

adapter_validate() {
  if [[ "$MAX_TURNS_SET" -eq 1 || "$MAX_PRICE_SET" -eq 1 ]]; then
    echo "error: --max-turns and --max-price are for vibe only; codex runs until it stops" >&2
    return 1
  fi
  return 0
}

adapter_args() {
  local prompt="$1" conv="$2"
  local effort=""
  case "$EFFORT" in
  "") ;;
  low | medium | high) effort="$EFFORT" ;;
  # codex knows three levels; map the top two down rather than error.
  xhigh | max) effort="high" ;;
  esac

  ARGS=("$WORKER_CMD" exec)
  # `codex exec resume` does not accept --json or --output-schema (checked in
  # 0.172.0), so a resumed round prints text and adapter_parse keeps it as-is.
  if [[ -n "$conv" ]]; then
    ARGS+=(resume "$conv" "$prompt")
  else
    ARGS+=(--json --output-schema "$SCHEMA" "$prompt")
  fi
  ARGS+=(
    # The harness already isolates the run in a git worktree with commit and
    # push hooks; without this, a headless run blocks on its approval prompts.
    --dangerously-bypass-approvals-and-sandbox
  )
  [[ -n "$MODEL" ]] && ARGS+=(--model "$MODEL")
  [[ -n "$effort" ]] && ARGS+=(-c "model_reasoning_effort=\"$effort\"")
  return 0
}

adapter_parse() {
  local f="$RUN_DIR/last-run.events.json" ok="ERROR"
  [[ "${WORKER_EXIT:-1}" -eq 0 ]] && ok="SUCCESS"
  # A resumed round prints plain text (no --json available there): keep it as the
  # summary rather than pretending the event parse succeeded.
  if [[ -s "$f" ]] && ! jq -e -s 'type == "array" and length > 0' "$f" >/dev/null 2>&1; then
    jq -n --arg st "$ok" --rawfile t "$f" '{status: $st, response: ($t | .[0:1200])}' \
      >"$RUN_DIR/last-run.json"
    return 0
  fi
  jq -s --arg st "$ok" '
    # Agent text has been spelled .item.text (current) and .msg.message (older).
    def said: (.item.text // .msg.message // .text // .message // empty);
    def istxt: ((.type == "item.completed" and (.item.type // "") == "agent_message")
                or (.msg.type // "") == "agent_message"
                or (.type // "") == "agent_message");
    ([.[] | select(istxt) | said] | map(select(type == "string" and length > 0))) as $msgs
    | ([.[] | .usage // empty] | last // {}) as $u
    | {
        status: $st,
        response: ($msgs | last // ""),
        usage: {
          input_tokens: ($u.input_tokens // $u.prompt_tokens // 0),
          cache_read_tokens: ($u.cached_input_tokens // $u.cache_read_input_tokens // 0),
          output_tokens: ($u.output_tokens // $u.completion_tokens // 0),
          thinking_tokens: ($u.reasoning_tokens // 0),
          total_tokens: (($u.input_tokens // $u.prompt_tokens // 0)
                         + ($u.output_tokens // $u.completion_tokens // 0))
        },
        conversation_id: ([.[] | .thread_id // .thread.id // .session_id // empty] | last // ""),
        steps: ([.[] | select(istxt)] | length),
        cost_usd: ($u.total_cost_usd // 0),
        model_used: ([.[] | .model // empty] | last // ""),
        provider: "",
        outcome: ""
      }' "$f" >"$f.out" 2>/dev/null || : >"$f.out"
  if [[ -s "$f.out" ]]; then mv "$f.out" "$RUN_DIR/last-run.json"; else
    jq -n --arg st "$ok" '{status: $st, response: ""}' >"$RUN_DIR/last-run.json"
  fi
  return 0
}

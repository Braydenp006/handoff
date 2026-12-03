# claude — Claude Code CLI (`claude -p`). Flags read from 2.1.332.
#
# Verified: the flags below come from `claude --help` on that version.
# Not verified here: the result shape, which is parsed defensively. `claude -p`
# spends real quota, so check one run's last-run.json before trusting the cost
# and token columns.

adapter_provider="anthropic"
adapter_resume_flag="--resume"
adapter_effort_flag="--effort"
adapter_raw="last-run.json"

adapter_validate() {
  if [[ "$MAX_TURNS_SET" -eq 1 || "$MAX_PRICE_SET" -eq 1 ]]; then
    echo "error: --max-turns and --max-price are for vibe only; bound claude with --timeout" >&2
    return 1
  fi
  return 0
}

adapter_args() {
  local prompt="$1" conv="$2"
  ARGS=(
    "$WORKER_CMD" -p "$prompt"
    --output-format json
    # Same trust model as every other adapter: a worktree of its own with
    # commit and push refused by git hooks, so no interactive prompts.
    --dangerously-skip-permissions
  )
  [[ -n "$MODEL" ]] && ARGS+=(--model "$MODEL")
  [[ -n "$EFFORT" ]] && ARGS+=(--effort "$EFFORT")
  [[ -n "$conv" ]] && ARGS+=(--resume "$conv")
  return 0
}

adapter_parse() {
  local f="$RUN_DIR/last-run.json" ok="ERROR"
  [[ "${WORKER_EXIT:-1}" -eq 0 ]] && ok="SUCCESS"
  if [[ -s "$f" ]] && jq -e 'type == "object"' "$f" >/dev/null 2>&1; then
    jq --arg st "$ok" '
      {
        status: (if (.is_error // false) or (($subtype // "success") != "success")
                 then "ERROR" else $st end),
        response: (.result // ""),
        usage: {
          input_tokens: (.usage.input_tokens // 0),
          cache_read_tokens: (.usage.cache_read_input_tokens // 0),
          output_tokens: (.usage.output_tokens // 0),
          thinking_tokens: 0,
          total_tokens: ((.usage.input_tokens // 0) + (.usage.output_tokens // 0))
        },
        conversation_id: (.session_id // ""),
        steps: (.num_turns // 0),
        cost_usd: (.total_cost_usd // 0),
        model_used: (.model // ""),
        provider: "",
        outcome: ($subtype // "")
      }' "$f" >"$f.out" 2>/dev/null && mv "$f.out" "$RUN_DIR/last-run.json"
  else
    jq -n --arg st "$ok" --rawfile err "$RUN_DIR/last-run.stderr" \
      '{status: $st, response: ($err | .[0:1200])}' >"$RUN_DIR/last-run.json" 2>/dev/null ||
      : >"$RUN_DIR/last-run.json"
  fi
  return 0
}

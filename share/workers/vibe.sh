# vibe — Mistral Vibe CLI. Two channels: the message log on stdout, and
# export.json (written to --output-dir) with usage, cost, steps and the outcome.

adapter_provider="mistral"
adapter_resume_flag="--resume"
adapter_effort_flag="--thinking"
adapter_raw="last-run.raw.json"

adapter_validate() {
  [[ "$MAX_TURNS" =~ ^[0-9]+$ ]] || {
    echo "error: --max-turns must be a whole number" >&2
    return 1
  }
  [[ "$MAX_PRICE" =~ ^[0-9]+([.][0-9]+)?$ ]] || {
    echo "error: --max-price must be a dollar amount, such as 0.50" >&2
    return 1
  }
  return 0
}

adapter_args() {
  local prompt="$1" conv="$2"
  # Vibe may count turns over the whole session, so raise the cap by one
  # MAX_TURNS for every resumed round; a per-run count still stops at the cap.
  # Its --max-price is a no-op while the model's catalogue price is 0, which is
  # the case for every Mistral-hosted model here, so --max-turns and
  # --time-limit are the brakes that actually hold. --auto-approve is required:
  # without it a headless tool call is silently denied. The model and thinking
  # level are fixed when the session starts, so passing either on a resume is a
  # usage error.
  ARGS=(
    "$WORKER_CMD"
    -p "$prompt"
    --auto-approve
    --output json
    --output-dir "$RUN_DIR/vibe-out"
    --max-turns "$ROUND_MAX_TURNS"
    --time-limit "$ROUND_TIMEOUT"
  )
  if [[ -n "$conv" ]]; then
    ARGS+=(--resume "$conv")
  else
    [[ -n "$MODEL" ]] && ARGS+=(--model "$MODEL")
    [[ -n "$EFFORT" ]] && ARGS+=(--thinking "$EFFORT")
  fi
  [[ -n "$MAX_PRICE" ]] && ARGS+=(--max-price "$MAX_PRICE")
  return 0
}

adapter_parse() {
  local export="$RUN_DIR/vibe-out/export.json"
  if [[ -f "$export" ]]; then
    jq -n --argjson dur "${RUN_ELAPSED:-0}" \
      --slurpfile ex "$export" --slurpfile run "$RUN_DIR/last-run.raw.json" '
      ($ex[0] // {}) as $e
      | ($run[0] // []) as $m
      | (($m | map(select(.type == "message" and .role == "assistant")) | last) // {content: []}) as $last
      | {
          status: (if ($e.outcome // "") == "finished" then "SUCCESS" else "ERROR" end),
          response: ($last.content | map(select(.type == "text") | .text) | join("\n")),
          usage: {
            input_tokens: ($e.usage.input_tokens // 0),
            cache_read_tokens: ($e.usage.cached_input_tokens // 0),
            output_tokens: ($e.usage.output_tokens // 0),
            total_tokens: ($e.usage.total_tokens // 0)
          },
          conversation_id: ($e.session_id // ""),
          duration_seconds: $dur,
          steps: ($e.steps // 0),
          cost_usd: ($e.cost_usd // 0),
          outcome: ($e.outcome // ""),
          stop_reason: ($e.stop_reason // ""),
          model_used: ($e.config.active_model // ""),
          provider: ""
        }' >"$RUN_DIR/last-run.json" 2>/dev/null || : >"$RUN_DIR/last-run.json"
  else
    # No export.json means the run never started (auth or config error): its
    # stderr is the whole story, so put it where the report looks for a summary.
    jq -n --rawfile err "$RUN_DIR/last-run.stderr" \
      '{status: "ERROR", response: ($err | .[0:1200])}' \
      >"$RUN_DIR/last-run.json" 2>/dev/null || : >"$RUN_DIR/last-run.json"
  fi
  return 0
}

# --- quota -------------------------------------------------------------------
# Vibe reports what a run cost (export.json), never how much of a plan is left:
# there is no window, credit or reset surface in the CLI or on disk. So this is a
# stated gap rather than a number nobody published.
adapter_quota() {
  printf '%s' '{"reason": "vibe reports per-run cost, not plan windows"}'
}

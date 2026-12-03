# agy — Gemini Hydrogen. Stdout is already the canonical report, because the
# harness passes --output-format json --json-schema.

adapter_provider="google"
adapter_resume_flag="--conversation"
adapter_effort_flag="--effort"
adapter_sandbox_flag="--sandbox"
adapter_raw="last-run.json"

adapter_validate() {
  if [[ "$MAX_TURNS_SET" -eq 1 || "$MAX_PRICE_SET" -eq 1 ]]; then
    echo "error: --max-turns and --max-price are for vibe only" >&2
    return 1
  fi
  return 0
}

adapter_args() {
  local prompt="$1" conv="$2"
  ARGS=(
    "$WORKER_CMD"
    -p "$prompt"
    --mode accept-edits
    --dangerously-skip-permissions
    --output-format json
    --json-schema "$SCHEMA"
    --print-timeout "${ROUND_TIMEOUT}s"
  )
  [[ -n "$MODEL" ]] && ARGS+=(--model "$MODEL")
  [[ -n "$EFFORT" ]] && ARGS+=(--effort "$EFFORT")
  [[ -n "$conv" ]] && ARGS+=(--conversation "$conv")
  [[ "$SANDBOX" -eq 1 ]] && ARGS+=(--sandbox)
  return 0
}

# stdout is the report: nothing to fold, except the model name, which agy
# reports as .model when it reports it at all.
adapter_parse() {
  local f="$RUN_DIR/last-run.json"
  [[ -s "$f" ]] || return 0
  jq -e 'type == "object"' "$f" >/dev/null 2>&1 || return 0
  if jq -e 'has("model")' "$f" >/dev/null 2>&1; then
    jq '.model_used = (.model // "")' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
  fi
  return 0
}

# agy has no outcome vocabulary of its own here, so a timeout shows up as text.
adapter_cap() {
  [[ "${WORKER_EXIT:-0}" -ne 0 ]] || return 1
  grep -qiE 'print.?timeout|timed out|deadline exceeded' \
    "$RUN_DIR/last-run.stderr" "$RUN_DIR/last-run.json" 2>/dev/null || return 1
  printf 'time limit'
}

# --- quota -------------------------------------------------------------------
# agy keeps its allowance to itself: the CLI refreshes it over gRPC
# (fetchQuotaStatus / retrieveUserQuotaSummary) for its own /usage screen and
# writes neither the numbers nor a reset time to disk. Reading them would mean
# reimplementing a private protocol, so this is a stated gap.
adapter_quota() {
  printf '%s' '{"reason": "agy shows quota only in its own /usage screen"}'
}

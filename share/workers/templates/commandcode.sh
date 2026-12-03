# commandcode — UNKNOWN CLI. I could not verify this one, so nothing here is
# guessed beyond the shape every adapter has in common. Until you fill it in,
# `adapter_ready=0` makes it refuse to run rather than produce a plausible file
# of nonsense.
#
# Fill in, in this order, from `<cli> --help`:
#   1. the non-interactive subcommand (exec / run / -p)
#   2. the machine-readable flag (--json / --output-format json)
#   3. the flag that stops permission prompts
#   4. how to resume a session, and what identifies one
#   5. the field names in the output (tokens, cost, session id)
# Then set adapter_ready=1 and run: handoff doctor && handoff <brief>

adapter_provider="commandcode"
adapter_resume_flag=""   # TODO: the token that resumes, or "" if it cannot
adapter_effort_flag=""   # TODO: the effort flag, or "" if none
adapter_raw="last-run.json"
adapter_ready=0          # TODO: 1 once a real run parses correctly

adapter_validate() {
  if [[ "${adapter_ready:-0}" -ne 1 ]]; then
    echo "error: the commandcode adapter is unfinished; edit share/workers/templates/commandcode.sh" >&2
    return 1
  fi
  return 0
}

adapter_args() {
  local prompt="$1" conv="$2"
  ARGS=(
    "$WORKER_CMD" exec "$prompt"   # TODO: the real non-interactive invocation
    --json                          # TODO: the real output flag
    # TODO: the real auto-approve flag; the harness already isolates the run in a
    # worktree with commit and push hooks.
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
    jq --arg st "$ok" '{
      status: $st,
      response: (.result // .text // ""),           # TODO: the real field
      usage: {
        input_tokens: (.usage.input_tokens // 0),   # TODO: the real fields
        cache_read_tokens: (.usage.cached_input_tokens // 0),
        output_tokens: (.usage.output_tokens // 0),
        thinking_tokens: 0,
        total_tokens: ((.usage.input_tokens // 0) + (.usage.output_tokens // 0))
      },
      conversation_id: (.session_id // ""),         # TODO: the real field
      steps: 0,
      cost_usd: (.cost_usd // 0),
      model_used: (.model // ""),
      provider: "",
      outcome: ""
    }' "$f" >"$f.out" 2>/dev/null && mv "$f.out" "$RUN_DIR/last-run.json"
  else
    jq -n --arg st "$ok" '{status: $st, response: ""}' >"$RUN_DIR/last-run.json"
  fi
  return 0
}

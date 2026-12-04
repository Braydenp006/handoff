# copilot — GitHub Copilot CLI. It prints plain text, so there is no token usage
# and no structured report: the diff and the acceptance command are the truth.
#
# shortcut: these flags come from its docs and were not run here (not installed
# yet); try --dry-run, then one tiny task, when access arrives.

adapter_provider="github"
adapter_resume_flag="--resume"
adapter_effort_flag="" # no such flag
adapter_raw="last-run.txt"

adapter_validate() {
  if [[ -n "$EFFORT" ]]; then
    echo "error: --effort is for agy, vibe and opencode; copilot has no such flag" >&2
    return 1
  fi
  return 0
}

# No listing command (`copilot models` is rejected; the interactive `-i` path is
# the only one that shows them). It accepts a name, or `auto` to choose per task,
# which is a real answer worth writing down.
adapter_models() {
  printf '%s\n' \
    "copilot has no non-interactive listing command." \
    "It takes --model <name>, or 'auto' to let it pick per task:" \
    "  handoff config set workers.copilot.default auto" \
    "and check it landed: handoff <brief> --dry-run"
  return 1
}

adapter_args() {
  local prompt="$1" conv="$2"
  ARGS=(
    "$WORKER_CMD"
    -p "$prompt"
    --allow-all-tools --no-ask-user --silent
    --deny-tool='shell(git commit)' --deny-tool='shell(git push)'
  )
  [[ -n "$MODEL" ]] && ARGS+=(--model "$MODEL")
  [[ -n "$conv" ]] && ARGS+=(--resume="$conv")
  return 0
}

# No JSON to read: wrap the text so the rest of the harness is unchanged.
adapter_parse() {
  local status="ERROR"
  [[ "${WORKER_EXIT:-1}" -eq 0 ]] && status="SUCCESS"
  jq -n --rawfile t "$RUN_DIR/last-run.txt" --arg st "$status" \
    '{status: $st, response: ($t | {status: "done", summary: .[0:1200]} | tojson)}' \
    >"$RUN_DIR/last-run.json" 2>/dev/null || : >"$RUN_DIR/last-run.json"
  return 0
}

# --- quota -------------------------------------------------------------------
# The Copilot CLI prints plain text and has no usage or quota surface at all.
adapter_quota() {
  printf '%s' '{"reason": "copilot reports no quota"}'
}

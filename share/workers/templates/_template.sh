#!/usr/bin/env bash
# TEMPLATE — copy to share/workers/<name>.sh, fill in, run `handoff doctor`.
#
# An adapter wraps a CLI that can run one task headlessly. A *provider* alone is
# not enough: something has to own the agent loop (read files, edit, run the
# acceptance command). If the provider has no CLI, point an existing adapter at
# it with `--model` instead of writing one — see templates/README.md.
#
# Checklist before you set adapter_ready=1:
#   1. <cli> --help shows a non-interactive mode (a -p / exec / run subcommand).
#   2. It has a machine-readable output mode (json / jsonl / stream-json).
#   3. It can be told to stop asking for permission (auto / approve / skip).
#   4. It reports (or lets you find) a session id, so --continue-rounds works.
#   5. You ran one tiny task and checked last-run.json for real token counts.

# ---- metadata the harness reads ---------------------------------------------
adapter_provider="example"        # who bills the model: google, mistral, openai, …
adapter_resume_flag="--resume"    # the token that resumes; "" if it cannot
adapter_effort_flag="--effort"    # the flag for reasoning effort; "" if none
adapter_raw="last-run.json"       # file under the run dir that receives stdout
adapter_sandbox_flag=""           # "--sandbox" only if the CLI has one
adapter_state_paths=()            # dirs the CLI writes (sessions, logins); the sandbox lets them through
adapter_ready=0                   # 0 refuses to run; set 1 once it works

# ---- what the harness hands you ---------------------------------------------
# Globals: WORKER_CMD, SCHEMA, RUN_DIR, TIMEOUT, ROUND_TIMEOUT, ROUND_MAX_TURNS,
# MAX_TURNS, MAX_PRICE, SANDBOX, MODEL, EFFORT, WORKER_EXIT (after the round).
# Functions: adapter_args gets <prompt> and <session-to-resume>.

# Optional: what this CLI offers. Print `<id>` or `<id>\t<label>` per line and
# return 0, or return 1 with the instructions a person needs instead (most CLIs
# publish no list). Return 4 / delete this function when you have nothing to say.
# Only write what you ran yourself: `$cli models` on the wrong CLI spends money.
adapter_models() {
  printf '%s\n' \
    "example has no listing command; name a model yourself:" \
    "  handoff config set workers.example.default <id>"
  return 1
}

adapter_validate() {
  # Refuse combinations the CLI cannot honour, and stay harmless until edited.
  if [[ "${adapter_ready:-0}" -ne 1 ]]; then
    echo "error: the example adapter is still a template; see share/workers/templates/README.md" >&2
    return 1
  fi
  if [[ "$MAX_TURNS_SET" -eq 1 || "$MAX_PRICE_SET" -eq 1 ]]; then
    echo "error: --max-turns and --max-price are for vibe only; bound this worker with --timeout" >&2
    return 1
  fi
  return 0
}

adapter_args() {
  local prompt="$1" conv="$2"
  ARGS=(
    "$WORKER_CMD" exec "$prompt"
    --json                       # whatever prints events or one object
    # --auto / --approve / --dangerously-skip-permissions: the harness already
    # isolates the run in a worktree with commit and push hooks.
  )
  [[ -n "$MODEL" ]] && ARGS+=(--model "$MODEL")
  [[ -n "$EFFORT" ]] && ARGS+=(--effort "$EFFORT")
  [[ -n "$conv" ]] && ARGS+=(--resume "$conv")
  return 0
}

adapter_parse() {
  local f="$RUN_DIR/last-run.json" ok="ERROR"
  [[ "${WORKER_EXIT:-1}" -eq 0 ]] && ok="SUCCESS"
  # Fold the CLI's output into the canonical object. Every field may be missing:
  # a renamed key should degrade to zero, never to a crash.
  if [[ -s "$f" ]] && jq -e 'type == "object"' "$f" >/dev/null 2>&1; then
    jq --arg st "$ok" '{
      status: $st,
      response: (.result // .text // .message // ""),
      usage: {
        input_tokens: (.usage.input_tokens // 0),
        cache_read_tokens: (.usage.cached_input_tokens // .usage.cache_read_input_tokens // 0),
        output_tokens: (.usage.output_tokens // 0),
        thinking_tokens: (.usage.reasoning_tokens // 0),
        total_tokens: ((.usage.input_tokens // 0) + (.usage.output_tokens // 0))
      },
      conversation_id: (.session_id // .thread_id // ""),
      steps: (.steps // .num_turns // 0),
      cost_usd: (.total_cost_usd // .cost_usd // 0),
      model_used: (.model // ""),
      provider: "",
      outcome: ""
    }' "$f" >"$f.out" 2>/dev/null && mv "$f.out" "$RUN_DIR/last-run.json"
  else
    jq -n --arg st "$ok" '{status: $st, response: ""}' >"$RUN_DIR/last-run.json"
  fi
  return 0
}

# Optional: name the cap that stopped this round, so the harness can resume it
# instead of treating it as a hard failure. Return 1 for "not a cap".
adapter_cap() {
  return 1
}

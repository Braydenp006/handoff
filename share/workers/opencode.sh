# opencode — OpenCode CLI (`opencode run`), learned from opencode v2.4.3 --help.
#
# --format json emits one event per line. The shape below is read defensively:
# text chunks come from `text` events, tokens and cost from `step_finish`, and
# the session id from every event, so a changed field degrades to a zero rather
# than a parse error.
#
# Two things to know:
#   - there is no turn or time cap flag, so the harness's own `timeout` is the
#     only brake; a killed run exits 124 and is reported as a time limit.
#   - `--worktree` exists and must never be passed: the harness already runs the
#     worker inside its own worktree.

adapter_provider="" # carried by the model string, provider/model
adapter_resume_flag="--session"
adapter_effort_flag="" # effort lives in the model variant, not a flag
adapter_raw="last-run.events.json"

adapter_validate() {
  if [[ -n "$EFFORT" ]]; then
    echo "error: opencode has no effort flag; put the variant in --model provider/model#variant" >&2
    return 1
  fi
  if [[ "$MAX_TURNS_SET" -eq 1 || "$MAX_PRICE_SET" -eq 1 ]]; then
    echo "error: --max-turns and --max-price are for vibe only; opencode is bounded by --timeout" >&2
    return 1
  fi
  return 0
}

# `opencode models` prints one `provider/model` per line and nothing else, so
# the id is the whole line: no separate label to show.
adapter_models() {
  local list
  list="$("${WORKER_CMD:-opencode}" models 2>/dev/null |
    awk 'NF == 1 && $1 ~ /^[A-Za-z0-9][A-Za-z0-9._:\/-]*$/ { print $1 }')"
  if [[ -n "${list:-}" ]]; then
    printf '%s\n' "$list"
    return 0
  fi
  printf '%s\n' \
    "opencode lists its models itself: opencode models" \
    "then set one: handoff config set workers.opencode.default provider/model"
  return 1
}

adapter_args() {
  local prompt="$1" conv="$2"
  ARGS=("$WORKER_CMD" run "$prompt" --format json --auto)
  [[ -n "$MODEL" ]] && ARGS+=(--model "$MODEL")
  if [[ -n "$conv" ]]; then
    ARGS+=(--session "$conv")
  else
    # Keep scripted sessions out of the interactive session list.
    ARGS+=(--archived)
  fi
  return 0
}

adapter_parse() {
  local f="$RUN_DIR/last-run.events.json" ok="ERROR"
  [[ "${WORKER_EXIT:-1}" -eq 0 ]] && ok="SUCCESS"
  jq -s --arg st "$ok" --arg mreq "${MODEL:-}" '
    def num(x): if (x | type) == "number" then x else 0 end;
    ([.[] | select(.type == "text") | (.part.text // empty)] | join("\n")) as $text
    | ([.[] | select(.type == "step_finish") | .part]) as $fin
    | {
        status: $st,
        response: $text,
        usage: {
          input_tokens: ([$fin[] | num(.tokens.input)] | add // 0),
          cache_read_tokens: ([$fin[] | num(.tokens.cache.read)] | add // 0),
          output_tokens: ([$fin[] | num(.tokens.output)] | add // 0),
          thinking_tokens: ([$fin[] | num(.tokens.reasoning)] | add // 0),
          total_tokens: ([$fin[] | num(.tokens.input) + num(.tokens.output)] | add // 0)
        },
        conversation_id: ([.[] | (.sessionID // .session_id // empty)] | last // ""),
        steps: ($fin | length),
        cost_usd: ([$fin[] | num(.cost)] | add // 0),
        model_used: ([.[] | (.part.modelID // .part.model // empty)] | last // ""),
        # The event stream carries no provider, but "provider/model" is the
        # documented model format, so the request itself names it.
        provider: (([.[] | (.part.providerID // empty)] | last)
                   // (if ($mreq | contains("/")) then ($mreq | split("/")[0]) else "" end)
                   // ""),
        outcome: ""
      }' "$f" >"$f.out" 2>/dev/null || : >"$f.out"
  if [[ -s "$f.out" ]]; then mv "$f.out" "$RUN_DIR/last-run.json"; else
    jq -n --arg st "$ok" '{status: $st, response: ""}' >"$RUN_DIR/last-run.json"
  fi
  return 0
}

# --- quota -------------------------------------------------------------------
# OpenCode has no plan windows of its own: the worker is whatever provider the
# model names. OpenRouter is the one that publishes a documented credit endpoint,
# so that is the only allowance this adapter can report, and only when its key is
# in opencode's own auth store. Nothing here guesses at OpenAI or Google billing.
adapter_quota_probe() {
  local auth="" key body
  local candidates=(
    "${XDG_DATA_HOME:-$HOME/.local/share}/opencode/auth.json"
    "$HOME/.config/opencode/auth.json"
  )
  local c
  for c in "${candidates[@]}"; do
    if [[ -f "$c" ]]; then
      auth="$c"
      break
    fi
  done
  [[ -n "$auth" ]] || {
    echo "no opencode auth store (looked in ${candidates[0]})" >&2
    return 1
  }
  key="$(jq -r '.openrouter.key // empty' "$auth" 2>/dev/null)"
  [[ -n "$key" ]] || {
    echo "opencode has no openrouter key" >&2
    return 1
  }
  command -v curl >/dev/null 2>&1 || {
    echo "curl is not on PATH" >&2
    return 1
  }
  body="$(curl -sS -m 10 -H "Authorization: Bearer $key" \
    https://openrouter.ai/api/v1/credits 2>/dev/null)" || {
    echo "openrouter did not answer" >&2
    return 1
  }
  printf '%s' "$body" | jq -ce '
    if (.data.total_credits | type) != "number" then error("no credits in the payload")
    else
      {source: "openrouter.ai/api/v1/credits", observed_at: null,
       windows: [{kind: "prepaid", label: "credits", window_s: null,
         used_percentage: null, resets_at: null,
         limit: .data.total_credits, used: .data.total_usage,
         remaining: ((.data.total_credits - (.data.total_usage // 0)) * 100 | round / 100),
         unit: "usd", note: "prepaid credits; they have no reset window"}]}
    end
  '
}

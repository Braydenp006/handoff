# vibe — Mistral Vibe CLI. Two channels: the message log on stdout, and
# export.json (written to --output-dir) with usage, cost, steps and the outcome.

adapter_provider="mistral"
adapter_resume_flag="--resume"
adapter_effort_flag="--thinking"
adapter_raw="last-run.raw.json"
# The sandbox lets the CLI write these (its sessions, logins, settings).
adapter_state_paths=("${VIBE_HOME:-$HOME/.vibe}")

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

# No listing subcommand (`vibe models` starts an interactive session), so the
# aliases are not readable from here. Vibe refuses an alias it does not know and
# prints the ones this machine has — before it calls a model, so it costs
# nothing — and the same aliases sit in its own config.
adapter_models() {
  printf '%s\n' \
    "vibe has no listing subcommand; it takes a model alias (--model <ALIAS>)." \
    "An alias it does not know is refused with the list it does know, before any" \
    "request is sent, and the aliases are also in ~/.vibe/config.toml:" \
    "  handoff config set workers.vibe.default <alias>" \
    "a model is fixed when a session starts, so it applies to new sessions only."
  return 1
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
  )
  # A 0 timeout is no limit: the turn cap bounds the round instead.
  [[ "${ROUND_TIMEOUT:-0}" -gt 0 ]] && ARGS+=(--time-limit "$ROUND_TIMEOUT")
  if [[ -n "$conv" ]]; then
    ARGS+=(--resume "$conv")
  else
    [[ -n "$MODEL" ]] && ARGS+=(--model "$MODEL")
    [[ -n "$EFFORT" ]] && ARGS+=(--thinking "$EFFORT")
    # workers.vibe.slim: only the tools a brief needs (Vibe searches through
    # bash; it has no grep tool) and a short prompt in place of Vibe's own.
    # Fixed when the session starts, like the model, so a resume keeps them.
    if [[ "${VIBE_SLIM:-}" == "true" ]]; then
      ARGS+=(--enabled-tools read_file --enabled-tools write_file
        --enabled-tools edit --enabled-tools bash
        --system-prompt-file "$SHARE_DIR/workers/vibe-system.md")
    fi
  fi
  [[ -n "$MAX_PRICE" ]] && ARGS+=(--max-price "$MAX_PRICE")
  [[ -n "${VIBE_MAX_TOKENS:-}" ]] && ARGS+=(--max-tokens "$VIBE_MAX_TOKENS")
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
# The CLI itself reports what a run cost (export.json) and nothing about the plan:
# `vibe config` has only a schema, and the hosted models carry price 0. But the
# key Vibe already uses reads the budget behind the plan, so a probe can ask:
#
#   GET https://api.mistral.ai/v1/billing/budget     (Bearer $MISTRAL_API_KEY)
#   {"vibe_budget": {"usage_percentage": 4.586, "initial_budget": 150.0,
#                    "currency": "USD", "reset_at": "2027-01-01T00:00:00Z",
#                    "payg_enabled": false},
#    "api_budget":  {"usage_percentage": 0.0, "initial_budget": 15.0, ...}}
#
# usage_percentage is a PERCENTAGE (4.586 means 4.59%), the opposite of agy's
# fractions, and reset_at is the next cycle boundary - so
# both budgets map to monthly windows in dollars. Nothing is on disk to read, so
# the offline hook states the gap and the probe is where the number comes from.
adapter_quota() {
  printf '%s' '{"reason": "vibe keeps usage on Mistral'"'"'s side; --live asks the billing api (needs MISTRAL_API_KEY)"}'
}

adapter_quota_probe() {
  local key="${MISTRAL_API_KEY:-}" envf="${VIBE_HOME:-$HOME/.vibe}/.env" body code
  if [[ -z "$key" && -f "$envf" ]]; then
    # Vibe's own store, read the way dotenv writes it: no quotes, an optional
    # `export`, possibly CRLF. The value is used and never printed.
    key="$(sed -n 's/^[[:space:]]*\(export[[:space:]]\{1,\}\)\{0,1\}MISTRAL_API_KEY[[:space:]]*=[[:space:]]*//p' \
      "$envf" 2>/dev/null | tail -1 | tr -d '\r' | sed 's/^["'"'"']//; s/["'"'"']$//')"
  fi
  [[ -n "$key" ]] || {
    echo "no MISTRAL_API_KEY in the environment or in $envf" >&2
    return 1
  }
  command -v curl >/dev/null 2>&1 || {
    echo "curl is not on PATH" >&2
    return 1
  }
  # The key goes in on stdin (-H @-), so it never shows in the process list.
  body="$(curl -sS -m 12 -w '\n%{http_code}' https://api.mistral.ai/v1/billing/budget \
    -H @- <<<"Authorization: Bearer $key" 2>/dev/null)" || {
    echo "the billing endpoint did not answer" >&2
    return 1
  }
  code="${body##*$'\n'}"
  body="${body%$'\n'*}"
  [[ "$code" == "200" ]] || {
    echo "billing endpoint returned HTTP $code" >&2
    return 1
  }
  printf '%s' "$body" | jq -ce '
    def money($n): ($n * 100 | round) / 100;
    def win($b; $label):
      if ($b.initial_budget | type) == "number" and $b.initial_budget > 0 then
        (money((($b.usage_percentage // 0) * $b.initial_budget) / 100)) as $used
        | {kind: "monthly", label: $label, window_s: 2592000,
           used_percentage: (if ($b.usage_percentage | type) == "number"
                             then money($b.usage_percentage) else null end),
           resets_at: ($b.reset_at // null),
           limit: $b.initial_budget, used: $used,
           remaining: (money($b.initial_budget - $used)),
           unit: "usd",
           note: ("mistral billing api \u00b7 " + ($b.currency // "usd")
                  + (if $b.payg_enabled then " \u00b7 pay-as-you-go on" else "" end))}
      else empty end;
    {source: "api.mistral.ai/v1/billing/budget", observed_at: null,
     windows: ([win(.vibe_budget; "vibe budget"),
                # A pay-as-you-go budget that has never been spent is not a
                # window worth a line; one that has been is.
                (if ((.api_budget.usage_percentage // 0) > 0)
                 then win(.api_budget; "api budget") else empty end)]
               | map(select(. != null)))}
    | if (.windows | length) == 0
      then error("the billing endpoint printed no budget") else . end
  ' || {
    echo "the billing endpoint printed something unexpected" >&2
    return 1
  }
}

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
# The sandbox lets the CLI write these (its sessions, logins, settings).
adapter_state_paths=("${CODEX_HOME:-$HOME/.codex}")

adapter_validate() {
  if [[ "$MAX_TURNS_SET" -eq 1 || "$MAX_PRICE_SET" -eq 1 ]]; then
    echo "error: --max-turns and --max-price are for vibe only; codex runs until it stops" >&2
    return 1
  fi
  return 0
}

# No listing command (`codex models` is read as a prompt and wants a terminal),
# and the ids it accepts come from its own config and docs. Say so and stop.
adapter_models() {
  printf '%s\n' \
    "codex has no listing command, so its ids are not readable from here." \
    "It takes one as -m/--model, or through its own config:" \
    "  handoff config set workers.codex.default <model>" \
    "and check it landed: handoff <brief> --model <model> --dry-run"
  return 1
}

# Its own cache is the closest thing to a listing: codex writes the models it
# knows into $CODEX_HOME/models_cache.json, so read the slugs from there. The
# auto-review helper is not a model a run may choose. With no cache, the ids are
# a built-in list, and out of date like any list that cannot be checked.
adapter_known_models() {
  local cache="${CODEX_HOME:-$HOME/.codex}/models_cache.json"
  if [[ -f "$cache" ]] && jq -e '(.models | type) == "array"' "$cache" >/dev/null 2>&1; then
    jq -r '.models[] | select((.slug // "") != "codex-auto-review")
      | "\(.slug)\t\(.display_name // "")"' "$cache" 2>/dev/null
    return 0
  fi
  printf '%s\t%s\n' \
    gpt-6-luna "GPT-6-Luna" \
    gpt-5.6-luna "GPT-5.6-Luna" \
    gpt-5.6-terra "GPT-5.6-Terra" \
    gpt-reserve "GPT-Reserve"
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
    # OpenAI's strict structured output wants every object closed and every
    # property required, so optional fields become nullable in a codex copy.
    local strict="$RUN_DIR/codex.schema.json"
    jq 'del(."$schema") | walk(if type == "object" and .type == "object" and has("properties")
          then (.required as $r | .additionalProperties = false
                | .properties |= with_entries(
                    .key as $k | if (($r // []) | index($k)) then . else .value.type = [.value.type, "null"] end)
                | .required = (.properties | keys))
          else . end)' "$SCHEMA" >"$strict" 2>/dev/null || strict="$SCHEMA"
    ARGS+=(--json --output-schema "$strict" "$prompt")
  fi
  ARGS+=(
    # The harness already isolates the run in a git worktree with commit and
    # push hooks; without this, a headless run blocks on its approval prompts.
    --dangerously-bypass-approvals-and-sandbox
  )
  # workers.codex.slim: every step re-sends codex's own instructions and the
  # definitions of every enabled tool. A brief needs a shell and apply_patch, so
  # the browser, computer-use, image, sub-agent, app, plugin, goal and search
  # tools go, the web search tool is off, AGENTS.md is not loaded (the brief is
  # the whole task), and a short worker prompt replaces the base instructions.
  # Fixed when the session starts, so a resume keeps them.
  if [[ -z "$conv" && "$(jq -r '.workers.codex.slim // empty' "${CONFIG_READ:-/dev/null}" 2>/dev/null)" == "true" ]]; then
    local feature
    for feature in browser_use browser_use_external computer_use image_generation \
      multi_agent apps plugins goals skill_search tool_suggest in_app_browser \
      realtime_conversation; do
      ARGS+=(--disable "$feature")
    done
    ARGS+=(-c 'web_search="disabled"' -c project_doc_max_bytes=0
      -c "model_instructions_file=\"$SHARE_DIR/workers/vibe-system.md\"")
  fi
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

# --- quota -------------------------------------------------------------------
# Codex writes the provider's own rate-limit snapshot into every rollout file as
# a token_count event: rate_limits.primary and .secondary each carry used_percent,
# window_minutes and resets_at (epoch seconds), plus a credits block. So the 5-hour
# and weekly windows are readable offline, with no credential and no network call.
#
# Field names were checked against the strings in codex-cli 0.172.0. This machine
# has no ~/.codex/sessions, so the mapping has not been seen against a real event;
# that is what the "note" on each window is for.
adapter_quota() {
  local home="${CODEX_HOME:-$HOME/.codex}" file snap
  file="$(find "$home/sessions" -type f -name 'rollout-*.jsonl' -printf '%T@\t%p\n' 2>/dev/null |
    sort -n | tail -1 | cut -f2-)"
  [[ -n "$file" && -f "$file" ]] || return 0
  snap="$(jq -c -R 'fromjson? | select((.payload.rate_limits? // .rate_limits?) != null)
    | {at: (.timestamp // null), rl: (.payload.rate_limits // .rate_limits),
       credits: (.credits // .payload.credits // .payload.rate_limits.credits
                 // .rate_limits.credits)}' "$file" 2>/dev/null | tail -1)"
  [[ -n "$snap" ]] || return 0
  printf '%s' "$snap" | jq -c --arg src "codex rollout" '
    def wlabel($m):
      if $m == null then "window"
      elif $m == 300 then "5h"
      elif $m == 10080 then "weekly"
      elif ($m % 1440) == 0 then "\(($m / 1440) | floor)d"
      elif ($m % 60) == 0 then "\(($m / 60) | floor)h"
      else "\($m)m" end;
    def win($o; $fallback; $at):
      if $o == null then empty else
        {kind: "rolling",
         label: wlabel($o.window_minutes // $fallback),
         window_s: (($o.window_minutes // $fallback) as $w | if $w == null then null else $w * 60 end),
         used_percentage: (if ($o.used_percent | type) == "number" then $o.used_percent else null end),
         resets_at: (if ($o.resets_at | type) == "number" then ($o.resets_at | todate) else null end),
         limit: null, used: null, remaining: null, unit: null,
         note: "as of the last token_count event"}
      end;
    {source: $src, observed_at: .at,
     windows: ([win(.rl.primary; 300; .at), win(.rl.secondary; 10080; .at),
       (if (.credits.balance | type) == "number" then
          {kind: "prepaid", label: "credits", window_s: null, used_percentage: null,
           resets_at: null, limit: null, used: null, remaining: .credits.balance,
           unit: "credits",
           note: (if .credits.unlimited then "unlimited plan" else "prepaid; no reset window" end)}
        else empty end)] | map(select(. != null)))}
  '
}

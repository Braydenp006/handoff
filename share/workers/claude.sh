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
# The sandbox lets the CLI write these (its sessions, logins, settings).
adapter_state_paths=("${CLAUDE_CONFIG_DIR:-$HOME/.claude}" "$HOME/.claude.json")

adapter_validate() {
  if [[ "$MAX_TURNS_SET" -eq 1 || "$MAX_PRICE_SET" -eq 1 ]]; then
    echo "error: --max-turns and --max-price are for vibe only; bound claude with --timeout" >&2
    return 1
  fi
  return 0
}

# No listing command: `claude models` is not a subcommand, it is a prompt, and it
# spends a request. The model is picked inside a session with /model, or named
# with --model, so this adapter says how rather than pretending to know the ids.
adapter_models() {
  printf '%s\n' \
    "claude has no listing command (typing 'claude models' sends a prompt, so" \
    "handoff does not). In a session, /model shows what this account has and" \
    "switches to it; from here, name the id you want:" \
    "  handoff config set workers.claude.default <id>   (passed as --model)" \
    "and check it landed: handoff <brief> --model <id> --dry-run"
  return 1
}

# The aliases and the ids the family was known to take when this was written.
# A built-in list, not a reading: `claude models` is a prompt that spends a
# request, so the ids cannot be checked from here and may be out of date.
adapter_known_models() {
  printf '%s\t%s\n' \
    fable "alias: latest Fable" \
    opus "alias: latest Opus" \
    sonnet "alias: latest Sonnet" \
    haiku "alias: latest Haiku" \
    claude-fable-5-2 "Claude Fable 5.2" \
    claude-opus-5-5 "Claude Opus 5.5" \
    claude-sonnet-5-5 "Claude Sonnet 5.5" \
    claude-haiku-5-5 "Claude Haiku 5.5"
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
  # A worker would load the user's memory index, repeat it on every step and read its
  # working rules ("plan and delegate") as its own; the brief is its whole instruction.
  WORKER_ENV+=(CLAUDE_CODE_DISABLE_AUTO_MEMORY=1)
  return 0
}

adapter_parse() {
  local f="$RUN_DIR/last-run.json" ok="ERROR"
  [[ "${WORKER_EXIT:-1}" -eq 0 ]] && ok="SUCCESS"
  if [[ -s "$f" ]] && jq -e 'type == "object"' "$f" >/dev/null 2>&1; then
    jq --arg st "$ok" '
      {
        status: (if (.is_error // false) or ((.subtype // "success") != "success")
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
        outcome: (if .subtype == "success" then "finished" else (.subtype // "") end)
      }' "$f" >"$f.out" 2>/dev/null && mv "$f.out" "$RUN_DIR/last-run.json"
  else
    jq -n --arg st "$ok" --rawfile err "$RUN_DIR/last-run.stderr" \
      '{status: $st, response: ($err | .[0:1200])}' >"$RUN_DIR/last-run.json" 2>/dev/null ||
      : >"$RUN_DIR/last-run.json"
  fi
  return 0
}

# --- quota -------------------------------------------------------------------
# Two sources, and they are not equivalent:
#
#   adapter_quota        offline. Claude Code writes rate_limit_info (resetsAt as
#                        epoch seconds, rateLimitType) only when a limit is
#                        actually hit, so this gives a reset time and no
#                        percentage. Read-only, no credential.
#   adapter_quota_probe  live. The OAuth usage endpoint returns utilisation and
#                        resets_at for both windows, which is exactly what
#                        /usage shows. Undocumented, so a failure is reported and
#                        never guessed at.
adapter_quota() {
  local dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects" f line item best=""
  [[ -d "$dir" ]] || return 0
  # A session file is append-ordered and these run to 60MB+, so the last limit
  # claude reported is the last matching line of the newest file that has one.
  # `tac` reads from the end and grep stops at the first hit, which is why this
  # is milliseconds and not the ~900ms of grepping every recent session from the
  # top. Only one file is opened in the normal case.
  while IFS= read -r f; do
    # Cheap reject first: these files run to tens of MB and most sessions never
    # hit a limit. Only the newest few are considered - an old session's limit is
    # a closed window, and reading the whole tree cost most of a second.
    grep -q -m1 'rate_limit_info' "$f" 2>/dev/null || continue
    line="$(tac "$f" 2>/dev/null | grep -m1 'rate_limit_info')" || continue
    [[ -n "$line" ]] || continue
    item="$(printf '%s\n' "$line" | jq -c '
      select(.timestamp? != null)
      | select((.quotaLimits? // .apiErrorParams.rate_limit_info?) != null)
      | {at: .timestamp, info: (.quotaLimits // .apiErrorParams.rate_limit_info)}' \
      2>/dev/null)"
    [[ -n "$item" ]] || continue
    best="$item"
    break
  done < <(find "$dir" -type f -name '*.jsonl' -mtime -14 -printf '%T@ %p\n' 2>/dev/null |
    sort -rn | head -5 | cut -d' ' -f2-)
  [[ -n "$best" ]] || {
    jq -nc '{reason: "no rate limit in the newest claude sessions; --live asks claude directly"}'
    return 0
  }
  printf '%s' "$best" | jq -c '
    def wlabel($t):
      if $t == null then "window"
      elif ($t | test("five")) then "5h"
      elif ($t | test("seven")) then "weekly"
      else ($t | gsub("_"; " ")) end;
    {source: "claude sessions (last rate_limit_info)", observed_at: .at,
     windows: [{kind: "rolling", label: wlabel(.info.rateLimitType),
       window_s: (if (.info.rateLimitType // "") == "five_hour" then 18000
                  elif (.info.rateLimitType // "") == "seven_day" then 604800 else null end),
       used_percentage: null,
       resets_at: (if (.info.resetsAt | type) == "number" then (.info.resetsAt | todate) else null end),
       limit: null, used: null, remaining: null, unit: null,
       note: "the last limit claude reported; no percentage is written to disk"}]}
  '
}

adapter_quota_probe() {
  local cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}" cred token exp now body code
  cred="$cfg/.credentials.json"
  [[ -f "$cred" ]] || {
    echo "no credential file at $cred" >&2
    return 1
  }
  command -v curl >/dev/null 2>&1 || {
    echo "curl is not on PATH" >&2
    return 1
  }
  token="$(jq -r '.claudeAiOauth.accessToken // empty' "$cred" 2>/dev/null)"
  [[ -n "$token" ]] || {
    echo "no claudeAiOauth.accessToken in $cred" >&2
    return 1
  }
  exp="$(jq -r '.claudeAiOauth.expiresAt // 0' "$cred" 2>/dev/null)"
  now="$(($(date +%s) * 1000))"
  if [[ "$exp" =~ ^[0-9]+$ && "$exp" -gt 0 && "$exp" -lt $((now + 60000)) ]]; then
    echo "claude's stored token has expired; open claude once to refresh it" >&2
    return 1
  fi
  # The token is passed as a header on stdin (-H @-), so it never shows in the
  # process list, and never printed: a failed probe says why, not with what.
  body="$(curl -sS -m 10 -w '\n%{http_code}' https://api.anthropic.com/api/oauth/usage \
    -H @- -H "anthropic-beta: oauth-2025-04-20" <<<"Authorization: Bearer $token" 2>/dev/null)" || {
    echo "the usage endpoint did not answer" >&2
    return 1
  }
  code="${body##*$'\n'}"
  body="${body%$'\n'*}"
  [[ "$code" == "200" ]] || {
    echo "usage endpoint returned HTTP $code" >&2
    return 1
  }
  printf '%s' "$body" | jq -ce '
    def pct($o):
      ($o.utilization_precise // $o.utilization)
      | if type == "number" then . else null end;
    def win($o; $name; $seconds; $kind):
      if $o == null then empty else
        {kind: $kind, label: $name, window_s: $seconds,
         used_percentage: pct($o),
         resets_at: ($o.resets_at // null),
         limit: ($o.limit_dollars // $o.monthly_limit),
         used: ($o.used_dollars // $o.used_credits),
         remaining: ($o.remaining_dollars
                     // (if ($o.monthly_limit != null and $o.used_credits != null)
                         then ($o.monthly_limit - $o.used_credits) else null end)),
         unit: (if ($o.limit_dollars // $o.monthly_limit) != null then "usd" else null end),
         note: null}
      end;
    {source: "api.anthropic.com/api/oauth/usage", observed_at: null,
     windows: ([win(.five_hour; "5h"; 18000; "rolling"),
                win(.seven_day; "weekly"; 604800; "rolling"),
                (if (.extra_usage.monthly_limit // null) != null
                   then {kind: "monthly", label: "monthly", window_s: 2592000,
                         used_percentage: (.extra_usage.utilization
                                           | if type == "number" then . else null end),
                         resets_at: null,
                         limit: .extra_usage.monthly_limit,
                         used: .extra_usage.used_credits,
                         remaining: ((.extra_usage.monthly_limit - .extra_usage.used_credits)
                                     | if type == "number" then . else null end),
                         unit: "usd", note: "included usage credits"}
                   else empty end)] | map(select(. != null)))}
  '
}

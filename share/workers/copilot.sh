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

# `auto` is the one id worth writing down: it is not a name we invented, it is
# what copilot accepts when it should choose per task.
adapter_known_models() {
  printf '%s\t%s\n' auto "Copilot picks per task"
}

adapter_args() {
  local prompt="$1" conv="$2"
  ARGS=(
    "$WORKER_CMD"
    -p "$prompt"
    --allow-all-tools --no-ask-user --silent
    --deny-tool='shell(git commit)' --deny-tool='shell(git push)'
  )
  # workers.copilot.slim: hide the tools a brief never needs (web, sub-agents,
  # workflows, SQL, docs and semantic search), the built-in GitHub MCP server,
  # and repo instruction files. Exclusion rather than a whitelist, because the
  # edit tool's name depends on the model.
  if [[ -z "$conv" && "$(jq -r '.workers.copilot.slim // empty' "${CONFIG_READ:-/dev/null}" 2>/dev/null)" == "true" ]]; then
    # --excluded-tools takes every word up to the next flag, so a flag ends it.
    ARGS+=(--no-custom-instructions
      --excluded-tools web_search web_fetch task write_agent read_agent list_agents
      dynamic_workflows_manage run_dynamic_workflow fetch_copilot_cli_documentation
      search_code_subagent semantic_code_search session_store_sql sql skill
      --disable-builtin-mcps)
  fi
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
# The Copilot CLI prints plain text and has no usage or quota surface, but the
# account's Copilot quota is on GitHub: copilot_internal/user answers with the
# plan and one snapshot per allowance. The token is the first one to hand, and
# it is never printed: a failed probe says why, not with what.
adapter_quota_probe() {
  local token="" body="" code=""
  token="${COPILOT_GITHUB_TOKEN:-}"
  [[ -n "$token" ]] || token="${GH_TOKEN:-}"
  [[ -n "$token" ]] || token="${GITHUB_TOKEN:-}"
  if [[ -z "$token" ]] && command -v gh >/dev/null 2>&1; then
    token="$(gh auth token 2>/dev/null)"
  fi
  [[ -n "$token" ]] || {
    echo "no GitHub token: run gh auth login, or set GH_TOKEN" >&2
    return 1
  }
  body="$(curl -sS -m 10 -w '\n%{http_code}' https://api.github.com/copilot_internal/user \
    -H "Authorization: token $token" 2>/dev/null)" || {
    echo "the copilot endpoint did not answer" >&2
    return 1
  }
  code="${body##*$'\n'}"
  body="${body%$'\n'*}"
  [[ "$code" == "200" ]] || {
    echo "copilot endpoint returned HTTP $code" >&2
    return 1
  }
  printf '%s' "$body" | jq -ce '
    . as $r
    | select(($r.quota_snapshots | type) == "object")
    | {source: "api.github.com/copilot_internal/user", observed_at: null,
       windows: [("premium_interactions", "chat", "completions") as $k
                 | $r.quota_snapshots[$k]
                 | select(. != null and (.unlimited | not))
                 | {kind: "monthly",
                    label: (if $k == "premium_interactions" then "premium requests"
                            else $k end),
                    window_s: 2592000,
                    used_percentage: (100 - .percent_remaining),
                    resets_at: ($r.quota_reset_date_utc // null),
                    limit: .entitlement,
                    used: (.entitlement - .remaining),
                    remaining: .remaining,
                    unit: "requests",
                    note: ("copilot " + ($r.copilot_plan // ""))}]}
    | if (.windows | length) > 0 then .
      else . + {reason: "every copilot quota is unlimited on this plan"} end
  ' || {
    echo "copilot endpoint printed no quota fields" >&2
    return 1
  }
}

# No network: the reading itself comes from the endpoint above, so this says
# where to ask instead of inventing a number.
adapter_quota() {
  printf '%s' '{"reason": "copilot quota is read live: handoff quota --live"}'
}

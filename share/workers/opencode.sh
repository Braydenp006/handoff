# opencode — OpenCode CLI (`opencode run`), learned from opencode v2.4.3 --help.
#
# --format json emits one event per line. The shape below is read defensively:
# text chunks come from `text` events, tokens and cost from `step_finish`, and
# the session id from every event, so a changed field degrades to a zero rather
# than a parse error.
#
# Three things to know:
#   - `run` has no step flag, but with `--standalone` it reads the inline config
#     in OPENCODE_CONFIG_CONTENT, and an agent there with "steps": N stops after
#     N steps. `--agent handoff` picks it, so --max-turns is the step cap. The
#     harness's `timeout` stays the brake of last resort: a killed run exits 124
#     and is reported as a time limit.
#   - the same agent denies the web tools and subagents, so a worker cannot
#     fetch the network or fan out on its own.
#   - `--worktree` exists and must never be passed: the harness already runs the
#     worker inside its own worktree.

adapter_provider="" # carried by the model string, provider/model
adapter_resume_flag="--session"
adapter_effort_flag="" # effort lives in the model variant, not a flag
adapter_raw="last-run.events.json"
# The sandbox lets the CLI write these (its sessions, logins, settings).
adapter_state_paths=("${XDG_DATA_HOME:-$HOME/.local/share}/opencode" "${XDG_CONFIG_HOME:-$HOME/.config}/opencode" "${XDG_STATE_HOME:-$HOME/.local/state}/opencode")

adapter_validate() {
  if [[ -n "$EFFORT" ]]; then
    echo "error: opencode has no effort flag; put the variant in --model provider/model#variant" >&2
    return 1
  fi
  if [[ "$MAX_PRICE_SET" -eq 1 ]]; then
    echo "error: --max-price is for vibe only; opencode is bounded by --max-turns and --timeout" >&2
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
  local prompt="$1" conv="$2" cfg
  # The step cap and the tool policy live in one config-defined agent: there is
  # no flag for either. Only a `--standalone` server reads this inline JSON (the
  # background service does not); it is merged over the user's own config, and
  # OPENCODE_DISABLE_CLAUDE_CODE keeps ~/.claude instructions and skills out.
  # workers.opencode.slim: the agent also carries the short worker prompt in
  # place of opencode's own.
  local prompt_file=""
  if [[ "$(jq -r '.workers.opencode.slim // empty' "${CONFIG_READ:-/dev/null}" 2>/dev/null)" == "true" ]]; then
    prompt_file="$SHARE_DIR/workers/vibe-system.md"
  fi
  cfg="$(jq -nc --argjson n "${MAX_TURNS:-20}" --arg pf "$prompt_file" '{
    agent: {handoff: ({mode: "primary", description: "handoff worker",
                       steps: $n,
                       permission: {webfetch: "deny", websearch: "deny", task: "deny"}}
                      + (if $pf == "" then {} else {prompt: ("{file:" + $pf + "}")} end))}}')"
  ARGS=("OPENCODE_CONFIG_CONTENT=$cfg" "OPENCODE_DISABLE_CLAUDE_CODE=1"
    "$WORKER_CMD" run "$prompt" --format json --auto --standalone --agent handoff)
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
  jq -s --arg st "$ok" --arg mreq "${MODEL:-}" --argjson cap "${MAX_TURNS:-20}" '
    def num(x): if (x | type) == "number" then x else 0 end;
    ([.[] | select(.type == "text") | (.part.text // empty)] | join("\n")) as $text
    | ([.[] | select(.type == "step_finish") | .part]) as $fin
    # A provider refusal is an event of its own; the CLI still exits 0 for it.
    | ([.[] | select(.type == "error")] | last) as $err
    | {
        status: (if $err == null then $st else "ERROR" end),
        response: (if ($text | length) > 0 then $text
                   elif $err != null then (($err.error // {}) | .message // "")
                   else "" end),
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
        # Hitting the step cap leaves no error behind: the run ends cleanly one
        # step short of the work, so the count is the only evidence. The
        # harness resumes it with --session.
        outcome: (if $err == null and ($fin | length) >= $cap then "turn_limit"
                  elif $err == null then ""
                  elif (($err.error // {}) as $e
                        | ($e.type == "provider.free-limit"
                           or (($e.status // "") | tostring) == "429"))
                  then "quota_limit"
                  else "error" end)
      }' "$f" >"$f.out" 2>/dev/null || : >"$f.out"
  if [[ -s "$f.out" ]]; then mv "$f.out" "$RUN_DIR/last-run.json"; else
    jq -n --arg st "$ok" '{status: $st, response: ""}' >"$RUN_DIR/last-run.json"
  fi
  return 0
}

# --- quota -------------------------------------------------------------------
# OpenCode has no plan windows of its own: the worker is whatever provider the
# model names. Two allowances are visible from this machine. OpenRouter publishes
# a documented credit endpoint, but only when its key is in opencode's auth store.
# Every `opencode/*` model shares one free daily limit, which opencode writes down
# in its own SQLite database as the turns it ran and the hits it took. Nothing
# here guesses at OpenAI or Google billing.

# The shared free-model allowance, estimated from what this device ran. Only the
# provider id, the error kind and the times are read: never message content.
opencode_free_window() {
  local db="${XDG_DATA_HOME:-$HOME/.local/share}/opencode/opencode.db"
  if [[ ! -f "$db" ]]; then
    echo "no opencode db at $db" >&2
    return 1
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    echo "python3 is not on PATH" >&2
    return 1
  fi
  python3 - "$db" <<'PY'
import json
import sqlite3
import sys
from datetime import datetime, timedelta, timezone


def fail(msg):
    print(msg, file=sys.stderr)
    raise SystemExit(1)


def day_start(ms):
    """The latest 00:15:00 UTC at or before this epoch-ms instant."""
    d = datetime.fromtimestamp(ms / 1000, tz=timezone.utc)
    s = d.replace(hour=0, minute=15, second=0, microsecond=0)
    if s > d:
        s -= timedelta(days=1)
    return s


def iso(d):
    return d.strftime("%Y-%m-%dT%H:%M:%SZ")


db = sys.argv[1]
try:
    con = sqlite3.connect("file:%s?mode=ro" % db, uri=True)
    turns = [r[0] for r in con.execute(
        "SELECT time_created FROM session_message"
        " WHERE type = 'assistant'"
        " AND json_extract(data, '$.model.providerID') = 'opencode'")]
    hits = [(r[0], r[1]) for r in con.execute(
        "SELECT time_created, json_extract(data, '$.error.retryAfterMs')"
        " FROM session_message"
        " WHERE type = 'assistant'"
        " AND json_extract(data, '$.error.type') = 'provider.free-limit'")]
    con.close()
except sqlite3.Error as exc:
    fail("cannot read opencode db: %s" % exc)

now = datetime.now(timezone.utc)
start = day_start(now.timestamp() * 1000)
start_ms = int(start.timestamp() * 1000)

used = len([t for t in turns if t >= start_ms])

# One cap per window: the turns that window allowed before it took its first hit.
firsts = {}
for ms, _ in hits:
    window = int(day_start(ms).timestamp() * 1000)
    if window not in firsts or ms < firsts[window]:
        firsts[window] = ms
caps = [len([t for t in turns if w <= t < hit]) for w, hit in firsts.items()]
low = min(caps) if caps else None
high = max(caps) if caps else None
# The bar uses the median: one short day (a db that starts mid-window) must not
# make every later day look nearly spent. The note still gives the whole range.
mid = sorted(caps)[len(caps) // 2] if caps else None

today = [h for h in hits if h[0] >= start_ms]
limited = bool(today)
resets = start + timedelta(days=1)
if limited:
    hit_ms, retry = max(today, key=lambda h: h[0])
    try:
        retry = int(retry)
    except (TypeError, ValueError):
        retry = 0
    if hit_ms + retry > now.timestamp() * 1000:
        resets = datetime.fromtimestamp((hit_ms + retry) / 1000, tz=timezone.utc)

if limited:
    percentage = 100
    note = "free limit reached; all free models are blocked until the reset"
elif caps:
    percentage = min(100, round(used * 100 / mid)) if mid > 0 else None
    note = ("estimate for this device: free models stopped after %d turns before"
            % low if low == high else
            "estimate for this device: free models stopped after %d–%d turns before"
            % (low, high))
    hours = (now - start).total_seconds() / 3600
    if used > 0 and mid > used and hours > 0:
        note += " · at today's pace about %sh left" % round(
            (mid - used) / (used / hours), 1)
else:
    percentage = None
    note = "no free limit hit seen yet on this device; all free models share one daily limit"

print(json.dumps({
    "kind": "daily",
    "label": "free models (estimated)",
    "window_s": 86400,
    "used_percentage": percentage,
    "resets_at": iso(resets),
    "limit": mid,
    "used": used,
    "remaining": max(0, mid - used) if mid is not None else None,
    "unit": "turns",
    "note": note,
}))
PY
}

opencode_openrouter_window() {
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
  # The key goes in on stdin (-H @-), so it never shows in the process list.
  body="$(curl -sS -m 10 -H @- \
    https://openrouter.ai/api/v1/credits <<<"Authorization: Bearer $key" 2>/dev/null)" || {
    echo "openrouter did not answer" >&2
    return 1
  }
  printf '%s' "$body" | jq -ce '
    if (.data.total_credits | type) != "number" then error("no credits in the payload")
    else
      {kind: "prepaid", label: "credits", window_s: null,
       used_percentage: null, resets_at: null,
       limit: .data.total_credits, used: .data.total_usage,
       remaining: ((.data.total_credits - (.data.total_usage // 0)) * 100 | round / 100),
       unit: "usd", note: "prepaid credits; they have no reset window"}
    end
  '
}

adapter_quota_probe() {
  local source="opencode.db (this device only)" reasons=() windows=() w r
  w="$(opencode_free_window 2>&1)" || {
    reasons+=("$w")
    w=""
  }
  [[ -n "$w" ]] && windows+=("$w")
  w="$(opencode_openrouter_window 2>&1)" || {
    reasons+=("$w")
    w=""
  }
  if [[ -n "$w" ]]; then
    windows+=("$w")
    source+=" + openrouter.ai/api/v1/credits"
  fi
  if [[ "${#windows[@]}" -eq 0 ]]; then
    local joined=""
    for r in "${reasons[@]}"; do
      joined="${joined:+$joined; }$r"
    done
    echo "${joined:-no quota source answered}" >&2
    return 1
  fi
  printf '%s\n' "${windows[@]}" |
    jq -sc --arg src "$source" '{source: $src, observed_at: null, windows: .}'
}

# The free-model estimate is local data, so it shows without a live probe too.
adapter_quota() {
  local w
  w="$(opencode_free_window)" || return 1
  jq -nc --argjson w "$w" '{source: "opencode.db (this device only)", observed_at: null, windows: [$w]}'
}

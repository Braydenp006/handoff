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

# The one shipped CLI that publishes its catalogue on demand: `agy models`
# prints a progress line, then `id<TAB>label` rows. The progress line has no tab
# and no id shape, so the filter below drops it instead of guessing.
adapter_models() {
  local out list
  out="$("${WORKER_CMD:-agy}" models 2>/dev/null)" &&
    list="$(awk -F'\t' '$1 ~ /^[A-Za-z0-9][A-Za-z0-9._:\/-]*$/ {
             printf "%s\t%s\n", $1, (NF > 1 ? $2 : "") }' <<<"$out")"
  if [[ -n "${list:-}" ]]; then
    printf '%s\n' "$list"
    return 0
  fi
  printf '%s\n' \
    "agy lists its models itself: agy models" \
    "then set one: handoff config set workers.agy.default <id>"
  return 1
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
  # workers.agy.slim: agy has no tool whitelist or prompt override; the one
  # trim it offers is not expanding slash commands and skills in print mode.
  # shortcut: unmeasured (agy's quota was exhausted on 2026-12-04); measure it
  # before recommending it.
  if [[ "$(jq -r '.workers.agy.slim // empty' "${CONFIG_READ:-/dev/null}" 2>/dev/null)" == "true" ]]; then
    ARGS+=(--disable-slash-commands)
  fi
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
# agy itself keeps its allowance to itself: it refreshes it over gRPC
# (fetchQuotaStatus / retrieveUserQuotaSummary) for its own /usage screen and
# writes neither the numbers nor a reset time to disk.
#
# But the numbers are reachable through a small third-party CLI, `antigravity-usage`
# (npm, MIT), which reads the same account - from the IDE's local server when it is
# running, otherwise from the Google Cloud Code API. If it is installed, this probe
# asks it for --json and maps its answer; if it is not, the gap is stated with the
# command that would fill it, rather than installing anything behind your back.
#
# The JSON it prints (version 0.2.9), and what this account actually answers:
#   $ antigravity-usage quota --json
#   { "timestamp", "method", "email",
#     "promptCredits": { "available", "monthly", "usedPercentage", "remainingPercentage" },
#     "models": [ { "modelId", "label", "remainingPercentage", "isExhausted",
#                   "resetTime", "timeUntilResetMs", "isAutocompleteOnly" } ] }
# Where every percentage is a FRACTION (0..1), not a percentage, and
# promptCredits is the plan-level monthly allowance - hence a monthly window.
#
# Only `--method local` (the IDE's own server) fills those in. On `google` - which
# is what answers when the IDE is not running, and what this machine gets - the
# snapshot carries `isExhausted` and `resetTime` and NO percentage at all. The
# helper prints N/A for that third state (it prints EXHAUSTED for isExhausted), and
# this adapter reads N/A as no usage remaining: 100% used, 0% left, with the reset
# and a note saying the number came from that reading. A field declared in the
# package's source is not a field the endpoint promises.
# Without the helper there is still nothing on disk to read, so the offline hook
# states the gap - and names the one command that would close it.
adapter_quota() {
  jq -nc '{source: null, observed_at: null, windows: [],
    reason: "agy shows quota only in its own /usage; antigravity-usage can read it (npm install -g antigravity-usage)"}'
}

adapter_quota_probe() {
  local tool="" cand own out
  # agy 1.5.22 publishes the allowance itself: `agy usage --json` answers with the
  # same groups and buckets its own /usage screen draws. Asked first, because it
  # needs nothing installed and no IDE running; older builds print nothing here
  # (or fail) and fall through to the helper below with no message.
  #   {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[
  #     {"name":"Gemini Models","buckets":[
  #       {"id":"gemini-weekly","window":"weekly","remaining_fraction":0.93,
  #        "reset_time":"2026-12-14T17:46:39Z"}, ...]}, ...]}}}
  # Where remaining_fraction is a FRACTION (0..1) and a 1970 reset_time is the
  # "never resets" placeholder rather than a date.
  own="$("${WORKER_CMD:-agy}" usage --json 2>/dev/null)" &&
    printf '%s' "$own" |
    jq -e '.command.data.groups | length > 0' >/dev/null 2>&1 &&
    out="$(printf '%s' "$own" | jq -c '
      def pct($f): if ($f | type) == "number"
                   then (((1 - $f) * 100 * 100 | round) / 100) else null end;
      {source: "agy usage",
       observed_at: (now | todate),
       windows: [.command.data.groups[]
         | .name as $g
         | .buckets[]
         | {kind: "rolling",
            # "Gemini Models" + "weekly" reads as "Gemini weekly".
            label: (($g | sub(" [Mm]odels$"; "")) + " " + (.window // "")),
            window_s: (if .window == "5h" then 18000
                       elif .window == "weekly" then 604800
                       else null end),
            used_percentage: pct(.remaining_fraction),
            resets_at: (if (.reset_time | type) == "string"
                           and (.reset_time | startswith("1970") | not)
                        then .reset_time else null end),
            limit: null, used: null, remaining: null, unit: null,
            note: "agy usage"}]}' 2>/dev/null)" &&
    [[ -n "$out" ]] && {
      printf '%s' "$out"
      return 0
    }
  # One escape hatch, which the tests use and a user with an unusual npm prefix
  # may want: point straight at the helper (an empty or missing path is a gap).
  if [[ -n "${HANDOFF_ANTIGRAVITY_USAGE:-}" ]]; then
    command -v "$HANDOFF_ANTIGRAVITY_USAGE" >/dev/null 2>&1 &&
      tool="$HANDOFF_ANTIGRAVITY_USAGE"
  else
    for cand in antigravity-usage antigravity_usage; do
      if command -v "$cand" >/dev/null 2>&1; then
        tool="$cand"
        break
      fi
    done
  fi
  [[ -n "$tool" ]] || {
    echo "antigravity-usage is not installed${HANDOFF_ANTIGRAVITY_USAGE:+ at $HANDOFF_ANTIGRAVITY_USAGE}; npm install -g antigravity-usage" >&2
    return 1
  }
  command -v node >/dev/null 2>&1 || {
    echo "$tool needs node on PATH" >&2
    return 1
  }
  # Its own stderr is the better sentence ("not logged in", "Antigravity is not
  # running"), so pass it through stripped of the emoji instead of guessing.
  local body perr why=""
  perr="$(mktemp 2>/dev/null)" || perr=""
  body="$("$tool" quota --json 2>"${perr:-/dev/null}")" || {
    [[ -s "$perr" ]] && why="$(grep -m1 -v '^[[:space:]]*$' "$perr" |
      sed 's/^[^A-Za-z]*//' | cut -c1-140)"
    rm -f "$perr"
    echo "${why:-"$tool quota --json failed (run: $tool login)"}" >&2
    return 1
  }
  rm -f "$perr"
  local out
  out="$(printf '%s' "$body" | jq -ce '
    # Fractions in, percentages out, and nothing invented when a field is missing.
    def pct($f): if ($f | type) == "number" then ((($f * 100) * 100 | round) / 100) else null end;
    # Autocomplete-only models never carry the run, so they are not the bar.
    (.models // [] | map(select(.isAutocompleteOnly != true))) as $models
    | {
      source: "antigravity-usage",
      observed_at: (.timestamp // null),
      windows: ([
        (if (((.promptCredits.monthly | type) == "number" and .promptCredits.monthly > 0)
             or ((.promptCredits.remainingPercentage | type) == "number")) then
           {kind: "monthly", label: "plan credits", window_s: null,
            used_percentage: (if (.promptCredits.usedPercentage | type) == "number"
                              then pct(.promptCredits.usedPercentage)
                              elif (.promptCredits.remainingPercentage | type) == "number"
                              then pct(1 - .promptCredits.remainingPercentage)
                              else null end),
            resets_at: null,
            limit: (.promptCredits.monthly | if type == "number" then . else null end),
            used: (if (.promptCredits.monthly | type) == "number"
                     and (.promptCredits.available | type) == "number"
                   then (.promptCredits.monthly - .promptCredits.available) else null end),
            remaining: (.promptCredits.available | if type == "number" then . else null end),
            unit: "credits",
            note: ("antigravity-usage " + (.email // "current account")
                   + (if .planType then " (" + .planType + ")" else "" end))}
         else empty end),
        (if ($models | length) == 0 then empty else
           # The model that stops a run first: an exhausted one, then one the
           # provider sent no number for (n/a reads as nothing left), then the
           # one with the least left.
           (($models | map(select(.isExhausted == true)) | .[0])
            // ($models | map(select((.remainingPercentage | type) != "number")) | .[0])
            // ($models | map(select((.remainingPercentage | type) == "number"))
                       | sort_by(.remainingPercentage) | .[0])
            // $models[0]) as $m
           | {kind: "rolling",
              label: ($m.modelId // $m.label // "model"),
              window_s: null,
              # The helper prints N/A when the response carried no
              # remainingFraction. Read as "no usage remaining": a model with
              # nothing left is what the next run would hit, so it is drawn at
              # 100% used and the note says the number came from that reading
              # rather than from a percentage the provider sent.
              used_percentage: (if $m.isExhausted then 100
                                elif ($m.remainingPercentage | type) == "number"
                                then pct(1 - $m.remainingPercentage)
                                else 100 end),
              resets_at: ($m.resetTime // null),
              limit: null, used: null, remaining: null, unit: null,
              note: ("antigravity-usage \u00b7 "
                     + (if (.method | type) == "string" then .method else "auto" end)
                     + " \u00b7 " + ($models | length | tostring) + " model(s)"
                     + (if $m.isExhausted
                          or ($m.remainingPercentage | type) == "number" then ""
                        else ", n/a \u2192 no quota left" end)
                     + (if $m.isExhausted then ", exhausted" else "" end))}
         end)
      ] | map(select(. != null)))}
    | if (.windows | length) == 0
      then error("no quota fields") else . end
  ' 2>/dev/null)" || {
    echo "$tool printed no quota fields" >&2
    return 1
  }
  printf '%s' "$out"
}

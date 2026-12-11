# agy — Gemini Hydrogen. Stdout is already the canonical report, because the
# harness passes --output-format json --json-schema.

adapter_provider="google"
adapter_resume_flag="--conversation"
adapter_effort_flag="--effort"
adapter_sandbox_flag="--sandbox"
adapter_raw="last-run.json"
# The sandbox lets the CLI write these. shortcut: guessed, not seen on a real
# agy install; add the right dir with HANDOFF_SANDBOX_WRITABLE if agy fails.
adapter_state_paths=("$HOME/.gemini" "$HOME/.antigravity")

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
  )
  # A 0 timeout is no limit: the turn cap bounds the round instead.
  [[ "${ROUND_TIMEOUT:-0}" -gt 0 ]] && ARGS+=(--print-timeout "${ROUND_TIMEOUT}s")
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
# agy 1.5.22+ prints its own allowance: `agy usage --json` answers with groups of
# buckets, each a weekly or 5-hour limit, remaining_fraction a FRACTION (0..1) and
# a reset_time whose 1970 placeholder means "never resets". Older agy, or agy
# signed in with an API key, has no number to read, so the offline hook states the
# gap and the probe names the one command that would fill it.
adapter_quota() {
  jq -nc '{source: null, observed_at: null, windows: [],
    reason: "agy prints its quota with: agy usage (needs agy 1.5.22 or newer, signed in with a Google account)"}'
}

adapter_quota_probe() {
  local own out
  # agy 1.5.22 publishes the allowance itself: `agy usage --json` answers with the
  # same groups and buckets its own /usage screen draws. Older builds, and accounts
  # signed in with an API key, print nothing (or fail), and the gap is stated below.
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
  echo "agy usage --json did not answer (needs agy 1.5.22 or newer, signed in with a Google account)" >&2
  return 1
}

#!/usr/bin/env bash
# quota.sh — `handoff quota`: a remaining allowance, its prose and its cache
#
# Sourced by bin/handoff; defines functions only, runs nothing.

# --- quota -------------------------------------------------------------------
# What each worker CLI says about its own remaining allowance, and nothing else.
#
# Three rules, and they are why this lives in the core rather than the TUI:
#
#   1. A number is only ever reported from a source that published it. An adapter
#      that cannot read one says so; the bar is absent, not estimated.
#   2. Offline first. `adapter_quota` reads files the CLI already wrote. A probe
#      (`adapter_quota_probe`) needs quota.mode = live or --live, because it spends
#      a request and reads the CLI's own stored credential.
#   3. Every reading carries observed_at and its age. A percentage from three hours
#      ago shown as if it were current would be the one lie this project refuses.

# A worker's remaining allowance belongs to the worker's account, not to a repo:
# the same claude subscription is the same 9% left in every project. So the
# quota settings live in one user-level file, and a repo may only override them
# deliberately.
QUOTA_USER_CFG="${XDG_CONFIG_HOME:-$HOME/.config}/handoff/config.json"
QUOTA_MODE_DEFAULT="live"

# The value that wins: an explicit environment variable, then the repo's own
# override, then the user file, then the built-in default.
quota_setting() { # <key>
  local key="$1" value=""
  case "$key" in
  mode)
    value="${HANDOFF_QUOTA_MODE:-}"
    ;;
  ttl)
    value="${HANDOFF_QUOTA_TTL:-}"
    ;;
  esac
  if [[ -z "$value" && -n "${QuotaRepoCfg:-}" && -f "$QuotaRepoCfg" ]]; then
    value="$(jq -r --arg k "$key" '.quota[$k] // empty' "$QuotaRepoCfg" 2>/dev/null || true)"
  fi
  if [[ -z "$value" && -f "$QUOTA_USER_CFG" ]]; then
    value="$(jq -r --arg k "$key" '.quota[$k] // empty' "$QUOTA_USER_CFG" 2>/dev/null || true)"
  fi
  printf '%s' "$value"
}

# Normalise an adapter's snapshot: clamp percentages, derive what follows from
# them, and never let a string masquerade as a number.
QUOTA_NORMALIZE='
  def num: if type == "number" then . elif type == "string" then (tonumber? // null) else null end;
  def win:
    { kind: (.kind // "rolling"),
      label: (.label // "window"),
      window_s: (.window_s | num),
      used_percentage: ((.used_percentage | num) as $u
                        | if $u == null then null
                          else ([$u, 0] | max | if . > 100 then 100 else . end) end),
      resets_at: (.resets_at // null),
      limit: (.limit | num), used: (.used | num), remaining: (.remaining | num),
      unit: (.unit // null), note: (.note // null) }
    | .remaining_percentage = (if .used_percentage == null then null
                               else (((100 - .used_percentage) * 100 | round) / 100) end);
  { source: (.source // null), observed_at: (.observed_at // null),
    reason: (.reason // null),
    windows: ((.windows // []) | map(win)) }'

# Run one optional adapter hook. Its exit code is the interface: 4 means the
# adapter has no such hook, which is a stated gap and not a failure.
quota_hook() { # <file> <hook> <seconds>
  timeout "$3" bash -c '
    source "$1" >/dev/null 2>&1 || exit 3
    declare -F "$2" >/dev/null 2>&1 || exit 4
    "$2"' handoff-quota "$1" "$2"
}

# One worker's entry, in its own subshell so that one slow probe cannot hold the
# rest of the table back. It writes a quota object (possibly only a reason).
quota_worker() { # <name> <adapter file> <out file> [why not probed]
  local name="$1" file="$2" out="$3" skip="${4:-}"
  local entry="" raw="" rc=0 at="" epoch="" source="" note="" local_raw="" probe_failed=0

  # --cached shows any cached entry, whatever its ttl: the entry still carries its own
  # observed_at, so an old reading is shown as old rather than hidden.
  local cache_ttl="$QuotaTtl"
  [[ "$QuotaCachedOnly" -eq 1 ]] && cache_ttl=9999999999
  if [[ "$QuotaRefresh" -eq 0 && -f "$QuotaCache" ]]; then
    entry="$(jq -c --arg w "$name" --argjson now "$QuotaNow" --argjson ttl "$cache_ttl" \
      --argjson any "$QuotaCachedOnly" \
      '.workers[$w] // empty
       | select($any == 1 or ((.observed_epoch // 0) +
                 (.cache_ttl_s // (if ((.windows // []) | length) > 0 then $ttl else 15 end))
                 > $now)
                or ((.retry_after_epoch // 0) > $now))' "$QuotaCache" 2>/dev/null || true)"
    if [[ -n "$entry" ]]; then
      printf '%s' "$entry" | jq -c '. + {cached: true}' >"$out"
      return 0
    fi
  fi

  if [[ "$QuotaLive" -eq 1 && -z "$skip" ]]; then
    # One call, both streams. Asking a second time only for the message would send
    # two requests per failure - the hammering this command exists to avoid.
    local pout perr
    pout="$(mktemp 2>/dev/null)" || pout=""
    perr="$(mktemp 2>/dev/null)" || perr=""
    rc=0
    quota_hook "$file" adapter_quota_probe 20 >"${pout:-/dev/null}" 2>"${perr:-/dev/null}" || rc=$?
    raw=""
    [[ -s "$pout" ]] && raw="$(cat "$pout")"
    note=""
    [[ -s "$perr" ]] && note="$(head -1 "$perr" | cut -c1-160)"
    rm -f "$pout" "$perr"
    if [[ "$rc" -eq 0 && -n "$raw" ]]; then
      source="probe"
    else
      raw=""
      if [[ "$rc" -eq 4 ]]; then
        # No probe is not a failure: the adapter simply reports from disk, and
        # its own reason (if it has one) is the better sentence.
        note=""
      else
        # Keep what the probe said, so a 401 reads as a 401 and a 429 as a 429.
        [[ -n "$note" ]] || note="the live probe failed"
        probe_failed=1
      fi
    fi
  fi
  if [[ -z "$raw" ]]; then
    rc=0
    local_raw="$(quota_hook "$file" adapter_quota 6 2>/dev/null)" || rc=$?
    if [[ "$rc" -eq 0 && -n "$local_raw" ]]; then
      raw="$local_raw"
      source="local"
    fi
  fi

  if [[ -z "$raw" ]]; then
    entry="$(jq -nc --arg r "${note:-no quota source}" \
      '{source: null, observed_at: null, reason: $r, windows: []}')"
  else
    entry="$(printf '%s' "$raw" | jq -c "$QUOTA_NORMALIZE" 2>/dev/null || true)"
    if [[ -z "$entry" ]]; then
      entry="$(jq -nc '{source: null, observed_at: null, windows: [],
        reason: "the adapter printed something that is not a quota object"}')"
    fi
    # A probe just ran, so its reading is now; a file reader carries its own stamp.
    at="$(printf '%s' "$entry" | jq -r '.observed_at // empty')"
    if [[ "$source" == "probe" || -z "$at" ]]; then
      at="$(date -u -d "@$QuotaNow" +%Y-%m-%dT%H:%M:%SZ)"
      entry="$(printf '%s' "$entry" | jq -c --arg at "$at" '.observed_at = $at')"
    fi
    # A probe wins over an old file, but a failed probe must not hide the file.
    # When the file had nothing either, the probe's own sentence is the reason -
    # "… is not installed" is more use than "…; showing the on-disk reading" when
    # there was no reading to show.
    if [[ "$source" == "local" && -n "$note" ]]; then
      entry="$(printf '%s' "$entry" | jq -c --arg n "$note" \
        'if ((.windows // []) | length) > 0
         then .reason = ("live probe failed: " + $n + "; showing the on-disk reading")
         else .reason = ("live probe failed: " + $n) end')"
    fi
  fi

  # Asked for live readings, but this worker was not probed: when the disk had
  # nothing either, saying why is the useful sentence.
  if [[ "$QuotaLive" -eq 1 && -n "$skip" ]] &&
    [[ "$(printf '%s' "$entry" | jq -r '(.windows // []) | length' 2>/dev/null || printf 0)" -eq 0 ]]; then
    entry="$(printf '%s' "$entry" | jq -c --arg r "$skip" '.reason = $r')"
  fi

  # A probe that failed for a passing reason (throttled, a server error, the
  # network) says nothing about the account, so the last good reading is still
  # the truth: keep it, with its own observed_at so its real age shows. A probe
  # that failed because its source is gone (no key, no helper) keeps nothing:
  # its sentence says how to fix that, and an old bar would hide it.
  if [[ -n "$note" && "$source" != "probe" && -f "$QuotaCache" ]] &&
    grep -qiE '429|rate.?limit|too many requests|HTTP 5[0-9][0-9]|timed? ?out|could not resolve|connection|network' <<<"$note" &&
    [[ "$(printf '%s' "$entry" | jq -r '(.windows // []) | length' 2>/dev/null || printf 0)" -eq 0 ]]; then
    local kept
    kept="$(jq -c --arg w "$name" \
      '.workers[$w] // empty | select(((.windows // []) | length) > 0)' \
      "$QuotaCache" 2>/dev/null || true)"
    if [[ -n "$kept" ]]; then
      entry="$(printf '%s' "$kept" | jq -c --arg n "$note" \
        '. + {reason: ("live probe failed: " + $n + "; showing the last reading")}')"
    fi
  fi

  # Not asked to probe, and the disk has nothing: the last live reading is still
  # the best answer, shown with its own age. Without this a local refresh would
  # blank every live bar as soon as that reading left its ttl.
  if [[ "$QuotaLive" -eq 0 && -f "$QuotaCache" ]] &&
    [[ "$(printf '%s' "$entry" | jq -r '(.windows // []) | length' 2>/dev/null || printf 0)" -eq 0 ]]; then
    local last
    last="$(jq -c --arg w "$name" \
      '.workers[$w] // empty | select(((.windows // []) | length) > 0)' \
      "$QuotaCache" 2>/dev/null | head -1 || true)"
    if [[ -n "$last" ]]; then
      entry="$(printf '%s' "$last" | jq -c '. + {reason: "last live reading; handoff quota --live refreshes it"}')"
    fi
  fi

  at="$(printf '%s' "$entry" | jq -r '.observed_at // empty')"
  epoch=""
  [[ -n "$at" ]] && epoch="$(date -u -d "$at" +%s 2>/dev/null || true)"
  # A probe that failed is not asked again on every repaint: five minutes after
  # the first failure, doubling each time it fails again, up to an hour. A 429
  # is the provider asking for quiet, and a 401 or a missing key will not fix
  # itself in 15 seconds either. --refresh still asks at once.
  local cool="" fails=0
  if [[ "$probe_failed" -eq 1 ]]; then
    if [[ -f "$QuotaCache" ]]; then
      fails="$(jq -r --arg w "$name" '.workers[$w].probe_failures // 0' "$QuotaCache" 2>/dev/null || printf 0)"
    fi
    [[ "$fails" =~ ^[0-9]+$ ]] || fails=0
    fails=$((fails + 1))
    cool=300
    local i
    for ((i = 1; i < fails && cool < 3600; i++)); do cool=$((cool * 2)); done
    ((cool > 3600)) && cool=3600
  fi
  # A probe that worked is worth trusting for five minutes: the endpoint speaks
  # for the account, and asking it every $QuotaTtl seconds is what makes it
  # throttle in the first place. A local reading keeps its own ttl.
  local probe_ttl=""
  if [[ "$source" == "probe" && "$QuotaTtl" -lt 300 ]]; then
    probe_ttl="300"
  fi
  printf '%s' "$entry" | jq -c --argjson e "${epoch:-$QuotaNow}" --arg cool "$cool" \
    --argjson now "$QuotaNow" --arg probe "$probe_ttl" --argjson fails "$fails" \
    'del(.probe_failures, .retry_after_epoch) + {observed_epoch: $e}
     + (if $probe == "" then {} else {cache_ttl_s: ($probe | tonumber)} end)
     + (if $cool == "" then {}
        else {cache_ttl_s: ($cool | tonumber), retry_after_epoch: ($now + ($cool | tonumber)),
              probe_failures: $fails} end)' \
    >"$out"
  return 0
}

# Fill the derived fields every rendering needs: how old the reading is, how long
# until the window resets, and what the pace of this reading projects to. The
# first two are recomputed from the timestamp, so a bar drawn twice a second never
# shows a countdown that has stopped.
#
# The pace is the one number here that is arithmetic rather than a fact read from
# a provider, so it is bounded on both sides: it is the straight line through the
# reading (nothing here guesses that the rest of the day looks like the part
# already spent), and when the arithmetic cannot be done honestly it publishes the
# reason instead of a figure. That is the same rule the rest of this file follows.
QUOTA_DERIVE='
  def epoch: (. // "" | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z"));
  def pct1: if . == null then null else ((. * 10 | round) / 10) end;
  def pace($at; $win; $left; $used):
    if $used == null then {available: false, reason: "this window publishes no percentage"}
    elif $win == null or $win <= 0 then
      {available: false, reason: "this window has no length to project over"}
    elif $left == null then {available: false, reason: "this window has no reset time"}
    elif $left <= 0 then {available: false, reason: "this window has rolled over"}
    else
      # A reading is a snapshot taken at $at: pairing its percentage with an
      # elapsed time measured at now would credit the whole window to a fraction
      # of it. So the elapsed time is measured at the snapshot too.
      ($left + ($now - $at)) as $left_then
      | ($win - $left_then) as $elapsed
      | if $left_then > $win then
          {available: false, reason: "the reading predates this window"}
        elif $elapsed <= 0 then
          {available: false, reason: "this window has not started yet"}
        elif $elapsed < ($win / 20) then
          # Under 5% of the window: one reading at minute two of five hours is a
          # burst, not a rate, and projecting it would read as a forecast.
          {available: false,
           reason: ("too early: " + (($elapsed / $win * 100 | pct1) | tostring)
                    + "% of the window has elapsed")}
        else
          ($used * $win / $elapsed) as $p
          | {available: true,
             elapsed_s: ($elapsed | round),
             elapsed_pct: (($elapsed / $win * 100) | pct1),
             projected_used_pct: ($p | pct1),
             projected_left_pct: ((100 - $p) | pct1),
             status: (if $p < 85 then "comfortable"
                      elif $p < 95 then "tight"
                      elif $p <= 105 then "on-time"
                      elif $p <= 125 then "over"
                      else "well-over" end)}
        end
    end;
  map(. + {age_s: (if .observed_epoch == null then null else ($now - .observed_epoch) end)})
  | map((if (.observed_epoch // 0) > 0 then .observed_epoch else $now end) as $at
        | . + {
      stale: (.age_s != null and .age_s > $ttl
              and ([.windows[] | select(.kind != "monthly")] | length) > 0),
      windows: (.windows | map(
        . + {resets_in_s: (if .resets_at == null then null
                           else ((.resets_at | epoch | fromdateiso8601?) as $t
                                 | if $t == null then null else ($t - $now) end) end)}
          | . + {pace: pace($at; .window_s; .resets_in_s; .used_percentage)}))})'

# --- credits -----------------------------------------------------------------
# A subscription has no queryable meter, so this is the one place where a number
# may come from the user instead of from the provider. Order of trust:
#
#   1. the provider's own answer (an adapter probe, already a window above)
#   2. a figure you entered: credits.<key>.used_usd, stamped with the date
#   3. what handoff itself recorded spending, summed per cycle from the ledger
#
# Order 3 is a floor, not a meter: it counts the runs handoff made, so it is
# always labelled as such. Anything else would be the invented figure this
# project refuses.
SPEND_LEDGER="${XDG_STATE_HOME:-$HOME/.local/state}/handoff/spend.csv"

# Append one run to the machine ledger, so a monthly allowance can be summed
# across repos. Fields are comma-stripped: this is CSV.
quota_cycle() { # <reset_day>
  local rd="${1:-1}" today first
  [[ "$rd" =~ ^[0-9]+$ ]] || rd=1
  ((rd < 1 || rd > 28)) && rd=1
  today="$(date -u +%d)"
  first="$(date -u +%Y-%m)-$(printf '%02d' "$rd" 2>/dev/null || printf '%s' "$rd")"
  if ((10#$today >= rd)); then
    printf '%s %s' \
      "$(date -u -d "$first" +%Y-%m-%dT00:00:00Z 2>/dev/null || true)" \
      "$(date -u -d "$first +1 month" +%Y-%m-%dT00:00:00Z 2>/dev/null || true)"
  else
    printf '%s %s' \
      "$(date -u -d "$first -1 month" +%Y-%m-%dT00:00:00Z 2>/dev/null || true)" \
      "$(date -u -d "$first" +%Y-%m-%dT00:00:00Z 2>/dev/null || true)"
  fi
}

# What the ledger says this key spent in the cycle. A key is a worker name or a
# provider name, so one account behind two workers can be summed once.
quota_spent() { # <key> <cycle start ISO>
  local key="$1" since="$2"
  [[ -f "$SPEND_LEDGER" ]] || {
    printf '0'
    return 0
  }
  jq -Rn --arg k "$key" --arg since "$since" '
    [inputs | select(length > 0) | split(",")
     | select(.[0] >= $since)
     | {w: .[2], p: .[3], c: ((.[5] // "0") | tonumber? // 0)}
     | select(.w == $k or .p == $k) | .c] | add // 0' <"$SPEND_LEDGER" 2>/dev/null ||
    printf '0'
}

# Add a monthly window to every worker a credits.<key> entry names.
# Why a worker gets no live probe, or nothing when it may have one. A probe
# reads the CLI's own credential (or gh's token) and sends it to the provider, so
# only a worker this machine actually uses is asked: one that is disabled, or
# whose CLI is not installed, is read from disk only. Naming it with --worker
# asks for it anyway.
quota_probe_skip() { # <name>
  local name="$1" command=""
  [[ -n "${QuotaOnly:-}" ]] && return 0
  if [[ -n "${QuotaCfg:-}" && -f "$QuotaCfg" ]]; then
    if [[ "$(jq -r --arg w "$name" 'if .workers[$w].enabled == false then "off" else "" end' "$QuotaCfg" 2>/dev/null)" == "off" ]]; then
      printf '%s is disabled, so it was not probed' "$name"
      return 0
    fi
    command="$(jq -r --arg w "$name" '.workers[$w].command // empty' "$QuotaCfg" 2>/dev/null || true)"
  fi
  command -v "${command:-$name}" >/dev/null 2>&1 && return 0
  printf '%s is not installed, so it was not probed' "${command:-$name}"
}

cmd_quota() {
  local json=0 only=""
  QuotaLive=0
  QuotaLocalOnly=0
  QuotaCachedOnly=0
  QuotaRefresh=0
  QuotaMode=""
  QuotaTtl=""
  QuotaNow="$(date +%s)"
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --json)
      json=1
      shift
      ;;
    --live)
      QuotaLive=1
      shift
      ;;
    --local)
      QuotaLive=0
      QuotaLocalOnly=1
      QuotaMode="local"
      shift
      ;;
    --cached)
      # Answer from the machine cache, however old it is, and probe nothing.
      # This is what `status` uses: a display must never wait on a provider.
      QuotaCachedOnly=1
      QuotaLive=0
      shift
      ;;
    --refresh)
      QuotaRefresh=1
      shift
      ;;
    --worker)
      only="${2:?--worker needs a worker name}"
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "error: quota takes --json, --live, --local, --cached, --refresh, --worker and --help (got: $1)" >&2
      exit 3
      ;;
    esac
  done

  local repo="" cfg="" cfg_valid=false
  repo="$(git rev-parse --show-toplevel 2>/dev/null || true)"
  if [[ -n "$repo" && -f "$repo/.handoff.json" ]] && jq -e . "$repo/.handoff.json" >/dev/null 2>&1; then
    cfg="$repo/.handoff.json"
    cfg_valid=true
  fi
  # The facts a run would use: the repo file with the machine file underneath it.
  cfg_read="$(cfg_merged "$cfg")"

  # The repo file with the machine file underneath it: a worker configured once
  # for this machine is configured in every repo.
  QuotaCfg="$(cfg_merged "$cfg")"
  QuotaRepoCfg="$QuotaCfg"
  QuotaMode="$(quota_setting mode)"
  [[ -n "$QuotaMode" ]] || QuotaMode="$QUOTA_MODE_DEFAULT"
  QuotaTtl="$(quota_setting ttl)"
  [[ "$QuotaTtl" =~ ^[0-9]+$ ]] || QuotaTtl=60
  # --local was passed explicitly: it wins over every setting. --cached is the
  # stricter one: no request at all, whatever the mode says.
  if [[ "$QuotaLocalOnly" -eq 0 && "$QuotaMode" == "live" ]]; then QuotaLive=1; fi
  [[ "$QuotaCachedOnly" -eq 1 ]] && QuotaLive=0

  # One cache for the machine: the readings are the account's, so a second repo
  # must not pay for a second probe.
  QuotaCache="${XDG_CACHE_HOME:-$HOME/.cache}/handoff/quota.json"

  if [[ -n "$only" && ! -f "$SHARE_DIR/workers/$only.sh" && ! -f "$SHARE_DIR/meters/$only.sh" ]]; then
    echo "error: no adapter for $only" >&2
    echo "       available: $(cd "$SHARE_DIR/workers" 2>/dev/null && ls *.sh 2>/dev/null | sed 's/[.]sh$//' | paste -sd' ')" >&2
    exit 3
  fi

  QuotaOnly="$only"
  local tmp
  tmp="$(mktemp -d)"
  local f name
  local names=()
  for f in "$SHARE_DIR"/workers/*.sh; do
    [[ -f "$f" ]] || continue
    name="$(basename "$f" .sh)"
    [[ -n "$only" && "$name" != "$only" ]] && continue
    names+=("$name")
    quota_worker "$name" "$f" "$tmp/$name.json" "$(quota_probe_skip "$name")" &
  done
  # A meter is an allowance that belongs to no worker, such as Colab's compute
  # units. It has the same hooks, and no row on a machine without its command.
  for f in "$SHARE_DIR"/meters/*.sh; do
    [[ -f "$f" ]] || continue
    name="$(basename "$f" .sh)"
    [[ -n "$only" && "$name" != "$only" ]] && continue
    if ! quota_hook "$f" meter_command 5 >/dev/null 2>&1; then
      [[ -z "$only" ]] || echo "$name is not installed on this machine" >&2
      continue
    fi
    names+=("$name")
    quota_worker "$name" "$f" "$tmp/$name.json" &
  done
  wait

  local entries='[]' entry provider model command installed enabled configured
  for name in "${names[@]}"; do
    [[ -s "$tmp/$name.json" ]] || continue
    if [[ -f "$SHARE_DIR/meters/$name.sh" ]]; then
      entry="$(jq -c --arg n "$name" \
        --arg p "$(source "$SHARE_DIR/meters/$name.sh" >/dev/null 2>&1; printf '%s' "${adapter_provider:-}")" \
        '. + {name: $n, provider: $p, meter: true, model: null, installed: true, enabled: true,
              configured: true, available: ((.windows | length) > 0)}' "$tmp/$name.json")"
      entries="$(jq -c --argjson e "$entry" '. + [$e]' <<<"$entries")"
      continue
    fi
    provider="$(source "$SHARE_DIR/workers/$name.sh" >/dev/null 2>&1; printf '%s' "${adapter_provider:-}")"
    model=""
    command=""
    configured=false
    enabled=true
    if [[ "$cfg_valid" == true ]]; then
      model="$(jq -r --arg w "$name" \
        '.workers[$w].default // .workers[$w].model // empty' "$QuotaCfg")"
      command="$(jq -r --arg w "$name" '.workers[$w].command // empty' "$QuotaCfg")"
      [[ "$(jq -r --arg w "$name" '.workers | has($w)' "$QuotaCfg")" == "true" ]] && configured=true
      [[ "$(jq -r --arg w "$name" 'if .workers[$w].enabled == false then "false" else "true" end' "$QuotaCfg")" == "false" ]] && enabled=false
    fi
    installed=false
    command -v "${command:-$name}" >/dev/null 2>&1 && installed=true
    entry="$(jq -c --arg n "$name" --arg p "$provider" --arg m "$model" \
      --argjson i "$installed" --argjson e "$enabled" --argjson c "$configured" \
      '. + {name: $n, provider: (if $p == "" then null else $p end),
            model: (if $m == "" then null else $m end),
            installed: $i, enabled: $e, configured: $c,
            available: ((.windows | length) > 0)}' "$tmp/$name.json")"
    entries="$(jq -c --argjson e "$entry" '. + [$e]' <<<"$entries")"
  done
  rm -rf "$tmp"

  # Remember what was read: a repaint inside the ttl costs nothing, and a dead
  # endpoint is not hammered. Failures are cached too, with their reason.
  if mkdir -p "$(dirname "$QuotaCache")" 2>/dev/null; then
    local base="" ctmp
    # Only the first JSON document is kept: an older racing writer could leave
    # a torn tail, which --argjson would refuse on every later run.
    [[ -f "$QuotaCache" ]] && base="$(jq -c 'select(type == "object")' "$QuotaCache" 2>/dev/null | head -1 || true)"
    [[ -n "$base" ]] || base='{"version":1,"workers":{}}'
    # Concurrent runs (the TUI timer, status, a manual call) each get their own
    # temp file; mv is atomic, so the last writer wins whole.
    ctmp="$(mktemp "$QuotaCache.XXXXXX" 2>/dev/null)" || ctmp=""
    if [[ -n "$ctmp" ]] && printf '%s' "$entries" | jq -c --argjson base "$base" '
        (map(select(.cached != true))
         | map({key: .name, value: (del(.cached))}) | from_entries) as $add
        | $base | .version = 1 | .workers = ((.workers // {}) + $add)' \
      >"$ctmp" 2>/dev/null; then
      mv "$ctmp" "$QuotaCache" 2>/dev/null || rm -f "$ctmp"
    else
      [[ -n "$ctmp" ]] && rm -f "$ctmp"
    fi
  fi

  # A subscription's monthly allowance, if the machine has one configured.
  entries="$(quota_with_credits "$entries")"

  local doc
  doc="$(printf '%s' "$entries" |
    jq -c --argjson ttl "$QuotaTtl" --argjson now "$QuotaNow" "$QUOTA_DERIVE" |
    jq -c --argjson now "$QuotaNow" --argjson ttl "$QuotaTtl" \
      --arg mode "$([[ "$QuotaLive" -eq 1 ]] && printf live || printf local)" \
      --arg cache "$QuotaCache" '
      {generated_at: ($now | todate), mode: $mode, ttl: $ttl,
       cache: $cache, workers: .}')"

  if [[ "$json" -eq 1 ]]; then
    printf '%s\n' "$doc"
    return 0
  fi
  quota_text "$doc"
}

# The CLI rendering. Bars here are ASCII on purpose: this output is often piped or
# read on a console whose encoding the script cannot check. The TUI draws blocks
# when the terminal can encode them.
quota_text() {
  local doc="$1" count
  count="$(printf '%s' "$doc" | jq -r '.workers | length')"
  if [[ "$count" -eq 0 ]]; then
    printf 'no workers found in %s/workers\n' "$SHARE_DIR"
    return 0
  fi
  printf '%-8s %-10s %-42s %-20s %-16s %s\n' WORKER PROVIDER ALLOWANCE RESET PACE READING
  printf '%s' "$doc" | jq -r '
    def dur($s): if $s >= 86400 then "\($s / 86400 | floor)d\(($s % 86400) / 3600 | floor)h"
      elif $s >= 3600 then "\($s / 3600 | floor)h\(($s % 3600) / 60 | floor)m"
      elif $s >= 60 then "\($s / 60 | floor)m"
      else "\($s | floor)s" end;
    def ago($s): if $s == null then "age unknown"
      elif $s < 90 then "just now"
      elif $s < 5400 then "\($s / 60 | floor)m ago"
      elif $s < 172800 then "\($s / 3600 | floor)h ago"
      else "\($s / 86400 | floor)d ago" end;
    # Where this reading would land at the reset. A projection is only as good as
    # the reason it can be made, so an unavailable one prints the fact, not a 0.
    def pace_cell: if .pace.available then "\(.pace.projected_used_pct | round)% \(.pace.status)"
      else "-" end;
    .workers[]
    | . as $w
    | if .available then
        (.windows[] | . as $win
         | (if $win.used_percentage == null then ["-" * 20, "n/a"]
            else (((100 - $win.remaining_percentage) | round) as $used
                  | ([($used / 5 | floor), 0] | max) as $fill
                  | [("#" * $fill) + ("-" * (20 - $fill)), "\($used)% used"]) end) as $bar
         | [$w.name,
            ($w.provider // "-"),
            "\($bar[0]) \($bar[1]) \($win.label)",
            (if $win.resets_in_s == null then "no reset time given"
             elif $win.resets_in_s < 0 then "window rolled over"
             else "resets in " + dur($win.resets_in_s) end),
            ($win | pace_cell),
            ([ago($w.age_s),
              (if $w.stale then "stale" else "fresh" end),
              (if $win.unit == "usd" and $win.used != null
                 then "\($win.used) usd used"
               elif $win.unit == "usd" and $win.remaining != null
                 then "\($win.remaining) usd left" else empty end),
              # A bar with no percentage must say why it has none - and so must
              # one standing in for an "n/a" the provider printed.
              (if $win.note != null
                  and ($win.used_percentage == null or $win.unit == "units"
                       or (($win.note | ascii_downcase) | test("n/a")))
                 then $win.note else empty end)]
             | join(" \u00b7 "))] | join("\u001f"))
      else
        # The reason goes in READING, not RESET: a sentence like "agy usage --json
        # did not answer" is the useful part, and RESET is 20 columns wide.
        [$w.name, ($w.provider // "-"), "-- no quota source", "", "",
         ((.reason // "unknown") | gsub("[\t\u001f]"; " "))] | join("\u001f")
      end' |
    while IFS=$'\x1f' read -r worker provider allowance reset pace reading; do
      printf '%-8s %-10s %-42s %-20s %-16s %s\n' "$worker" "$provider" \
        "${allowance:0:42}" "${reset:0:20}" "${pace:0:16}" "$reading" |
        sed 's/[[:space:]]*$//'
    done
  # One sentence for the column, because the number is arithmetic and a reader
  # should be able to see how it was made without opening this file.
  local paced
  paced="$(printf '%s' "$doc" | jq -r '[.workers[].windows[].pace
    | select(.available)] | length' 2>/dev/null || true)"
  [[ "$paced" =~ ^[0-9]+$ ]] || paced=0
  if ((paced > 0)); then
    printf '\nPACE is the percentage of the window you would have used when it resets,\n'
    printf 'if the average rate of that reading held to the end. Linear, measured from\n'
    printf 'the reading itself: a projection, not a forecast.\n'
  fi
  # Every row a gap is worth one sentence about what would fill it, rather than
  # leaving a blank table to be interpreted.
  if [[ "$(printf '%s' "$doc" | jq -r '[.workers[] | select(.available)] | length')" -eq 0 ]]; then
    printf '\nnone of these published an allowance.\n'
    if [[ "$QuotaLive" -eq 1 ]]; then
      printf 'each reason above says why; a probe can only read an account that has\n'
      printf 'logged in on this machine, and sometimes needs a helper CLI installed.\n'
    else
      printf 'Try: handoff quota --live  (or  handoff config --user set quota.mode live)\n'
    fi
  fi
}

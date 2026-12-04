#!/usr/bin/env bash
# currency.sh — `handoff currency`: the display rate, fetched once a day
#
# Prices are typed by you and never fetched: nothing here can verify a vendor's
# catalogue, so shipping one would be pretending. A *rate* is the one number that
# can be checked against a published reference, so it is read from the European
# Central Bank's daily file instead of being asked of you. The typed rate still
# wins when you set one: the fetch is a default, not an opinion.
#
# Sourced by bin/handoff; defines functions only, runs nothing.

CURRENCY_URL="${HANDOFF_FX_URL:-https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml}"

currency_cache() { printf '%s' "${XDG_CACHE_HOME:-$HOME/.cache}/handoff/fx.json"; }

# currency_rates: the reference table as one object, cached for a day. A failed
# fetch is not cached, and an unreachable reference is not an error worth a
# message of its own: the caller keeps the rate it already had.
currency_rates() { # <refresh 0|1>
  local refresh="${1:-0}" cache now ttl hit xml rates doc
  cache="$(currency_cache)"
  now="$(date -u +%s)"
  ttl="${HANDOFF_FX_TTL:-86400}"
  [[ "$ttl" =~ ^[0-9]+$ ]] || ttl=86400

  if [[ "$refresh" -eq 0 && -f "$cache" ]]; then
    hit="$(jq -c --argjson now "$now" --argjson ttl "$ttl" \
      'select((.fetched_epoch // 0) + $ttl > $now)' "$cache" 2>/dev/null || true)"
    if [[ -n "$hit" ]]; then
      printf '%s' "$hit"
      return 0
    fi
  fi

  command -v curl >/dev/null 2>&1 || return 1
  xml="$(timeout "${HANDOFF_FX_TIMEOUT:-8}" curl -fsS "$CURRENCY_URL" 2>/dev/null)" || return 1
  [[ -n "$xml" ]] || return 1

  # One `<Cube currency='X' rate='Y'/>` per line, quoted with ' or " depending on
  # the edition. A line without both attributes (the date cube) does not match.
  rates="$(printf '%s' "$xml" |
    sed -n "s/.*<Cube currency=[\"']\([A-Z][A-Z][A-Z]\)[\"'] rate=[\"']\([0-9][0-9.]*\)[\"'].*/\1 \2/p")"
  [[ -n "$rates" ]] || return 1

  doc="$(printf '%s\n' "$rates" | jq -Rn --argjson now "$now" '
    [inputs | split(" ") | select(length == 2)
     | {key: .[0], value: (.[1] | tonumber)}] | from_entries as $r
    | select(($r.USD // null) != null)
    | {source: "ecb", as_of: (($now | todate)[0:10]), fetched_epoch: $now, rates: $r}')" ||
    return 1
  [[ -n "$doc" ]] || return 1

  # Remember it: a wizard, a prices table and a TUI repaint should cost one
  # request a day between them, not one each.
  if mkdir -p "$(dirname "$cache")" 2>/dev/null; then
    printf '%s' "$doc" >"$cache.tmp" 2>/dev/null &&
      mv "$cache.tmp" "$cache" 2>/dev/null || rm -f "$cache.tmp"
  fi
  printf '%s' "$doc"
}

# currency_per_usd: how many <CODE> one US dollar buys, with the date and the
# source beside it. 1 = USD, 2 = this table has no such currency, 3 = no rate.
currency_per_usd() { # <code> [refresh] -> "<per_usd> <as_of> <source>"
  local code="${1^^}" refresh="${2:-0}" doc usd rate
  [[ "$code" == "USD" ]] && {
    printf '1 %s typed\n' "$(date -u +%Y-%m-%d)"
    return 0
  }
  doc="$(currency_rates "$refresh")" || return 3
  usd="$(jq -r '.rates.USD // empty' <<<"$doc" 2>/dev/null || true)"
  rate="$(jq -r --arg c "$code" '.rates[$c] // empty' <<<"$doc" 2>/dev/null || true)"
  [[ -n "$usd" ]] || return 3
  # The table is EUR-based, so EUR itself is not in it: it is one over the dollar.
  [[ "$code" == "EUR" ]] && rate=1
  [[ -n "$rate" ]] || return 2
  printf '%s %s %s\n' \
    "$(awk -v r="$rate" -v u="$usd" 'BEGIN { printf "%.6g", (r / u) }')" \
    "$(jq -r '.as_of' <<<"$doc")" "$(jq -r '.source' <<<"$doc")"
}

# cmd_currency: the rate this machine uses, or would use.
cmd_currency() {
  local json=0 refresh=0 code=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --json)
      json=1
      shift
      ;;
    --refresh)
      refresh=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    -*) 
      echo "error: currency takes a code, --json, --refresh and --help (got: $1)" >&2
      exit 3
      ;;
    *)
      code="${1^^}"
      shift
      ;;
    esac
  done

  # With no code: the one the machine displays, so the answer matches `prices`.
  if [[ -z "$code" ]]; then
    code="USD"
    if [[ -f "$USER_CONFIG" ]]; then
      code="$(jq -r '.currency.code // "USD"' "$USER_CONFIG" 2>/dev/null || printf 'USD')"
    fi
  fi
  [[ "$code" =~ ^[A-Z]{3}$ ]] || {
    echo "error: a currency code is three letters, got: $code" >&2
    exit 3
  }

  local line="" per="" at="" from="" configured="" why=""
  line="$(currency_per_usd "$code" "$refresh")" || {
    case "$?" in
    2) why="the reference table has no $code" ;;
    *) why="no rate could be fetched (offline, or curl is missing)" ;;
    esac
  }
  if [[ -n "$line" ]]; then
    per="${line%% *}"
    line="${line#* }"
    at="${line%% *}"
    from="${line##* }"
  fi
  if [[ -f "$USER_CONFIG" ]]; then
    configured="$(jq -r '.currency.per_usd // empty' "$USER_CONFIG" 2>/dev/null || true)"
  fi

  local doc
  doc="$(jq -nc --arg code "$code" --arg per "$per" --arg at "$at" --arg from "$from" \
    --arg set "$configured" --arg why "$why" --arg cache "$(currency_cache)" '
    {code: $code,
     fetched: (if $per == "" then null else {per_usd: ($per | tonumber), as_of: $at, source: $from} end),
     configured: (if $set == "" then null else ($set | tonumber) end),
     used: (if $set != "" then ($set | tonumber)
            elif $per != "" then ($per | tonumber) else 1 end),
     reason: (if $why == "" then null else $why end),
     cache: $cache}')"

  if [[ "$json" -eq 1 ]]; then
    printf '%s\n' "$doc"
    return 0
  fi

  local used set_num
  used="$(jq -r '.used' <<<"$doc")"
  set_num="$(jq -r '.configured // empty' <<<"$doc")"
  printf 'currency\n'
  if [[ "$code" == "USD" ]]; then
    printf '  = prices are in USD, so nothing is converted\n'
    return 0
  fi
  if [[ -n "$set_num" ]]; then
    printf '  = 1 USD = %s %s   (typed, so it wins)\n' "$set_num" "$code"
  elif [[ -n "$per" ]]; then
    printf '  = 1 USD = %s %s   (%s reference rate, %s)\n' "$per" "$code" "$from" "$at"
  else
    printf '  - 1 USD = ? %s   %s\n' "$code" "$why"
    printf '    type one yourself: handoff config --user set currency.per_usd <n>\n'
    return 0
  fi
  if [[ -z "$set_num" ]] || [[ "$used" != "$set_num" ]]; then
    printf '    to fix a number instead: handoff config --user set currency.per_usd <n>\n'
    printf '    --refresh asks for a new rate; %s\n' "$(currency_cache)"
  fi
}

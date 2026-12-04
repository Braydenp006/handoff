#!/usr/bin/env bash
# prices.sh — what a model costs, typed once, stamped, in your own currency
#
# Sourced by bin/handoff; defines functions only, runs nothing.
#
# Why there is no shipped catalogue: a vendor's price page is the only authority
# on a vendor's price, and nothing here can fetch or verify one. A number invented
# in this file and stamped with today's date would be indistinguishable from one
# somebody checked, which is exactly the failure this project refuses. So a price
# is a **typed fact**: it is written with `handoff config --user`, it carries the
# day it was typed (`as_of`), and every rendering shows that date next to it.
#
#   handoff config --user set prices.claude-sonnet-4-5.in 3
#   handoff config --user set prices.claude-sonnet-4-5.out 15
#
# The unit is USD per million tokens, because that is what vendors publish and
# what every worker reports its own cost in. A display currency is a presentation
# of those numbers. A price is typed, because nothing here can verify a vendor's
# catalogue. The rate is not: it is published, so `handoff currency` reads the
# ECB's daily table and this file only renders what that rate says. A rate typed
# by hand wins over the fetched one. With no rate at all the amounts stay in USD
# and say why.

# --- what the display currency is --------------------------------------------

CUR_CODE="USD"
CUR_RATE=""
CUR_AT=""
CUR_LOADED=0

currency_state() {
  [[ "$CUR_LOADED" -eq 1 ]] && return 0
  CUR_LOADED=1
  [[ -f "$USER_CONFIG" ]] || return 0
  local out
  out="$(jq -r '[.currency.code // "USD", .currency.per_usd // "", .currency.rate_at // ""]
    | @tsv' "$USER_CONFIG" 2>/dev/null || true)"
  [[ -n "$out" ]] || return 0
  IFS=$'\t' read -r CUR_CODE CUR_RATE CUR_AT <<<"$out"
  [[ -n "$CUR_CODE" ]] || CUR_CODE="USD"
  return 0
}

money_symbol() { # <CODE> -> the symbol people read, or the code when uncommon
  case "$1" in
  USD) printf '%s' '$' ;;
  CAD) printf '%s' 'CA$' ;;
  AUD) printf '%s' 'A$' ;;
  NZD) printf '%s' 'NZ$' ;;
  HKD) printf '%s' 'HK$' ;;
  SGD) printf '%s' 'S$' ;;
  MXN) printf '%s' 'MX$' ;;
  BRL) printf '%s' 'R$' ;;
  EUR) printf '%s' '€' ;;
  GBP) printf '%s' '£' ;;
  JPY | CNY) printf '%s' '¥' ;;
  INR) printf '%s' '₹' ;;
  KRW) printf '%s' '₩' ;;
  ILS) printf '%s' '₪' ;;
  RUB) printf '%s' '₽' ;;
  CHF) printf '%s' 'CHF ' ;;
  SEK | NOK | DKK) printf '%s' 'kr ' ;;
  PLN) printf '%s' 'zł ' ;;
  CZK) printf '%s' 'Kč ' ;;
  ZAR) printf '%s' 'R ' ;;
  TRY) printf '%s' '₺' ;;
  *) printf '%s ' "$1" ;;
  esac
}

# The rate a display figure is multiplied by: 1 for USD, 1 for a currency whose
# rate nobody typed (a wrong number is worse than an unconverted one, and
# money_note says so), otherwise the typed rate.
currency_rate() {
  currency_state
  if [[ "$CUR_CODE" != "USD" && -n "$CUR_RATE" ]]; then
    printf '%s' "$CUR_RATE"
  else
    printf '1'
  fi
}

# money_note -> the sentence that explains the currency, or nothing when the
# amounts are already USD (as vendors report them).
money_note() {
  currency_state
  [[ "$CUR_CODE" == "USD" ]] && return 0
  if [[ -n "$CUR_RATE" ]]; then
    printf 'amounts in %s at %s per USD (rate typed %s)' \
      "$CUR_CODE" "$(awk -v r="$CUR_RATE" 'BEGIN { printf "%.5f", r + 0 }')" \
      "${CUR_AT:-an unknown date}"
  else
    printf 'no rate is typed for %s, so amounts stay in USD' "$CUR_CODE"
  fi
}

# --- the numbers -------------------------------------------------------------

# prices_config_json [repo config path] -> {prices: <typed>, used: [model names
# the configured workers ask for]}. The union is the table: a model somebody
# priced, and a model a worker would use that nobody has priced yet.
prices_config_json() {
  local repo_cfg="${1:-}" prices='{}' used='[]' cfg="$USER_CONFIG" view=""
  # cfg_merged hands back a *path* to the merged view, so jq is pointed at a file
  # either way and neither branch accidentally parses a path as JSON.
  if [[ -n "$repo_cfg" ]]; then
    view="$(cfg_merged "$repo_cfg")"
  elif [[ -f "$cfg" ]]; then
    view="$cfg"
  fi
  if [[ -n "$view" ]]; then
    # Both spellings, and the whole set: a worker configured with several models
    # leaves every one of them to be priced, not only the one a run would pick.
    used="$(jq -c '[
        ((.workers // {}) | to_entries[] | (.value.default // .value.model // empty)),
        ((.workers // {}) | to_entries[] | ((.value.models // [])[]))
      ] | map(select(length > 0)) | unique' "$view" 2>/dev/null || printf '[]')"
  fi
  [[ -f "$cfg" ]] && prices="$(jq -c '.prices // {}' "$cfg" 2>/dev/null || true)"
  [[ -n "$prices" ]] || prices='{}'
  jq -nc --argjson p "$prices" --argjson u "$used" '{prices: $p, used: $u}'
}

# prices_doc <stale days> <rate> <symbol> [repo config path] -> one array of
# models, with both the USD number and the display string beside it, so the
# table and the JSON cannot print different amounts.
prices_doc() {
  local stale="${1:-90}" rate="${2:-1}" sym="${3:-$}" repo_cfg="${4:-}"
  jq -n --argjson stale "$stale" --argjson rate "$rate" --arg sym "$sym" \
    --argjson now "$(date -u +%s)" \
    --argjson cfg "$(prices_config_json "$repo_cfg")" '
    def f2: (.*100|round) as $c
      | "\(($c/100)|floor).\(($c%100) as $f | if $f < 10 then "0\($f)" else "\($f)" end)";
    def money($v): if $v == null then null else $sym + (($v * $rate) | f2) end;
    ($cfg.prices) as $p
    | ([($p | keys[]), ($cfg.used[])] | unique) as $names
    | [$names[] as $m
       | ($p[$m] // {}) as $e
       | {model: $m,
          in_usd: ($e.in // null), out_usd: ($e.out // null),
          cache_read_usd: ($e.cache_read // null),
          as_of: ($e.as_of // null),
          priced: ((($e.in // null) != null) or (($e.out // null) != null))}
       | .age_days = (if .as_of == null then null
                      else ((($now - (.as_of | strptime("%Y-%m-%d") | mktime))
                             / 86400) | floor) end)
       | .stale = (.age_days != null and .age_days > $stale)
       | .in_display = money(.in_usd)
       | .out_display = money(.out_usd)
       | .cache_read_display = money(.cache_read_usd)]
    | sort_by(.model)'
}

# prices_estimate <doc> <model> <in> <out> <cache read> <rate> <symbol>
prices_estimate() {
  local doc="$1" model="$2" tin="$3" tout="$4" tcache="$5" rate="$6" sym="$7"
  jq -c --arg m "$model" --argjson i "$tin" --argjson o "$tout" \
    --argjson c "$tcache" --argjson rate "$rate" --arg sym "$sym" '
    def f2: (.*100|round) as $c
      | "\(($c/100)|floor).\(($c%100) as $f | if $f < 10 then "0\($f)" else "\($f)" end)";
    def f4: (.*10000|round) as $c
      | "\(($c/10000)|floor).\(($c%10000) | tostring | ("0000" + .)[-4:])";
    def money($v): if $v == null then null else $sym + (($v * $rate) | f2) end;
    def money4($v): if $v == null then null else $sym + (($v * $rate) | f4) end;
    (map(select(.model == $m)) | .[0] // null) as $row
    | if $row == null or ($row.priced | not) then null
      else $row
        | {model: .model, as_of: .as_of,
           in_usd: .in_usd, out_usd: .out_usd, cache_read_usd: .cache_read_usd,
           tokens: {input: $i, output: $o, cache_read: $c},
           lines: [{kind: "in", tokens: $i, price_usd: .in_usd,
                    usd: (($i / 1000000) * (.in_usd // 0))},
                   {kind: "out", tokens: $o, price_usd: .out_usd,
                    usd: (($o / 1000000) * (.out_usd // 0))},
                   {kind: "cache", tokens: $c, price_usd: .cache_read_usd,
                    usd: (($c / 1000000) * (.cache_read_usd // 0))}]}
        | .lines = (.lines
            | map(. + {price_display: money(.price_usd), display: money4(.usd)})
            | map(.usd = ((.usd * 1000000) | round / 1000000)))
        | .usd = ((.lines | map(.usd) | add) * 1000000 | round / 1000000)
        | .display = money4(.usd)
      end' <<<"$doc"
}

# price_line <tokens> -> "1,234" (thousands are read, not counted)
price_line() {
  printf '%s' "${1:-0}" | sed ':a;s/\B[0-9]\{3\}\>/,&/;ta'
}

# --- the command -------------------------------------------------------------

cmd_prices() {
  local json=0 model="" tokens="" cache_read="" stale=90 usd_only=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --json)
      json=1
      shift
      ;;
    --model)
      model="${2:?--model needs a model name}"
      shift 2
      ;;
    --tokens)
      tokens="${2:?--tokens needs IN,OUT}"
      shift 2
      ;;
    --cache-read)
      cache_read="${2:?--cache-read needs a number}"
      shift 2
      ;;
    --stale-days)
      stale="${2:?--stale-days needs a number}"
      shift 2
      ;;
    --usd)
      usd_only=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "error: prices takes --model, --tokens, --cache-read, --stale-days, --usd, --json and --help (got: $1)" >&2
      exit 3
      ;;
    esac
  done
  [[ "$stale" =~ ^[0-9]+$ ]] || {
    echo "error: --stale-days takes a number, got: $stale" >&2
    exit 3
  }

  local code rate sym repo_cfg="" show_code
  currency_state
  code="$CUR_CODE"
  rate="$(currency_rate)"
  # A code with no rate typed is not a conversion: the figure is still USD, and
  # printing it with another currency's symbol would be the one lie a table like
  # this must not tell.
  show_code="$code"
  [[ "$code" != "USD" && -z "$CUR_RATE" ]] && show_code="USD"
  sym="$(money_symbol "$show_code")"
  if [[ "$usd_only" -eq 1 ]]; then
    code="USD"
    show_code="USD"
    rate="1"
    sym='$'
  fi
  local repo
  repo="$(git rev-parse --show-toplevel 2>/dev/null || true)"
  [[ -n "$repo" ]] && repo_cfg="$repo/.handoff.json"

  local doc
  doc="$(prices_doc "$stale" "$rate" "$sym" "$repo_cfg")"
  jq -e 'type == "array"' >/dev/null 2>&1 <<<"$doc" || doc='[]'

  # The estimate: one model's price applied to a token count. It is arithmetic on
  # a typed fact, so it says whose price and which day, and never stands in for a
  # cost a worker reported.
  local est='null'
  if [[ -n "$tokens" ]]; then
    [[ -n "$model" ]] || {
      echo "error: --tokens needs --model, so the tokens can be priced" >&2
      exit 3
    }
    local tin="${tokens%%,*}" tout="${tokens#*,}"
    [[ "$tout" == "$tokens" ]] && tout="0"
    [[ "$tin" =~ ^[0-9]+$ && "$tout" =~ ^[0-9]+$ ]] || {
      echo "error: --tokens takes IN,OUT as whole token counts, got: $tokens" >&2
      exit 3
    }
    local tcache="${cache_read:-0}"
    [[ "$tcache" =~ ^[0-9]+$ ]] || {
      echo "error: --cache-read takes a whole token count, got: $cache_read" >&2
      exit 3
    }
    est="$(prices_estimate "$doc" "$model" "$tin" "$tout" "$tcache" "$rate" "$sym")"
    if [[ "$est" == "null" ]]; then
      printf 'error: no price is typed for %s, so its tokens have no price\n' "$model" >&2
      printf '       handoff config --user set prices.%s.in <usd per Mtok>\n' "$model" >&2
      printf '       handoff config --user set prices.%s.out <usd per Mtok>\n' "$model" >&2
      exit 3
    fi
  fi

  if [[ "$json" -eq 1 ]]; then
    jq -n --arg code "$code" --argjson rate "$rate" --arg at "$CUR_AT" \
      --arg note "$(money_note)" --argjson models "$doc" --argjson est "$est" '
      {currency: {code: $code, per_usd: (if $rate == 1 and $code == "USD" then null else $rate end),
                  rate_at: (if $at == "" then null else $at end),
                  note: (if $note == "" then null else $note end),
                  source: "typed"},
       models: $models, estimate: $est}'
    return 0
  fi

  printf 'handoff prices\n\n'
  if [[ "$(jq -r 'length' <<<"$doc")" -eq 0 ]]; then
    printf '  no model is priced, and no configured worker names one.\n'
    printf '  a price is typed, never fetched:\n'
    printf '    handoff config --user set prices.<model>.in <usd per Mtok>\n'
    return 0
  fi

  printf '  %-30s %10s %10s %11s  %-11s %s\n' \
    "model" "in/Mtok" "out/Mtok" "cache/Mtok" "as of" "age"
  local flagged=0 m in_v out_v cache_v as_of age priced stale_row
  while IFS=$'\t' read -r m in_v out_v cache_v as_of age priced stale_row; do
    [[ -n "$m" ]] || continue
    local age_text="-"
    if [[ "$age" != "-" ]]; then
      case "$age" in
      0) age_text="today" ;;
      1) age_text="1d" ;;
      *) age_text="${age}d" ;;
      esac
    fi
    [[ "$stale_row" == "true" ]] && flagged=1
    if [[ "$priced" != "true" ]]; then
      printf '  %-30s %10s %10s %11s  %-11s %s\n' \
        "$m" "not priced" "-" "-" "${as_of}" "$age_text"
      continue
    fi
    printf '  %-30s %10s %10s %11s  %-11s %s%s\n' \
      "$m" "$in_v" "$out_v" "$cache_v" "${as_of}" "$age_text" \
      "$([[ "$stale_row" == "true" ]] && printf ' !' || true)"
    # A tab-separated row with a sentinel for every empty cell: `read` with a tab
    # IFS collapses consecutive tabs, and an empty column would shift the row.
  done < <(jq -r '.[] | [.model,
      (.in_display // "-"), (.out_display // "-"), (.cache_read_display // "-"),
      (.as_of // "-"), (if .age_days == null then "-" else (.age_days | tostring) end),
      (.priced | tostring), (.stale | tostring)] | @tsv' <<<"$doc")

  printf '\n'
  printf '  USD per million tokens, typed by you: no vendor price is fetched or\n'
  printf '  shipped, and every row carries the day it was typed.\n'
  local note
  note="$(money_note)"
  [[ -n "$note" ]] && printf '  %s\n' "$note"
  [[ "$flagged" -eq 1 ]] && printf '  ! older than %s days: check the vendor page before trusting it\n' "$stale"
  printf '  "not priced" is a model a configured worker asks for:\n'
  printf '    handoff config --user set prices.<model>.in <usd per Mtok>\n'
  printf '    handoff config --user set prices.<model>.out <usd per Mtok>\n'
  printf '    handoff config --user set currency.code <CODE>   (then: handoff currency)\n'

  if [[ "$est" != "null" ]]; then
    local tin tout tcache label price
    tin="$(jq -r '.tokens.input' <<<"$est")"
    tout="$(jq -r '.tokens.output' <<<"$est")"
    tcache="$(jq -r '.tokens.cache_read' <<<"$est")"
    printf '\n  estimate: %s in + %s out' "$(price_line "$tin")" "$(price_line "$tout")"
    [[ "$tcache" != "0" ]] && printf ' + %s cache read' "$(price_line "$tcache")"
    printf ' on %s\n' "$(jq -r '.model' <<<"$est")"
    local i
    for i in in out cache; do
      [[ "$i" == "cache" && "$tcache" == "0" ]] && continue
      label="$i"
      printf '    %-6s %12s x %10s/Mtok = %s\n' "$label" \
        "$(price_line "$(jq -r --arg k "$i" '.lines[] | select(.kind == $k) | .tokens' <<<"$est")")" \
        "$(jq -r --arg k "$i" '.lines[] | select(.kind == $k) | .price_display' <<<"$est")" \
        "$(jq -r --arg k "$i" '.lines[] | select(.kind == $k) | .display' <<<"$est")"
    done
    printf '    %-6s %12s   %10s   %s  (prices as of %s, typed)\n' "=" "" "" \
      "$(jq -r '.display' <<<"$est")" "$(jq -r '.as_of' <<<"$est")"
  fi
  return 0
}

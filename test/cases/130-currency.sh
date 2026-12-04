# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the display rate: the one number that is fetched, not typed --------------
# A price is typed because nothing can verify a vendor's catalogue. A rate is
# published, so it is read from the reference table - once a day, and from a
# fixture here, because a test may not depend on the network.
fx_dir="$(mktemp -d)"
TMPDIRS+=("$fx_dir")
mkdir -p "$fx_dir/xdg"
cat >"$fx_dir/ecb.xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<gesmes:Envelope xmlns:gesmes="http://www.gesmes.org/xml/2002-08-01">
<Cube>
 <Cube time='2026-12-01'>
  <Cube currency='USD' rate='1.25'/>
  <Cube currency='CAD' rate='1.75'/>
  <Cube currency="JPY" rate="200"/>
 </Cube>
</Cube>
</gesmes:Envelope>
XML
fx_env() {
  printf '%s\n' "XDG_CONFIG_HOME=$fx_dir/xdg/config" "XDG_CACHE_HOME=$fx_dir/xdg/cache" \
    "HANDOFF_FX_URL=file://$fx_dir/ecb.xml" "PATH=$FAKE_BIN:/usr/bin:/bin"
}
fx_run() { env $(fx_env) "$HANDOFF" "$@"; }

if fx_run currency CAD --json >"$fx_dir/cad.json" 2>&1 &&
  jq -e '.code == "CAD" and .fetched.per_usd == 1.4 and .fetched.source == "ecb"
    and (.fetched.as_of | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$"))
    and .configured == null and .used == 1.4' "$fx_dir/cad.json" >/dev/null 2>&1 &&
  fx_run currency USD --json | jq -e '.used == 1 and .fetched.per_usd == 1' >/dev/null 2>&1 &&
  fx_run currency EUR --json | jq -e '.fetched.per_usd == 0.8' >/dev/null 2>&1 &&
  fx_run currency JPY --json | jq -e '.fetched.per_usd == 160' >/dev/null 2>&1; then
  printf 'ok   %s\n' "currency reads the reference table, both quote styles and EUR"
  PASS=$((PASS + 1))
else
  printf 'FAIL currency reads the reference table, both quote styles and EUR\n'
  cat "$fx_dir/cad.json" | head -3 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Cached for a day: with the source gone, the answer still comes back. --refresh
# is how a caller asks anyway, and then the failure is reported instead.
mv "$fx_dir/ecb.xml" "$fx_dir/ecb.xml.away"
cached_ok=0
fx_run currency CAD --json | jq -e '.fetched.per_usd == 1.4' >/dev/null 2>&1 && cached_ok=1
refreshed="$(fx_run currency CAD --json --refresh 2>&1)"
mv "$fx_dir/ecb.xml.away" "$fx_dir/ecb.xml"
if [[ "$cached_ok" -eq 1 ]] &&
  jq -e '.fetched == null and (.reason | test("no rate"))' <<<"$refreshed" >/dev/null 2>&1; then
  printf 'ok   %s\n' "currency answers from the cache, and --refresh admits it cannot"
  PASS=$((PASS + 1))
else
  printf 'FAIL currency answers from the cache, and --refresh admits it cannot\n'
  printf '%s\n' "$refreshed" | head -3 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A rate you typed wins over the fetched one, and says so: "typed" is a different
# fact from "ecb", and the table is where that matters.
fx_run config --user set currency.code CAD >/dev/null 2>&1
fx_run config --user set currency.per_usd 1.5 >/dev/null 2>&1
fx_run config --user set currency.source typed >/dev/null 2>&1
if fx_run currency --json | jq -e '.configured == 1.5 and .used == 1.5 and .fetched.per_usd == 1.4' >/dev/null 2>&1 &&
  fx_run currency | grep -qF 'typed, so it wins'; then
  printf 'ok   %s\n' "a typed rate wins over the fetched one"
  PASS=$((PASS + 1))
else
  printf 'FAIL a typed rate wins over the fetched one\n'
  fx_run currency | head -3 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Back to USD: the rate and its date go, so nothing stale is left behind.
fx_run config --user set currency.code USD >/dev/null 2>&1
if jq -e '.currency.code == "USD" and (.currency | has("per_usd") | not)
    and (.currency | has("source") | not)' \
  "$fx_dir/xdg/config/handoff/config.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "choosing USD drops the rate and its source"
  PASS=$((PASS + 1))
else
  printf 'FAIL choosing USD drops the rate and its source\n'
  jq -c '.currency' "$fx_dir/xdg/config/handoff/config.json" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# doctor says when a code has no rate, or a rate has aged: both are silent
# confusions otherwise.
printf '%s\n' '{"currency":{"code":"CAD"}}' >"$fx_dir/xdg/config/handoff/config.json"
doc_no_rate="$(cd "$(new_repo)" && PATH="$FAKE_BIN:$PATH" XDG_CONFIG_HOME="$fx_dir/xdg/config" \
  "$HANDOFF" doctor 2>&1)"
printf '%s\n' '{"currency":{"code":"CAD","per_usd":1.4,"rate_at":"2020-01-01","source":"ecb"}}' \
  >"$fx_dir/xdg/config/handoff/config.json"
doc_stale="$(cd "$(new_repo)" && PATH="$FAKE_BIN:$PATH" XDG_CONFIG_HOME="$fx_dir/xdg/config" \
  "$HANDOFF" doctor 2>&1)"
if grep -qF 'no rate is set' <<<"$doc_no_rate" &&
  grep -qF 'days old' <<<"$doc_stale"; then
  printf 'ok   %s\n' "doctor warns about a missing and an aged rate"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor warns about a missing and an aged rate\n'
  grep -E 'currency' <<<"$doc_no_rate" <<<"$doc_stale" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

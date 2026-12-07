# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: the report prices a run that reported no cost --------------------
# Vibe's hosted models report cost_usd 0 but still draw down a money budget, so
# a priced model is estimated from the typed table. A row that carries a real
# cost keeps it, and a model nobody priced stays at 0.
repo="$(new_repo)"
mkdir -p "$repo/.handoff"
cat >"$repo/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,agy_status,worker_status,duration_s,input_tokens,output_tokens,thinking_tokens,total_tokens,files_changed,acceptance,cache_read_tokens,steps,rounds,provider,model_requested,model_used,cost_usd,category
2026-12-01T10:00:00Z,handoff/a,vibe:costtest,SUCCESS,done,10,1000000,100000,0,1100000,1,PASS,400000,2,1,vibe,,vibe:costtest,0,ui
2026-12-01T11:00:00Z,handoff/b,vibe:notpriced,SUCCESS,done,10,1000000,100000,0,1100000,1,PASS,0,2,1,vibe,,vibe:notpriced,0,ui
2026-12-01T12:00:00Z,handoff/c,vibe:reported,SUCCESS,done,10,1000000,100000,0,1100000,1,PASS,0,2,1,vibe,,vibe:reported,2.5,ui
CSV
cp "$repo/.handoff/usage.csv" "$repo/usage.orig"

# The prices are typed, so this test types them: a config of its own, so no
# other case reads them. in 1, out 4, cache read 0.1 USD per million tokens.
cfg="$repo/cfg"
price() { (cd "$repo" && XDG_CONFIG_HOME="$cfg" "$ROOT/bin/handoff" config --user set "$@"); }
price prices.vibe:costtest.in 1 >/dev/null
price prices.vibe:costtest.out 4 >/dev/null
price prices.vibe:costtest.cache_read 0.1 >/dev/null

json="$(cd "$repo" && XDG_CONFIG_HOME="$cfg" "$ROOT/bin/handoff-report" --json 2>/dev/null)" || json=""

check() {
  local name="$1" filter="$2" want="$3" got
  got="$(printf '%s' "$json" | jq -r "$filter" 2>/dev/null)"
  if [[ -n "$json" && "$got" == "$want" ]]; then
    printf 'ok   %s\n' "$name"
    PASS=$((PASS + 1))
  else
    printf 'FAIL %s\n' "$name"
    printf '  want %s, got %s\n' "$want" "$got"
    printf '%s\n' "$json" | jq . | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
}

# 600,000 fresh input at 1/Mtok + 100,000 output at 4/Mtok + 400,000 cache
# reads at 0.1/Mtok = 0.6 + 0.4 + 0.04 = 1.04.
check "report prices a run that reported no cost" \
  '.groups[] | select(.model == "vibe:costtest") | ((.cost * 10000) | round) / 10000' \
  "1.04"

check "report leaves an unpriced model at zero" \
  '.groups[] | select(.model == "vibe:notpriced") | ((.cost * 10000) | round) / 10000' \
  "0"

check "report keeps a cost the worker reported" \
  '.groups[] | select(.model == "vibe:reported") | ((.cost * 10000) | round) / 10000' \
  "2.5"

if cmp -s "$repo/usage.orig" "$repo/.handoff/usage.csv"; then
  printf 'ok   %s\n' "report estimates cost without rewriting the ledger"
  PASS=$((PASS + 1))
else
  printf 'FAIL report estimates cost without rewriting the ledger\n'
  diff "$repo/usage.orig" "$repo/.handoff/usage.csv" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

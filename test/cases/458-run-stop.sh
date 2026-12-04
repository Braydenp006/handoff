# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

last_field() {
  awk -F, 'END { print $NF }' "$1" 2>/dev/null
}

usage_header() {
  head -1 "$1" 2>/dev/null
}

run_handoff() {
  set +e
  (cd "$dir" && FAKE_MODE="$1" PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
  set -e
}

name="a passing run records stop passed"
dir="$(new_repo)"
brief="$(write_brief 'true' hello.txt)"
run_handoff ok
header="$(usage_header "$dir/.handoff/usage.csv")"
last="$(last_field "$dir/.handoff/usage.csv")"
if [[ "$header" == *,category,stop && "$last" == "passed" ]]; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  sed 's/^/    /' "$dir/out.txt"
  printf '    header: %s\n    last field: %s\n' "$header" "$last"
  FAIL=$((FAIL + 1))
fi

name="a failed check records failed_check"
dir="$(new_repo)"
brief="$(write_brief 'false' hello.txt)"
run_handoff ok
last="$(last_field "$dir/.handoff/usage.csv")"
if [[ "$last" == "failed_check" ]]; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  sed 's/^/    /' "$dir/out.txt"
  printf '    last field: %s\n' "$last"
  FAIL=$((FAIL + 1))
fi

name="a worker that fails records error"
dir="$(new_repo)"
brief="$(write_brief 'true' hello.txt)"
run_handoff fail
last="$(last_field "$dir/.handoff/usage.csv")"
if [[ "$last" == "error" ]]; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  sed 's/^/    /' "$dir/out.txt"
  printf '    last field: %s\n' "$last"
  FAIL=$((FAIL + 1))
fi

name="a worker that hits its turn limit records turn_limit"
dir="$(new_repo)"
brief="$(write_brief 'true' hello.txt)"
run_handoff cap
last="$(last_field "$dir/.handoff/usage.csv")"
if [[ "$last" == "turn_limit" ]]; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  sed 's/^/    /' "$dir/out.txt"
  printf '    last field: %s\n' "$last"
  FAIL=$((FAIL + 1))
fi

name="an old usage.csv gains the stop column"
dir="$(new_repo)"
brief="$(write_brief 'true' hello.txt)"
mkdir -p "$dir/.handoff"
old_header='timestamp,branch,model,agy_status,worker_status,duration_s,input_tokens,output_tokens,thinking_tokens,total_tokens,files_changed,acceptance,cache_read_tokens,steps,rounds,provider,model_requested,model_used,cost_usd,category'
old_row='2026-01-01T00:00:00Z,handoff/old,agy:fake,SUCCESS,done,10,1,2,0,3,1,PASS,0,4,1,unknown,default,default,0,ui'
printf '%s\n%s\n' "$old_header" "$old_row" >"$dir/.handoff/usage.csv"
run_handoff ok
header="$(usage_header "$dir/.handoff/usage.csv")"
kept="$(sed -n '2p' "$dir/.handoff/usage.csv")"
last="$(last_field "$dir/.handoff/usage.csv")"
if [[ "$header" == *,category,stop && "$kept" == "$old_row" && "$last" == "passed" ]]; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  sed 's/^/    /' "$dir/out.txt"
  printf '    header: %s\n    old row: %s\n    last field: %s\n' "$header" "$kept" "$last"
  FAIL=$((FAIL + 1))
fi

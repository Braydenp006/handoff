# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# last_field <file>: the category field (second to last, before stop) of the last line
last_field() {
  awk -F, 'END { print $(NF-1) }' "$1" 2>/dev/null
}

# first_field... header of the usage file, empty when the file is missing
usage_header() {
  head -1 "$1" 2>/dev/null
}

name="a run records its brief's category"
dir="$(new_repo)"
brief="$(write_brief 'true' hello.txt 'Category: UI')"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
set -e
header="$(usage_header "$dir/.handoff/usage.csv")"
last="$(last_field "$dir/.handoff/usage.csv")"
if [[ "$header" == *,category,stop && "$last" == "ui" ]]; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  sed 's/^/    /' "$dir/out.txt"
  printf '    header: %s\n    last field: %s\n' "$header" "$last"
  FAIL=$((FAIL + 1))
fi

name="a brief without a category is general"
dir="$(new_repo)"
brief="$(write_brief 'true')"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
set -e
last="$(last_field "$dir/.handoff/usage.csv")"
if [[ "$last" == "general" ]]; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  sed 's/^/    /' "$dir/out.txt"
  printf '    last field: %s\n' "$last"
  FAIL=$((FAIL + 1))
fi

name="an old usage.csv gains the column"
dir="$(new_repo)"
brief="$(write_brief 'true')"
mkdir -p "$dir/.handoff"
old_header='timestamp,branch,model,agy_status,worker_status,duration_s,input_tokens,output_tokens,thinking_tokens,total_tokens,files_changed,acceptance,cache_read_tokens,steps,rounds,provider,model_requested,model_used,cost_usd'
old_row='2026-01-01T00:00:00Z,handoff/old,agy:fake,SUCCESS,done,10,1,2,0,3,1,PASS,0,4,1,unknown,default,default,0'
printf '%s\n%s\n' "$old_header" "$old_row" >"$dir/.handoff/usage.csv"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
set -e
header="$(usage_header "$dir/.handoff/usage.csv")"
kept="$(sed -n '2p' "$dir/.handoff/usage.csv")"
last="$(last_field "$dir/.handoff/usage.csv")"
if [[ "$header" == *,category,stop && "$kept" == "$old_row" && "$last" == "general" ]]; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  sed 's/^/    /' "$dir/out.txt"
  printf '    header: %s\n    old row: %s\n    last field: %s\n' "$header" "$kept" "$last"
  FAIL=$((FAIL + 1))
fi

name="the plan shows the category"
dir="$(new_repo)"
brief="$(write_brief 'true' hello.txt 'Category: UI')"
set +e
plan_json="$(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" --dry-run --json 2>&1)"
plan_text="$(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" --dry-run 2>&1)"
set -e
category="$(printf '%s' "$plan_json" | jq -r '.category' 2>/dev/null)"
if [[ "$category" == "ui" ]] && printf '%s\n' "$plan_text" | grep -qE 'category: +ui'; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  printf '%s\n%s\n' "$plan_json" "$plan_text" | sed 's/^/    /'
  printf '    json category: %s\n' "$category"
  FAIL=$((FAIL + 1))
fi

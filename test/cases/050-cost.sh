# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Cost: provider, requested vs used model, and real cost ------------------
# The CLI resolves aliases, so the model asked for and the model used differ;
# both are recorded, and cost only counts when the provider actually bills.
dir="$(new_repo)"
set_config "$dir" '.workers.vibe.provider = "zai"'
brief="$(write_brief "test -f hello.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok FAKE_COST=0.42 FAKE_MODEL_USED=glm-5-3 \
  PATH="$FAKE_BIN:$PATH" "$HANDOFF" --worker vibe --model glm-5 \
  --json "$brief" >"$dir/out.json" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.provider == "zai" and .model_requested == "glm-5"
         and .model_used == "glm-5-3" and .cost_usd == 0.42' "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "cost json fields"
  PASS=$((PASS + 1))
else
  printf 'FAIL cost json fields: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json"
  FAIL=$((FAIL + 1))
fi

# The prose report names the difference instead of hiding it behind the request.
if grep -qF "used: glm-5-3" "$dir"/.handoff/runs/*/last-report.md &&
  grep -qF "provider: zai" "$dir"/.handoff/runs/*/last-report.md &&
  grep -qF "cost: \$0.42" "$dir"/.handoff/runs/*/last-report.md; then
  printf 'ok   %s\n' "cost in the report"
  PASS=$((PASS + 1))
else
  printf 'FAIL cost in the report\n'
  sed 's/^/    /' "$dir"/.handoff/runs/*/last-report.md
  FAIL=$((FAIL + 1))
fi

# usage.csv carries the four cost columns, in order, with the values above
# (then category and stop, the columns after them).
header="$(head -1 "$dir/.handoff/usage.csv")"
row="$(tail -1 "$dir/.handoff/usage.csv")"
costcols="$(printf '%s' "$row" | awk -F, '{print $(NF-5) ", " $(NF-4) ", " $(NF-3) ", " $(NF-2)}')"
if [[ "$header" == *,provider,model_requested,model_used,cost_usd,category,stop ]] &&
  [[ "$costcols" == "zai, glm-5, glm-5-3, 0.42" ]]; then
  printf 'ok   %s\n' "usage csv cost columns"
  PASS=$((PASS + 1))
else
  printf 'FAIL usage csv cost columns\n'
  printf '    header: %s\n    row: %s\n' "$header" "$row"
  FAIL=$((FAIL + 1))
fi

# handoff-report reads them: cost per worker:model, and the alias difference.
set +e
(cd "$dir" && "$ROOT/bin/handoff-report" >"$dir/rep.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF '$0.42' "$dir/rep.txt" &&
  grep -qF "requested: glm-5" "$dir/rep.txt" &&
  grep -qF "used:      glm-5-3" "$dir/rep.txt"; then
  printf 'ok   %s\n' "report shows cost and alias"
  PASS=$((PASS + 1))
else
  printf 'FAIL report shows cost and alias: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/rep.txt"
  FAIL=$((FAIL + 1))
fi

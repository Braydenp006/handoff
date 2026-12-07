# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: handoff recommend names a lone measured model --------------------
# A category where only one model has 3+ runs has nothing to compare, so the
# report lists it under `single` instead of `picks`. recommend names that model
# in words, offers it no routing command, and still prints the closing line.
sgl_repo="$(new_repo)"
sgl_json="$sgl_repo/report.json"
cat >"$sgl_json" <<'JSON'
{
  "picks": [
    {"category": "api", "model": "vibe:mistral-large", "runs": 6,
     "pass_rate": 1, "weighted_pass_rate": 1, "median_s": 42,
     "reason": "100% of 6 runs, weighted 100%"}
  ],
  "single": [
    {"category": "bugfix", "model": "vibe:a", "runs": 6, "pass_rate": 100}
  ]
}
JSON

# One pick row, then the single line, then the closing sentence last.
sgl_all="$(cd "$sgl_repo" && HANDOFF_RECOMMEND_FROM="$sgl_json" \
  "$HANDOFF" recommend 2>&1)"
if grep -qxF 'bugfix  only vibe:a measured (6 runs), no comparison yet' <<<"$sgl_all" &&
  grep -qE '^api ' <<<"$sgl_all" &&
  ! grep -qF 'routing.bugfix' <<<"$sgl_all" &&
  [[ "$(tail -n 1 <<<"$sgl_all")" == 'A pick is a suggestion; nothing is routed until you run the command.' ]]; then
  printf 'ok   %s\n' "recommend prints the single line and no command for it"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "recommend prints the single line and no command for it"
  sed 's/^/    /' <<<"$sgl_all" | head -20
  FAIL=$((FAIL + 1))
fi

# --json keeps the pick shape and adds the measured-on-its-own list.
sgl_json_out="$(cd "$sgl_repo" && HANDOFF_RECOMMEND_FROM="$sgl_json" \
  "$HANDOFF" recommend --json 2>&1)"
if jq -e '.recommendations | length == 1' <<<"$sgl_json_out" >/dev/null 2>&1 &&
  jq -e '.single | length == 1' <<<"$sgl_json_out" >/dev/null 2>&1 &&
  jq -e '.single[0] | .category == "bugfix" and .model == "vibe:a" and .runs == 6 and .pass_rate == 100' <<<"$sgl_json_out" >/dev/null 2>&1; then
  printf 'ok   %s\n' "recommend --json carries picks and single"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "recommend --json carries picks and single"
  sed 's/^/    /' <<<"$sgl_json_out" | head -10
  FAIL=$((FAIL + 1))
fi

# --category filters the single list the same way it filters picks.
sgl_cat="$(cd "$sgl_repo" && HANDOFF_RECOMMEND_FROM="$sgl_json" \
  "$HANDOFF" recommend --category bugfix 2>&1)"
sgl_cat_json="$(cd "$sgl_repo" && HANDOFF_RECOMMEND_FROM="$sgl_json" \
  "$HANDOFF" recommend --category bugfix --json 2>&1)"
if grep -qxF 'bugfix  only vibe:a measured (6 runs), no comparison yet' <<<"$sgl_cat" &&
  ! grep -qE '^api ' <<<"$sgl_cat" &&
  jq -e '.recommendations == [] and (.single | length == 1)' <<<"$sgl_cat_json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "recommend --category bugfix keeps only the single entry"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "recommend --category bugfix keeps only the single entry"
  sed 's/^/    /' <<<"$sgl_cat" | head -10
  sed 's/^/    /' <<<"$sgl_cat_json" | head -10
  FAIL=$((FAIL + 1))
fi

# A report with nothing but singles still prints them, and never claims that no
# category has enough runs.
cat >"$sgl_repo/only.json" <<'JSON'
{"single": [{"category": "bugfix", "model": "vibe:a", "runs": 6, "pass_rate": 100}]}
JSON
sgl_only="$(cd "$sgl_repo" && HANDOFF_RECOMMEND_FROM="$sgl_repo/only.json" \
  "$HANDOFF" recommend 2>&1)"
if grep -qxF 'bugfix  only vibe:a measured (6 runs), no comparison yet' <<<"$sgl_only" &&
  ! grep -qF 'no category has enough runs yet' <<<"$sgl_only" &&
  grep -qxF 'A pick is a suggestion; nothing is routed until you run the command.' <<<"$sgl_only"; then
  printf 'ok   %s\n' "a single-only report prints its line instead of no category"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "a single-only report prints its line instead of no category"
  sed 's/^/    /' <<<"$sgl_only" | head -10
  FAIL=$((FAIL + 1))
fi

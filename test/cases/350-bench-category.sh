# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: a sweep records the kind of work it measured --------------------
# Comparing sweeps only makes sense within one kind of work, so a sweep stores
# the kind it ran: the brief's optional `Category:` line, trimmed and
# lower-cased. A brief with no such line is `general`, and so is a manifest
# written before the field existed.
cat_env() { # <repo> -> the environment lines for one category case
  printf '%s\n' "XDG_CONFIG_HOME=$1/.home/config" "XDG_CACHE_HOME=$1/.home/cache" \
    "XDG_STATE_HOME=$1/.home/state" "HANDOFF_QUOTA_MODE=local" \
    "PATH=$FAKE_BIN:/usr/bin:/bin"
}
cat_run() { # <repo> [VAR=value ...] <command...> — inside the case's own home
  local repo="$1"
  shift
  (cd "$repo" && env $(cat_env "$repo") "$@")
}

# `Category: UI` in the brief is stored as `ui`, and both the JSON and the
# rendered table say so.
cat_repo="$(new_repo)"
cat_brief="$(write_brief 'grep -qx done hello.txt' hello.txt 'Category: UI')"
set +e
cat_run "$cat_repo" FAKE_MODE=ok "$HANDOFF" benchmark --workers vibe "$cat_brief" \
  >"$cat_repo/out.txt" 2>&1
cat_rc=$?
set -e
cat_json="$(cat_run "$cat_repo" "$HANDOFF" benchmark show --json 2>/dev/null)"
cat_table="$(cat_run "$cat_repo" "$HANDOFF" benchmark show 2>/dev/null)"
if [[ "$cat_rc" -eq 0 ]] &&
  jq -e '.category == "ui"' <<<"$cat_json" >/dev/null 2>&1 &&
  grep -qxF '  category: ui' <<<"$cat_table"; then
  printf 'ok   %s\n' "benchmark stores a brief's Category line, lower-cased"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark stores a brief'"'"'s Category line, lower-cased: exit %s\n' "$cat_rc"
  printf '%s\n' "$cat_json" | jq -c '{category}' 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' <<<"$cat_table"
  FAIL=$((FAIL + 1))
fi

# No `Category:` line is `general`, never empty and never absent.
gen_repo="$(new_repo)"
gen_brief="$(write_brief 'grep -qx done hello.txt')"
set +e
cat_run "$gen_repo" FAKE_MODE=ok "$HANDOFF" benchmark --workers vibe "$gen_brief" \
  >"$gen_repo/out.txt" 2>&1
gen_rc=$?
set -e
gen_json="$(cat_run "$gen_repo" "$HANDOFF" benchmark show --json 2>/dev/null)"
gen_table="$(cat_run "$gen_repo" "$HANDOFF" benchmark show 2>/dev/null)"
if [[ "$gen_rc" -eq 0 ]] &&
  jq -e '.category == "general"' <<<"$gen_json" >/dev/null 2>&1 &&
  grep -qxF '  category: general' <<<"$gen_table"; then
  printf 'ok   %s\n' "benchmark falls back to general when the brief names no category"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark falls back to general when the brief names no category: exit %s\n' "$gen_rc"
  printf '%s\n' "$gen_json" | jq -c '{category}' 2>/dev/null | sed 's/^/    /'
  sed 's/^/    /' <<<"$gen_table"
  FAIL=$((FAIL + 1))
fi

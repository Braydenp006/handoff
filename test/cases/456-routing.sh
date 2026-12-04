# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

plan_json() { # <repo> <brief> [args...]
  local repo="$1" brief="$2"
  shift 2
  (cd "$repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" --dry-run --json "$@")
}

pass_case() { # <name>
  PASS=$((PASS + 1))
  printf 'ok   %s\n' "$1"
}

fail_case() { # <name> [plan]
  FAIL=$((FAIL + 1))
  printf 'FAIL %s\n' "$1"
  if [[ -n "${2:-}" ]]; then
    printf '%s\n' "$2" | jq . 2>/dev/null | sed 's/^/     /'
  fi
}

check_plan() { # <name> <jq filter> <plan json>
  if printf '%s' "$3" | jq -e "$2" >/dev/null 2>&1; then
    pass_case "$1"
  else
    fail_case "$1" "$3"
  fi
}

exits3() { # <repo> <key> <value>
  local repo="$1" rc
  shift
  (cd "$repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config set "$@" >/dev/null 2>&1)
  rc=$?
  [[ "$rc" -eq 3 ]]
}

repo="$(new_repo)"
ui_brief="$(write_brief "true" hello.txt "Category: ui")"
docs_brief="$(write_brief "true" hello.txt "Category: docs")"
name="routing picks the worker and model for a category"

(cd "$repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config set routing.ui vibe:m1 >/dev/null 2>&1)
plan="$(plan_json "$repo" "$ui_brief")"
check_plan "$name" \
  '.worker == "vibe" and .model == "m1" and .route == "vibe:m1" and .category == "ui"' \
  "$plan"

name="--worker overrides routing"
plan="$(plan_json "$repo" "$ui_brief" --worker agy)"
check_plan "$name" '.worker == "agy" and .route == null' "$plan"

name="another category is not routed"
plan="$(plan_json "$repo" "$docs_brief")"
check_plan "$name" '.worker == "agy" and .route == null' "$plan"

name="routing refuses a bad key or value, and an empty value removes it"
if exits3 "$repo" routing.UI x && exits3 "$repo" routing.ui "vibe:m1:x y"; then
  (cd "$repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config set routing.ui "" >/dev/null 2>&1)
  plan="$(plan_json "$repo" "$ui_brief")"
  check_plan "$name" '.route == null' "$plan"
else
  fail_case "$name"
fi

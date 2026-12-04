# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- dry run says whether a vibe run will be slim ---------------------------
# The plan is what a run is going to do, so it says slim the same way it says
# worker, model and effort: a field in the JSON plan, a word on the worker
# line of the prose plan, and only for vibe with workers.vibe.slim on.
dry_plan() { # <slim: true|false> <worker> [--json] -> what handoff prints
  local dir brief
  dir="$(new_repo)"
  if [[ "$1" == "true" ]]; then
    (cd "$dir" && "$HANDOFF" config set workers.vibe.slim true >/dev/null 2>&1)
  fi
  brief="$(write_brief "test -f hello.txt")"
  if [[ -n "${3:-}" ]]; then
    (cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" --worker "$2" --dry-run "$3" "$brief" 2>&1) || true
  else
    (cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" --worker "$2" --dry-run "$brief" 2>&1) || true
  fi
}

plan="$(dry_plan true vibe --json)"
if [[ "$(jq -r '.slim' <<<"$plan" 2>/dev/null)" == "true" ]]; then
  printf 'ok   %s\n' "the JSON plan of a slim vibe run says slim: true"
  PASS=$((PASS + 1))
else
  printf 'FAIL the JSON plan of a slim vibe run says slim: true\n'
  sed 's/^/    /' <<<"$plan"
  FAIL=$((FAIL + 1))
fi

plan="$(dry_plan true vibe)"
if grep -qF 'slim: on' <<<"$plan"; then
  printf 'ok   %s\n' "the prose plan of a slim vibe run says slim: on"
  PASS=$((PASS + 1))
else
  printf 'FAIL the prose plan of a slim vibe run says slim: on\n'
  sed 's/^/    /' <<<"$plan"
  FAIL=$((FAIL + 1))
fi

plan="$(dry_plan true agy --json)"
if [[ "$(jq -r '.slim' <<<"$plan" 2>/dev/null)" == "false" ]]; then
  printf 'ok   %s\n' "the JSON plan of a slim setting with another worker says slim: false"
  PASS=$((PASS + 1))
else
  printf 'FAIL the JSON plan of a slim setting with another worker says slim: false\n'
  sed 's/^/    /' <<<"$plan"
  FAIL=$((FAIL + 1))
fi

plan="$(dry_plan true agy)"
if [[ -n "$plan" ]] && ! grep -qF 'slim:' <<<"$plan"; then
  printf 'ok   %s\n' "the prose plan of a slim setting with another worker says nothing about slim"
  PASS=$((PASS + 1))
else
  printf 'FAIL the prose plan of a slim setting with another worker says nothing about slim\n'
  sed 's/^/    /' <<<"$plan"
  FAIL=$((FAIL + 1))
fi

plan="$(dry_plan false vibe --json)"
if [[ "$(jq -r '.slim' <<<"$plan" 2>/dev/null)" == "false" ]]; then
  printf 'ok   %s\n' "the JSON plan of a vibe run without the key says slim: false"
  PASS=$((PASS + 1))
else
  printf 'FAIL the JSON plan of a vibe run without the key says slim: false\n'
  sed 's/^/    /' <<<"$plan"
  FAIL=$((FAIL + 1))
fi

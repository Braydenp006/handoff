# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- adapter contract: what the core calls, every shipped adapter defines ----
# The core sources one share/workers/<name>.sh and calls adapter_args and
# adapter_parse, taking the rest from lib/handoff/adapters.sh. An adapter that
# does not parse, or that forgets either function or its provider, is broken
# the moment it is chosen.
for name in agy claude codex copilot opencode vibe; do
  file="$ROOT/share/workers/$name.sh"
  run_dir="$(mktemp -d)"
  TMPDIRS+=("$run_dir")
  out="$run_dir/contract.txt"
  if (
    set +u
    bash -n "$file" || exit 1
    . "$ROOT/lib/handoff/adapters.sh" || exit 1
    . "$file" || exit 1
    declare -F adapter_args >/dev/null || exit 1
    declare -F adapter_parse >/dev/null || exit 1
    # declared, not necessarily set: opencode carries its provider in the model string
    declare -p adapter_provider >/dev/null 2>&1 || exit 1
    WORKER_CMD=fakecli MODEL="" EFFORT="" MAX_PRICE="" MAX_TURNS=1 \
      ROUND_MAX_TURNS=1 ROUND_TIMEOUT=60 SANDBOX=0 RUN_DIR="$run_dir" \
      SHARE_DIR="$ROOT/share"
    ARGS=()
    adapter_args "do the task" "" || exit 1
    # Leading NAME=value entries are environment for the CLI: the core runs
    # ARGS behind `env` (opencode passes its inline config that way).
    first=""
    for a in "${ARGS[@]}"; do
      [[ "$a" =~ ^[A-Z_][A-Z0-9_]*= ]] && continue
      first="$a"
      break
    done
    [[ "$first" == "fakecli" ]] || exit 1
  ) >"$out" 2>&1; then
    printf 'ok   %s\n' "adapter contract: $name"
    PASS=$((PASS + 1))
  else
    printf 'FAIL adapter contract: %s\n' "$name"
    sed 's/^/    /' "$out" 2>/dev/null
    FAIL=$((FAIL + 1))
  fi
done

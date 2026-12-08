# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- worker timeout 0: no wall-clock limit, the turn cap bounds the round -----
# timeouts.models.<model> gives one model a limit of its own; 0 turns the limit
# off, which for agy means not passing --print-timeout at all.

LAST_EXIT=0
LAST_ARGS=""

run_once() { # <dir> [extra flags...]: one full run, argv kept in $dir/.handoff/fake-args
  local dir="$1"
  shift
  local brief args
  brief="$(write_brief 'true')"
  args="$dir/.handoff/fake-args"
  set +e
  (cd "$dir" && FAKE_MODE=ok FAKE_ARGS_FILE="$args" PATH="$FAKE_BIN:$PATH" \
    "$HANDOFF" "$@" "$brief" >"$dir/out.txt" 2>&1)
  LAST_EXIT=$?
  set -e
  LAST_ARGS="$args"
}

name="a per-model timeout of 0 leaves no print timeout"
dir="$(new_repo)"
set_config "$dir" '.timeouts.models.fake = 0'
run_once "$dir"
if [[ "$LAST_EXIT" -eq 0 ]] && ! grep -qF -- '--print-timeout' "$LAST_ARGS"; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  sed 's/^/    /' "$dir/out.txt" 2>/dev/null
  sed 's/^/    argv: /' "$LAST_ARGS" 2>/dev/null
  printf '    exit: %s\n' "$LAST_EXIT"
  FAIL=$((FAIL + 1))
fi

name="without a per-model key the worker timeout applies"
dir="$(new_repo)"
run_once "$dir"
if grep -qF -- '--print-timeout 30s' "$LAST_ARGS"; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  sed 's/^/    /' "$dir/out.txt" 2>/dev/null
  sed 's/^/    argv: /' "$LAST_ARGS" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

name="a per-model timeout beats the worker timeout"
dir="$(new_repo)"
set_config "$dir" '.timeouts.models.fake = 45'
run_once "$dir"
if grep -qF -- '--print-timeout 45s' "$LAST_ARGS"; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  sed 's/^/    /' "$dir/out.txt" 2>/dev/null
  sed 's/^/    argv: /' "$LAST_ARGS" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

name="--timeout beats the per-model timeout"
dir="$(new_repo)"
set_config "$dir" '.timeouts.models.fake = 45'
run_once "$dir" --timeout 50
if grep -qF -- '--print-timeout 50s' "$LAST_ARGS"; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  sed 's/^/    /' "$dir/out.txt" 2>/dev/null
  sed 's/^/    argv: /' "$LAST_ARGS" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

name="config set writes a model's own timeout, and refuses an empty id"
dir="$(new_repo)"
set +e
(cd "$dir" && "$HANDOFF" config set timeouts.models.strata/qwen4.5-a3b 0 >"$dir/set.txt" 2>&1)
set -e
wrote=$(
  jq -e '.timeouts.models["strata/qwen4.5-a3b"] == 0' "$dir/.handoff.json" >/dev/null 2>&1 &&
    printf 'yes'
)
set +e
(cd "$dir" && "$HANDOFF" config set timeouts.models. 0 >"$dir/bad.txt" 2>&1)
bad=$?
set -e
if [[ "$wrote" == "yes" && "$bad" -eq 3 ]]; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  sed 's/^/    /' "$dir/set.txt" "$dir/bad.txt" 2>/dev/null
  printf '    wrote the key: %s, empty id exit: %s\n' "${wrote:-no}" "$bad"
  FAIL=$((FAIL + 1))
fi

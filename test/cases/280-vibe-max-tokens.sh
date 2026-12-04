# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- vibe max tokens: cap a run's total tokens, only when asked -------------
# workers.vibe.max_tokens passes --max-tokens N on every round, a resumed one
# included; without the key nothing is passed at all.
tokens_args() { # <max_tokens: number|""> -> the args file of a vibe run that resumes once
  local dir brief args
  dir="$(new_repo)"
  if [[ -n "$1" ]]; then
    (cd "$dir" && "$HANDOFF" config set workers.vibe.max_tokens "$1" >/dev/null 2>&1)
  fi
  brief="$(write_brief "test -f hello.txt")"
  args="$dir/.handoff/fake-args"
  (cd "$dir" && FAKE_MODE=cap-once FAKE_COUNT_FILE="$dir/.handoff/fake-count" \
    FAKE_ARGS_FILE="$args" PATH="$FAKE_BIN:$PATH" \
    "$HANDOFF" --worker vibe --continue-rounds 1 --continue-budget 120 "$brief" \
    >"$dir/out.txt" 2>&1) || true
  printf '%s\n' "$args"
}

args="$(tokens_args 500000)"
first="$(sed -n '1p' "$args" 2>/dev/null)"
second="$(sed -n '2p' "$args" 2>/dev/null)"
if [[ "$first" == *"--max-tokens 500000"* && "$second" == *"--max-tokens 500000"* ]]; then
  printf 'ok   %s\n' "vibe max_tokens caps every round, a resumed one included"
  PASS=$((PASS + 1))
else
  printf 'FAIL vibe max_tokens caps every round, a resumed one included\n'
  sed 's/^/    /' "$args" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

args="$(tokens_args '')"
if [[ -s "$args" ]] && ! grep -qF -- '--max-tokens' "$args"; then
  printf 'ok   %s\n' "vibe without max_tokens passes none"
  PASS=$((PASS + 1))
else
  printf 'FAIL vibe without max_tokens passes none\n'
  sed 's/^/    /' "$args" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

dir="$(new_repo)"
set +e
(cd "$dir" && "$HANDOFF" config set workers.vibe.max_tokens lots >"$dir/c.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] &&
  ! jq -e '.workers.vibe | has("max_tokens")' "$dir/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "config refuses a max_tokens that is not a number"
  PASS=$((PASS + 1))
else
  printf 'FAIL config refuses a max_tokens that is not a number: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/c.txt" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

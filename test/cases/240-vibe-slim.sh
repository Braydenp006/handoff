# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- vibe slim: fewer tools and a short prompt, only when asked -------------
# workers.vibe.slim passes four tools and the shipped prompt on a new session;
# a resumed round cannot change them (Vibe fixes them at the start, like the
# model), and without the key nothing is passed at all.
slim_args() { # <slim: true|false> -> the args file of a vibe run that resumes once
  local dir brief args
  dir="$(new_repo)"
  if [[ "$1" == "true" ]]; then
    (cd "$dir" && "$HANDOFF" config set workers.vibe.slim true >/dev/null 2>&1)
  fi
  brief="$(write_brief "test -f hello.txt")"
  args="$dir/.handoff/fake-args"
  (cd "$dir" && FAKE_MODE=cap-once FAKE_COUNT_FILE="$dir/.handoff/fake-count" \
    FAKE_ARGS_FILE="$args" PATH="$FAKE_BIN:$PATH" \
    "$HANDOFF" --worker vibe --continue-rounds 1 --continue-budget 120 "$brief" \
    >"$dir/out.txt" 2>&1) || true
  printf '%s\n' "$args"
}

args="$(slim_args true)"
first="$(sed -n '1p' "$args" 2>/dev/null)"
second="$(sed -n '2p' "$args" 2>/dev/null)"
if [[ "$first" == *"--enabled-tools read_file --enabled-tools write_file --enabled-tools edit --enabled-tools bash"* ]] &&
  [[ "$first" == *"--system-prompt-file $ROOT/share/workers/vibe-system.md"* ]] &&
  [[ -f "$ROOT/share/workers/vibe-system.md" ]] &&
  [[ "$second" == *"--resume"* && "$second" != *"--enabled-tools"* && "$second" != *"--system-prompt-file"* ]]; then
  printf 'ok   %s\n' "vibe slim passes four tools and the prompt, on a new session only"
  PASS=$((PASS + 1))
else
  printf 'FAIL vibe slim passes four tools and the prompt, on a new session only\n'
  sed 's/^/    /' "$args" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

args="$(slim_args false)"
if [[ -s "$args" ]] && ! grep -qE -- '--enabled-tools|--system-prompt-file' "$args"; then
  printf 'ok   %s\n' "vibe without slim passes neither"
  PASS=$((PASS + 1))
else
  printf 'FAIL vibe without slim passes neither\n'
  sed 's/^/    /' "$args" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

dir="$(new_repo)"
set +e
(cd "$dir" && "$HANDOFF" config set workers.vibe.slim maybe >"$dir/c.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF 'slim takes true or false' "$dir/c.txt" &&
  (cd "$dir" && "$HANDOFF" config set workers.vibe.slim true >/dev/null 2>&1) &&
  jq -e '.workers.vibe.slim == true' "$dir/.handoff.json" >/dev/null &&
  (cd "$dir" && "$HANDOFF" config set workers.vibe.slim false >/dev/null 2>&1) &&
  jq -e '.workers.vibe | has("slim") | not' "$dir/.handoff.json" >/dev/null; then
  printf 'ok   %s\n' "config writes workers.vibe.slim and refuses anything but true/false"
  PASS=$((PASS + 1))
else
  printf 'FAIL config writes workers.vibe.slim: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/c.txt"
  FAIL=$((FAIL + 1))
fi

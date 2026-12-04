# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- doctor: the slim advice and the numeric settings ----------------------
# doctor reads the merged config, so it can point out a project that runs vibe
# without slim, and a max_tokens that is not a whole number. It exits 1 as soon
# as any check fails, so its exit code says nothing about the checks we read.
doc_json() { # <repo> -> the doctor report
  local dir="$1"
  (cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor --json 2>/dev/null) || true
}

dir="$(new_repo)"
(cd "$dir" && "$HANDOFF" config set workers.vibe.slim true >/dev/null 2>&1)
out="$(doc_json "$dir")"
if printf '%s' "$out" | jq -e '[.checks[] | select(.name == "vibe slim") | .status] == ["ok"]' >/dev/null 2>&1; then
  printf 'ok   %s\n' "doctor says vibe slim is on"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor says vibe slim is on\n'
  printf '%s\n' "$out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

dir="$(new_repo)"
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config add-worker vibe >/dev/null 2>&1)
out="$(doc_json "$dir")"
if printf '%s' "$out" | jq -e '
  [.checks[] | select(.name == "vibe slim") | .status] == ["warn"] and
  ([.checks[] | select(.name == "vibe slim") | .detail] | join(" ")
    | contains("--user set workers.vibe.slim true"))' >/dev/null 2>&1; then
  printf 'ok   %s\n' "doctor recommends vibe slim when vibe is configured without it"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor recommends vibe slim when vibe is configured without it\n'
  printf '%s\n' "$out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

dir="$(new_repo)"
(cd "$dir" && "$HANDOFF" config set workers.vibe.max_tokens 500 >/dev/null 2>&1)
jq '.workers.vibe.max_tokens = "lots"' "$dir/.handoff.json" >"$dir/c.json" &&
  mv "$dir/c.json" "$dir/.handoff.json"
out="$(doc_json "$dir")"
if printf '%s' "$out" | jq -e '
  [.checks[] | select(.name == "numeric settings") | .status] == ["fail"]' >/dev/null 2>&1; then
  printf 'ok   %s\n' "doctor fails a max_tokens that is not a whole number"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor fails a max_tokens that is not a whole number\n'
  printf '%s\n' "$out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the History tab's review gate: v, the core's dry run, no spend ---
# A review is one real run per worker, so v only asks the core what it would
# do, and n must leave no reviewer behind. Only the fake worker is enabled.
if command -v script >/dev/null 2>&1; then
  review_repo="$(new_repo)"
  set_config "$review_repo" '.workers.claude = {"enabled": false}
    | .workers.codex = {"enabled": false}
    | .workers.copilot = {"enabled": false}
    | .workers.opencode = {"enabled": false}'
  # One ordinary run first, so History has a row to send for review.
  review_brief="$(write_brief 'test -f hello.txt')"
  (cd "$review_repo" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
    "$HANDOFF" "$review_brief" >"$review_repo/run.txt" 2>&1) || true
  out="$( (printf '3'; sleep 2; printf 'v'; sleep 3; printf 'nq') | \
    PATH="$FAKE_BIN:$PATH" TERM=xterm-256color timeout 60 \
    script -qec "cd '$review_repo' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  spent="$(find "$review_repo/.handoff/reviews" -maxdepth 2 -type d -name runs \
    2>/dev/null | head -1)"
  if grep -qF "handoff review handoff/" <<<"$out" &&
    grep -qF "cancelled" <<<"$out" && ! grep -q "Traceback" <<<"$out" &&
    [[ -z "$spent" ]]; then
    printf 'ok   %s\n' "tui history review plans a review and spends nothing on n"
    PASS=$((PASS + 1))
  else
    printf 'FAIL tui history review plans a review and spends nothing on n\n'
    printf '%s\n' "$out" | grep -v '^\s*$' | tail -30 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
else
  printf 'ok   %s\n' "tui history review gate (skipped: no script(1))"
  PASS=$((PASS + 1))
fi

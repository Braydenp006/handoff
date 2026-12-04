# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Shared interface: status and the TUI ------------------------------------
# The TUI must read this object and shell out for actions, so the contract it
# depends on is tested here rather than through a terminal.
dir="$(new_repo)"
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json >"$dir/status.json" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && jq -e '
  .version != null and .repo != null
  and .config.valid == true and (.config.default_worker | length > 0)
  and (.workers | length) >= 4
  and (.workers | all(has("name") and has("provider") and has("installed") and has("ready")))
  and .git.branch != null and (.git.worktrees | type) == "array"
  and (.diagnostics.passed | tonumber) > 0' "$dir/status.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "status json"
  PASS=$((PASS + 1))
else
  printf 'FAIL status json: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/status.json"
  FAIL=$((FAIL + 1))
fi

# A repo with no config still reports: this is what a user runs first.
dir="$(new_repo)"
rm -f "$dir/.handoff.json"
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json >"$dir/status.json" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && jq -e '
  .config.exists == false and .config.valid == false
  and (.workers | length) >= 4 and (.diagnostics.failed | tonumber) > 0' \
  "$dir/status.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "status without config"
  PASS=$((PASS + 1))
else
  printf 'FAIL status without config: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/status.json"
  FAIL=$((FAIL + 1))
fi

# After one run, status carries the usage digest the Usage and History views need.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
(cd "$dir" && FAKE_MODE=ok FAKE_COST=0.25 FAKE_MODEL_USED=glm-5-3 PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" --worker vibe --model glm-5 "$brief" >/dev/null 2>&1)
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json >"$dir/status.json" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && jq -e '
  .usage.totals.runs == 1 and .usage.totals.passed == 1
  and (.usage.groups | length) == 1
  and .usage.groups[0].cost == 0.25 and .usage.groups[0].cost_known == true
  and (.usage.recent | length) == 1' "$dir/status.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "status carries usage"
  PASS=$((PASS + 1))
else
  printf 'FAIL status carries usage: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/status.json"
  FAIL=$((FAIL + 1))
fi

# report --json and the prose table must agree, or the TUI would show different
# numbers than the CLI for the same log.
prose="$(cd "$dir" && "$ROOT/bin/handoff-report" 2>&1 | sed -n 's/^\([0-9][0-9]*\) run(s).*/\1/p')"
json="$(cd "$dir" && "$ROOT/bin/handoff-report" --json | jq -r '.totals.runs')"
if [[ -n "$prose" && "$prose" == "$json" ]]; then
  printf 'ok   %s\n' "report json agrees with table"
  PASS=$((PASS + 1))
else
  printf 'FAIL report json agrees with table: table=%s json=%s\n' "$prose" "$json"
  FAIL=$((FAIL + 1))
fi

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

run_case "success" ok "test -f hello.txt" "hello.txt" 0 "accept: PASS" "HANDOFF: OK"
run_case "acceptance fails" ok "test -f missing" "hello.txt" 1 "accept: FAIL" "HANDOFF: FAILED 1 acceptance"
run_case "forbidden touch" forbidden "true" "hello.txt" 4 "FORBIDDEN paths touched" "HANDOFF: FAILED 4 forbidden"
run_case "forbidden scope" ok "true" "secret/" 3 "forbidden by .handoff.json" "HANDOFF: FAILED 3 forbidden-scope"
run_case "no changes" noop "true" "hello.txt" 0 "no changes in the working tree" "HANDOFF: OK"
run_case "worker fails" fail "true" "hello.txt" 2 "produced no JSON" "HANDOFF: FAILED 2 worker"
run_case "report vs diff" mismatch "true" "hello.txt" 0 "did not change" "did not report" "HANDOFF: OK"

# refuse_if_exists: a path in the config stops the run before it starts.
dir="$(new_repo)"
mkdir -p "$dir/vault"
set_config "$dir" '.refuse_if_exists = ["vault"]'
brief="$(write_brief "true")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -q "vault exists in this repo" "$dir/out.txt"; then
  printf 'ok   %s\n' "refuse_if_exists"
  PASS=$((PASS + 1))
else
  printf 'FAIL refuse_if_exists: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# Preflight refuses a brief whose Requires: command is not installed, before
# the branch or any worker is created.
dir="$(new_repo)"
brief="$(write_brief "true" "hello.txt" "Requires: no-such-handoff-command")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
branch="$(git -C "$dir" branch --show-current)"
if [[ "$rc" -eq 3 ]] && grep -q "requires missing command" "$dir/out.txt" &&
  grep -q "HANDOFF: FAILED 3 requires" "$dir/out.txt" && [[ "$branch" != handoff/* ]]; then
  printf 'ok   %s\n' "missing requires"
  PASS=$((PASS + 1))
else
  printf 'FAIL missing requires: exit %s, branch %s\n' "$rc" "$branch"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# A wide Read only list is a warning, not a refusal: the run still happens.
dir="$(new_repo)"
brief="$(write_brief "true" "hello.txt" "" "a b c d e f g h i j k l m n")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && grep -q "preflight: Read only: names 14 entries" "$dir/out.txt" &&
  grep -q "HANDOFF: OK" "$dir/out.txt"; then
  printf 'ok   %s\n' "preflight lint"
  PASS=$((PASS + 1))
else
  printf 'FAIL preflight lint: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# --json prints exactly one object and still writes the prose report.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --json "$brief" >"$dir/out.json" 2>"$dir/err.txt")
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && jq -e '.verdict == "OK" and .exit_code == 0 and .reason == "ok"
  and .acceptance.result == "PASS" and (.changed | index("hello.txt"))
  and .tokens.input == 10 and .files_changed == 1 and .duration_s == 1' "$dir/out.json" >/dev/null 2>&1 &&
  grep -q "HANDOFF: OK" "$dir"/.handoff/runs/*/last-report.md; then
  printf 'ok   %s\n' "json verdict"
  PASS=$((PASS + 1))
else
  printf 'FAIL json verdict: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# An early setup failure is still one JSON object for scripts.
dir="$(new_repo)"
brief="$(write_brief "true" "hello.txt" "Requires: no-such-handoff-command")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --json "$brief" >"$dir/out.json" 2>"$dir/err.txt")
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && jq -e '.verdict == "FAILED" and .exit_code == 3 and .reason == "requires"' "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "json early failure"
  PASS=$((PASS + 1))
else
  printf 'FAIL json early failure: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# --dry-run prints the resolved plan and never creates a branch.
dir="$(new_repo)"
brief="$(write_brief "true")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --dry-run "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
branch="$(git -C "$dir" branch --show-current)"
if [[ "$rc" -eq 0 ]] && grep -q "config:" "$dir/out.txt" && [[ "$branch" != handoff/* ]]; then
  printf 'ok   %s\n' "dry-run"
  PASS=$((PASS + 1))
else
  printf 'FAIL dry-run: exit %s, branch %s\n' "$rc" "$branch"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# A worker that edits the shared harness is treated like a forbidden path.
share="$(mktemp -d)"
TMPDIRS+=("$share")
cp -R "$ROOT/share/." "$share/"
dir="$(new_repo)"
brief="$(write_brief "true")"
set +e
(cd "$dir" && FAKE_MODE=harness FAKE_SHARE="$share" HANDOFF_SHARE_DIR="$share" PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 4 ]] && grep -q "shared handoff harness changed" "$dir/out.txt"; then
  printf 'ok   %s\n' "shared harness tampering"
  PASS=$((PASS + 1))
else
  printf 'FAIL shared harness tampering: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

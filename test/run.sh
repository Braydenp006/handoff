#!/usr/bin/env bash
# Smoke tests for bin/handoff. Each case gets a fresh git repo and a fake `agy`
# on PATH, so nothing is spent and no real worker runs.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HANDOFF="$ROOT/bin/handoff"
FAKE_BIN="$ROOT/test/fake-bin"
TMPDIRS=()
PASS=0
FAIL=0

cleanup() {
  local d
  for d in "${TMPDIRS[@]}"; do rm -rf "$d"; done
}
trap cleanup EXIT

new_repo() {
  local dir
  dir="$(mktemp -d)"
  TMPDIRS+=("$dir")
  git -C "$dir" init -q
  git -C "$dir" config user.email test@example.com
  git -C "$dir" config user.name Test
  printf 'hello\n' >"$dir/hello.txt"
  printf '.handoff/\n' >"$dir/.gitignore"
  cat >"$dir/.handoff.json" <<'JSON'
{
  "forbidden": ["secret/"],
  "refuse_if_exists": [],
  "branch_prefix": "handoff/",
  "default_worker": "agy",
  "workers": { "agy": { "model": "fake" } },
  "timeouts": { "worker": 30, "accept": 30 },
  "warnings": { "files": 25, "cache_read_tokens": 1000000 }
}
JSON
  git -C "$dir" add .
  git -C "$dir" commit -qm init
  printf '%s\n' "$dir"
}

set_config() {
  local dir="$1" filter="$2"
  jq "$filter" "$dir/.handoff.json" >"$dir/.handoff.json.tmp"
  mv "$dir/.handoff.json.tmp" "$dir/.handoff.json"
  git -C "$dir" add .handoff.json
  git -C "$dir" commit -qm config
}

write_brief() {
  local accept="$1" scope="${2:-hello.txt}" extra="${3:-}" read="${4:-hello.txt}"
  local brief
  brief="$(mktemp)"
  TMPDIRS+=("$brief")
  cat >"$brief" <<EOF
# Task: test case
Scope: $scope
Read only: $read
Do not touch: nothing else
Acceptance: \`$accept\`
Report: files changed, tests run, uncertainties. Do not commit.
$extra
EOF
  printf '%s\n' "$brief"
}

run_case() {
  local name="$1" mode="$2" accept="$3" scope="$4" expect="$5"
  shift 5
  local dir brief rc pattern
  dir="$(new_repo)"
  brief="$(write_brief "$accept" "$scope")"
  set +e
  (cd "$dir" && FAKE_MODE="$mode" PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
  rc=$?
  set -e
  if [[ "$rc" -ne "$expect" ]]; then
    printf 'FAIL %s: exit %s, expected %s\n' "$name" "$rc" "$expect"
    sed 's/^/    /' "$dir/out.txt"
    FAIL=$((FAIL + 1))
    return
  fi
  for pattern in "$@"; do
    if ! grep -qE -- "$pattern" "$dir/out.txt"; then
      printf 'FAIL %s: output missing %s\n' "$name" "$pattern"
      sed 's/^/    /' "$dir/out.txt"
      FAIL=$((FAIL + 1))
      return
    fi
  done
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
}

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
  and .tokens.input == 10 and .files_changed == 1' "$dir/out.json" >/dev/null 2>&1 &&
  grep -q "HANDOFF: OK" "$dir/.handoff/last-report.md"; then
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

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]

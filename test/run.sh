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
  printf 'hello\n' > "$dir/hello.txt"
  printf '.handoff/\n' > "$dir/.gitignore"
  cat > "$dir/.handoff.json" <<'JSON'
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
  jq "$filter" "$dir/.handoff.json" > "$dir/.handoff.json.tmp"
  mv "$dir/.handoff.json.tmp" "$dir/.handoff.json"
  git -C "$dir" add .handoff.json
  git -C "$dir" commit -qm config
}

write_brief() {
  local accept="$1" scope="${2:-hello.txt}"
  local brief
  brief="$(mktemp)"
  TMPDIRS+=("$brief")
  cat > "$brief" <<EOF
# Task: test case
Scope: $scope
Read only: hello.txt
Do not touch: nothing else
Acceptance: \`$accept\`
Report: files changed, tests run, uncertainties. Do not commit.
EOF
  printf '%s\n' "$brief"
}

run_case() {
  local name="$1" mode="$2" accept="$3" scope="$4" expect="$5" pattern="${6:-}"
  local dir brief rc
  dir="$(new_repo)"
  brief="$(write_brief "$accept" "$scope")"
  set +e
  ( cd "$dir" && FAKE_MODE="$mode" PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" > "$dir/out.txt" 2>&1 )
  rc=$?
  set -e
  if [[ "$rc" -ne "$expect" ]]; then
    printf 'FAIL %s: exit %s, expected %s\n' "$name" "$rc" "$expect"
    sed 's/^/    /' "$dir/out.txt"
    FAIL=$((FAIL + 1))
    return
  fi
  if [[ -n "$pattern" ]] && ! grep -q -- "$pattern" "$dir/out.txt"; then
    printf 'FAIL %s: output missing %s\n' "$name" "$pattern"
    sed 's/^/    /' "$dir/out.txt"
    FAIL=$((FAIL + 1))
    return
  fi
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
}

run_case "success"            ok        "test -f hello.txt" "hello.txt" 0 "accept: PASS"
run_case "acceptance fails"   ok        "test -f missing"   "hello.txt" 1 "accept: FAIL"
run_case "forbidden touch"    forbidden "true"              "hello.txt" 4 "FORBIDDEN paths touched"
run_case "forbidden scope"    ok        "true"              "secret/"   3 "forbidden by .handoff.json"
run_case "no changes"         noop      "true"              "hello.txt" 0 "no changes in the working tree"
run_case "worker fails"       fail      "true"              "hello.txt" 2 "produced no JSON"

# refuse_if_exists: a path in the config stops the run before it starts.
dir="$(new_repo)"
mkdir -p "$dir/vault"
set_config "$dir" '.refuse_if_exists = ["vault"]'
brief="$(write_brief "true")"
set +e
( cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" > "$dir/out.txt" 2>&1 )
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

# --dry-run prints the resolved plan and never creates a branch.
dir="$(new_repo)"
brief="$(write_brief "true")"
set +e
( cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --dry-run "$brief" > "$dir/out.txt" 2>&1 )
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
( cd "$dir" && FAKE_MODE=harness FAKE_SHARE="$share" HANDOFF_SHARE_DIR="$share" PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" > "$dir/out.txt" 2>&1 )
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

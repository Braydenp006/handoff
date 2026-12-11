# shellcheck shell=bash
# Setup and helpers every test case file uses. Sourced by test/run.sh.


# A handoff worker runs with GIT_CONFIG_* pointing core.hooksPath at the hooks
# that refuse every commit; the throwaway repos below must not inherit that.
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HANDOFF="$ROOT/bin/handoff"
FAKE_BIN="$ROOT/test/fake-bin"
TMPDIRS=()
PASS=0
FAIL=0

# A machine-wide setting would leak into the suite (and the suite would reach the
# network), so every case runs with its own config, cache and quota mode.
TEST_HOME="$(mktemp -d)"
TMPDIRS+=("$TEST_HOME")
export XDG_CONFIG_HOME="$TEST_HOME/config"
export XDG_CACHE_HOME="$TEST_HOME/cache"
export XDG_STATE_HOME="$TEST_HOME/state"
export HANDOFF_QUOTA_MODE=local
# The fake workers keep their counters under $TEST_HOME, which the sandbox would
# hide; 485-sandbox.sh turns it on where it is tested.
export HANDOFF_SANDBOX=off
unset HANDOFF_SANDBOX_WRITABLE
# Some cases run from this checkout, whose origin may not be the account this
# machine is signed in as; 520-unowned-config.sh tests the ownership check.
export HANDOFF_REPO_CONFIG=trust
unset HANDOFF_QUOTA_TTL

# Lines of stdin wider than $1 columns, each as "<width>: <line>"; nothing when
# every line fits. Characters are counted, not bytes, so a box-drawing rule is one
# column whatever awk this machine has (mawk counts bytes).
over_width() {
  python3 -I -c '
import sys
w = int(sys.argv[1])
for line in sys.stdin.buffer.read().decode("utf-8", "replace").split("\n"):
    if len(line) > w:
        print(f"{len(line)}: {line}")' "$1"
}

# The widest line of stdin, in characters.
max_width() {
  python3 -I -c '
import sys
print(max([len(l) for l in sys.stdin.buffer.read().decode("utf-8", "replace").split("\n")] + [0]))'
}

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
  "workers": { "agy": { "default": "fake" } },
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

# Four usage rows: two claude, two delegated, one of each on each side of
# 2026-12-02. The token-tally and overview cases both read it.
savings_repo() {
  local dir
  dir="$(new_repo)"
  mkdir -p "$dir/.handoff"
  cat >"$dir/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,agy_status,worker_status,duration_s,input_tokens,output_tokens,thinking_tokens,total_tokens,files_changed,acceptance,cache_read_tokens,steps,rounds
2026-12-01T10:00:00Z,handoff/a,claude:sonnet,SUCCESS,done,100,1000,100,0,2000,3,PASS,500,10,1
2026-12-01T11:00:00Z,handoff/b,vibe:m1,SUCCESS,done,200,2000,200,0,4000,2,PASS,1000,20,2
2026-12-02T10:00:00Z,handoff/c,claude:opus,SUCCESS,done,50,500,50,0,1000,1,PASS,0,,1
2026-12-02T11:00:00Z,handoff/d,agy:m2,SUCCESS,done,70,700,70,0,3000,2,PASS,0,,1
CSV
  printf '%s\n' "$dir"
}

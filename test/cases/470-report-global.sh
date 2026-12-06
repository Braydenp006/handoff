# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: --global merges the machine ledger ------------------------------
# A run inside a repo reports that repo. With --global the report walks
# spend.csv, keeps every repo that has usage.csv, and skips suites: those teach
# models, so they are neither savings nor recent history.
a="$(savings_repo)"
cat >"$a/.handoff/marks.csv" <<'CSV'
timestamp,branch,verdict,note
2026-12-03T00:00:00Z,handoff/b,clean,ok
CSV

b="$(new_repo)"
mkdir -p "$b/.handoff"
cat >"$b/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,acceptance,total_tokens
2026-12-04T00:00:00Z,handoff/b,vibe:m3,PASS,5000
CSV

s="$XDG_STATE_HOME/handoff/suites/s1/x"
mkdir -p "$s/.handoff"
cat >"$s/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,acceptance,total_tokens
2026-12-04T01:00:00Z,handoff/z,vibe:m4,PASS,9000
CSV

{
  printf 'timestamp,repo,worker,provider,model,cost_usd,runs,status\n'
  printf '2026-12-04T00:00:00Z,%s,vibe,mistral,m,0,1,PASS\n' "$a"
  printf '2026-12-04T00:00:00Z,%s,vibe,mistral,m,0,1,PASS\n' "$b"
  printf '2026-12-04T00:00:00Z,%s,vibe,mistral,m,0,1,PASS\n' "$s"
} >"$XDG_STATE_HOME/handoff/spend.csv"

# No git repo here: --global must not need one.
set +e
out="$(cd "$TEST_HOME" && "$ROOT/bin/handoff-report" --global --json 2>&1)"
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.scope == "global" and .repos == 2 and .totals.runs == 6' \
    <<<"$out" >/dev/null 2>&1; then
  printf 'ok   %s\n' "--global merges every repo in the ledger"
  PASS=$((PASS + 1))
else
  printf 'FAIL --global merges every repo in the ledger: exit %s\n' "$rc"
  sed 's/^/    /' <<<"$out" | head -n 20
  FAIL=$((FAIL + 1))
fi

# A mark joins the group whose repo and branch it names, so repo A's clean mark
# lands on vibe:m1 and leaves vibe:m3 alone.
if jq -e '([.groups[] | select(.model == "vibe:m1") | .marks.clean] == [1])
          and ([.groups[] | select(.model == "vibe:m3") | .marks.clean] == [0])' \
  <<<"$out" >/dev/null 2>&1; then
  printf 'ok   %s\n' "--global joins marks by repo and branch"
  PASS=$((PASS + 1))
else
  printf 'FAIL --global joins marks by repo and branch\n'
  jq -c '[.groups[] | {model, marks}]' <<<"$out" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The suite row is left out, every recent row names its repo, and a row written
# without a category reads as general.
if jq -e '([.recent[] | select(.model == "vibe:m4")] | length == 0)
          and ([.recent[] | select(.repo == "")] | length == 0)
          and ([.recent[] | select(.model == "vibe:m3") | .category] == ["general"])' \
  <<<"$out" >/dev/null 2>&1; then
  printf 'ok   %s\n' "--global keeps suites out of recent runs"
  PASS=$((PASS + 1))
else
  printf 'FAIL --global keeps suites out of recent runs\n'
  jq -c '.recent' <<<"$out" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if jq -e '.savings.tokens.delegated == 12000' <<<"$out" >/dev/null 2>&1; then
  printf 'ok   %s\n' "--global keeps suites out of the savings tally"
  PASS=$((PASS + 1))
else
  printf 'FAIL --global keeps suites out of the savings tally\n'
  jq -c '.savings.tokens' <<<"$out" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The same repo without --global reports only itself, marks and all.
set +e
one="$(cd "$a" && "$ROOT/bin/handoff-report" --json 2>&1)"
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.scope == "repo" and .repos == 1 and .totals.runs == 4' \
    <<<"$one" >/dev/null 2>&1; then
  printf 'ok   %s\n' "one repo still reports only itself"
  PASS=$((PASS + 1))
else
  printf 'FAIL one repo still reports only itself: exit %s\n' "$rc"
  sed 's/^/    /' <<<"$one" | head -n 20
  FAIL=$((FAIL + 1))
fi

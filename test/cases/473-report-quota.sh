# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- a run stopped by the quota is not a fail -------------------------------
# A row whose stop column is quota_limit never ran the task: it is neither a
# pass nor a fail. It counts apart, in totals.quota, and History says QUOTA.
r="$(new_repo)"
mkdir -p "$r/.handoff"
cat >"$r/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,acceptance,total_tokens,category,stop
2026-12-04T00:00:00Z,handoff/a,vibe:m1,PASS,100,bugfix,passed
2026-12-04T01:00:00Z,handoff/b,vibe:m1,SKIPPED (worker failed or not done),0,bugfix,quota_limit
2026-12-04T02:00:00Z,handoff/c,vibe:m1,FAIL (exit 1),50,bugfix,failed_check
CSV

set +e
out="$(cd "$r" && "$ROOT/bin/handoff-report" --json 2>&1)"
rc=$?
set -e

if [[ "$rc" -eq 0 ]] &&
  jq -e '(.groups[] | select(.model == "vibe:m1")
          | .runs == 2 and .passed == 1 and .pass_rate == 50
            and .stops.quota_limit == 1)' \
    <<<"$out" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a quota run is no pass and no fail in the group"
  PASS=$((PASS + 1))
else
  printf 'FAIL a quota run is no pass and no fail in the group: exit %s\n' "$rc"
  jq -c '.groups' <<<"$out" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if jq -e '.totals.runs == 2 and .totals.failed == 1 and .totals.quota == 1' \
  <<<"$out" >/dev/null 2>&1; then
  printf 'ok   %s\n' "the totals count the quota apart"
  PASS=$((PASS + 1))
else
  printf 'FAIL the totals count the quota apart\n'
  jq -c '.totals' <<<"$out" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if jq -e '([.categories[] | select(.category == "bugfix" and .model == "vibe:m1")
          | .runs] == [2])' <<<"$out" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a quota run is left out of the categories"
  PASS=$((PASS + 1))
else
  printf 'FAIL a quota run is left out of the categories\n'
  jq -c '.categories' <<<"$out" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if jq -e '(.recent | length == 3)
          and ([.recent[] | select(.branch == "handoff/b") | .stop]
               == ["quota_limit"])' <<<"$out" >/dev/null 2>&1; then
  printf 'ok   %s\n' "recent keeps the quota run and names its stop"
  PASS=$((PASS + 1))
else
  printf 'FAIL recent keeps the quota run and names its stop\n'
  jq -c '.recent' <<<"$out" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# History reads the stop column: a quota row says QUOTA, in the warn mark, and
# never FAIL.
quota_lines() {
  LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.style import plain
from tui.views import view_history

doc = {"repo": "/r", "usage": {"recent": [{"branch": "handoff/b", "model": "vibe:m1",
                                          "acceptance": "SKIPPED",
                                          "stop": "quota_limit"}]}}
for line in view_history(doc, {}, 120):
    print(plain(line))
PYEOF
}

hist_out="$(quota_lines 2>&1)"
if grep -qF 'QUOTA' <<<"$hist_out" && ! grep -qF 'FAIL' <<<"$hist_out"; then
  printf 'ok   %s\n' "history says QUOTA for a run the quota stopped"
  PASS=$((PASS + 1))
else
  printf 'FAIL history says QUOTA for a run the quota stopped\n'
  sed 's/^/    /' <<<"$hist_out"
  FAIL=$((FAIL + 1))
fi

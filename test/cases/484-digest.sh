# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: handoff digest says what happened here --------------------------
# One repo with three runs, one of them marked, three real branches (two merged,
# one with a commit main lacks), one brief that already ran, one that never did
# and one too old to count. Nothing here calls a provider: every file is written
# by hand, which is also what the digest reads.
digest_repo="$(new_repo)"
mkdir -p "$digest_repo/.handoff/runs/handoff_x"
cat >"$digest_repo/.handoff/usage.csv" <<'CSV'
timestamp,branch,acceptance,stop,steps,total_tokens
2026-01-01T09:00:00Z,handoff/a,PASS 3/3,acceptance,12,1000
2026-01-02T09:00:00Z,handoff/b,FAIL 1/3,acceptance,9,900
2026-01-03T09:00:00Z,handoff/c,PASS 2/3,quota_limit,4,400
CSV
printf 'timestamp,branch,verdict,note\n2026-01-03T10:00:00Z,handoff/a,clean,\n' \
  >"$digest_repo/.handoff/marks.csv"
printf 'x\n' >"$digest_repo/.handoff/x.md"
printf 'y\n' >"$digest_repo/.handoff/y.md"
printf 'old\n' >"$digest_repo/.handoff/old.md"
touch -d 2025-12-01 "$digest_repo/.handoff/old.md"
printf '%s/.handoff/x.md\n' "$digest_repo" \
  >"$digest_repo/.handoff/runs/handoff_x/brief.path"
mkdir -p "$digest_repo/.handoff/runs/handoff_c"
printf '# Task: Do the c thing\n' >"$digest_repo/.handoff/c.md"
printf '%s/.handoff/c.md\n' "$digest_repo" \
  >"$digest_repo/.handoff/runs/handoff_c/brief.path"

# Real branches: a and b sit on HEAD, so they are merged; c carries a commit
# main does not have, so it is open work. The side checkout returns first.
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0
digest_base="$(git -C "$digest_repo" branch --show-current)"
git -C "$digest_repo" branch handoff/a
git -C "$digest_repo" branch handoff/b
git -C "$digest_repo" checkout -q -b handoff/c
git -C "$digest_repo" commit -q --allow-empty -m 'c work'
git -C "$digest_repo" checkout -q "$digest_base"

digest_out="$(cd "$digest_repo" && "$HANDOFF" digest 2>&1)"
digest_open="$(grep -E '^open ' <<<"$digest_out")"
digest_recent="$(grep -E '^recent ' <<<"$digest_out")"
digest_briefs="$(grep -E '^briefs ' <<<"$digest_out")"
if [[ "$(head -n 1 <<<"$digest_out")" == digest* ]] &&
  grep -qF 'as of ' <<<"$(head -n 1 <<<"$digest_out")" &&
  grep -qE '^open +c ' <<<"$digest_open" &&
  ! grep -qE '^open +a ' <<<"$digest_open" &&
  ! grep -qE '^open +b ' <<<"$digest_open" &&
  grep -qE '^merged +1 unmarked \(merged or deleted; 1 FAIL\): b' <<<"$digest_out" &&
  grep -qF 'recent  3 runs, 1 PASS 1 FAIL 1 QUOTA' <<<"$digest_out" &&
  grep -qF 'heaviest a 12 steps 1k tok' <<<"$digest_out" &&
  grep -qE '^recent .*  c  QUOTA' <<<"$digest_recent" &&
  grep -qE '^recent .*  b  FAIL' <<<"$digest_recent" &&
  ! grep -qE '^recent .*  a  ' <<<"$digest_recent" &&
  grep -qF 'not run yet: y.md' <<<"$digest_briefs" &&
  ! grep -qF 'x.md' <<<"$digest_briefs" &&
  ! grep -qF 'old.md' <<<"$digest_briefs" &&
  grep -qE '^left +Do the c thing \(c, QUOTA, 2026-01-03\)$' <<<"$digest_out"; then
  printf 'ok   %s\n' "digest sums up this repo: running, open, recent and never-run briefs"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "digest sums up this repo: running, open, recent and never-run briefs"
  sed 's/^/    /' <<<"$digest_out" | head -20
  FAIL=$((FAIL + 1))
fi

# A run whose branch kept no brief.path still says where we left off: the
# branch name stands in for the title.
no_brief_repo="$(new_repo)"
mkdir -p "$no_brief_repo/.handoff"
cat >"$no_brief_repo/.handoff/usage.csv" <<'CSV'
timestamp,branch,acceptance,stop,steps,total_tokens
2026-01-04T09:00:00Z,handoff/d,PASS 3/3,acceptance,5,500
CSV
no_brief_out="$(cd "$no_brief_repo" && "$HANDOFF" digest 2>&1)"
if grep -qE '^left    d \(' <<<"$no_brief_out"; then
  printf 'ok   %s\n' "a run without a brief.path names the branch where we left off"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "a run without a brief.path names the branch where we left off"
  sed 's/^/    /' <<<"$no_brief_out" | head -10
  FAIL=$((FAIL + 1))
fi

# A repo with no usage.csv has no history yet, and says so in one line.
no_run_out="$(cd "$(new_repo)" && "$HANDOFF" digest 2>&1)"
if grep -qxF 'no runs yet' <<<"$no_run_out"; then
  printf 'ok   %s\n' "a repo with no runs says no runs yet"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "a repo with no runs says no runs yet"
  sed 's/^/    /' <<<"$no_run_out" | head -10
  FAIL=$((FAIL + 1))
fi

# SessionStart prints the digest after the hint, and session.hint off turns
# both off: the machine config below is the test's own.
digest_hook="$(dirname "$HANDOFF")/handoff-session-hint"
digest_cfg="$digest_repo/cfg-home"
hint_on="$(cd "$digest_repo" && XDG_CONFIG_HOME="$digest_cfg" "$digest_hook" 2>&1)"
(cd "$digest_repo" && XDG_CONFIG_HOME="$digest_cfg" \
  "$HANDOFF" config --user set session.hint false >/dev/null 2>&1) || true
hint_off="$(cd "$digest_repo" && XDG_CONFIG_HOME="$digest_cfg" "$digest_hook" 2>&1)"
if grep -qF 'handoff digest' <<<"$hint_on" &&
  grep -qE '^    digest ' <<<"$hint_on" &&
  [[ -z "$hint_off" ]]; then
  printf 'ok   %s\n' "the session hook prints the digest, and stays off with session.hint"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "the session hook prints the digest, and stays off with session.hint"
  sed 's/^/    on:  /' <<<"$hint_on" | head -20
  sed 's/^/    off: /' <<<"$hint_off" | head -10
  FAIL=$((FAIL + 1))
fi

# A graphify graph in the repo is announced with its age, and named by the core
# nodes of its report when there is one; without one, no line (or no names).
no_graph="$(cd "$digest_repo" && "$HANDOFF" digest 2>&1)"
mkdir -p "$digest_repo/graphify-out" && echo '{}' >"$digest_repo/graphify-out/graph.json"
with_graph="$(cd "$digest_repo" && "$HANDOFF" digest 2>&1)"
cat >"$digest_repo/graphify-out/GRAPH_REPORT.md" <<'MD'
# Graph report

## God Nodes
1. `A` - 45 edges
2. `B` - 12 edges
3. `C` - 3 edges

## Communities
1. `D` - 2 edges
MD
with_report="$(cd "$digest_repo" && "$HANDOFF" digest 2>&1)"
if ! grep -q '^graph ' <<<"$no_graph" &&
  grep -q '^graph   graphify-out/graph.json, 0d old' <<<"$with_graph" &&
  ! grep -q 'core:' <<<"$with_graph" &&
  grep -qF 'core: A, B, C: graphify query "<question>" before reading source' <<<"$with_report"; then
  printf 'ok   %s\n' "the digest announces a graphify graph, its age and its core nodes"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "the digest announces a graphify graph, its age and its core nodes"
  sed 's/^/    graph:  /' <<<"$with_graph" | head -10
  sed 's/^/    report: /' <<<"$with_report" | head -10
  FAIL=$((FAIL + 1))
fi

# Unmarked merged work that all passed says so plainly, with no verdict counts
# in the parenthesis. A QUOTA branch among them is counted, and named first.
pass_repo="$(new_repo)"
mkdir -p "$pass_repo/.handoff"
cat >"$pass_repo/.handoff/usage.csv" <<'CSV'
timestamp,branch,acceptance,stop,steps,total_tokens
2026-01-05T09:00:00Z,handoff/e,PASS 3/3,acceptance,3,300
CSV
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0
git -C "$pass_repo" branch handoff/e
pass_out="$(cd "$pass_repo" && "$HANDOFF" digest 2>&1)"
pass_merged="$(grep -E '^merged ' <<<"$pass_out")"
cat >>"$pass_repo/.handoff/usage.csv" <<'CSV'
2026-01-06T09:00:00Z,handoff/f,PASS 2/3,quota_limit,4,400
CSV
git -C "$pass_repo" branch handoff/f
quota_merged="$(cd "$pass_repo" && "$HANDOFF" digest 2>&1 | grep -E '^merged ')"
if grep -qE '^merged +1 unmarked \(merged or deleted\): e' <<<"$pass_merged" &&
  ! grep -q 'FAIL' <<<"$pass_merged" &&
  grep -qE '^merged +2 unmarked \(merged or deleted; 1 QUOTA\): f, e' <<<"$quota_merged"; then
  printf 'ok   %s\n' "the merged line names failing work first and stays plain when all passed"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "the merged line names failing work first and stays plain when all passed"
  sed 's/^/    pass:  /' <<<"$pass_merged" | head -5
  sed 's/^/    quota: /' <<<"$quota_merged" | head -5
  FAIL=$((FAIL + 1))
fi

# A run leaves its work uncommitted in a worktree, on a branch that is still an
# ancestor of HEAD: that work is open, not merged, while the worktree exists.
wt_repo="$(new_repo)"
mkdir -p "$wt_repo/.handoff/worktrees/handoff_w"
cat >"$wt_repo/.handoff/usage.csv" <<'CSV'
timestamp,branch,acceptance,stop,steps,total_tokens
2026-01-07T09:00:00Z,handoff/w,PASS 3/3,acceptance,5,500
CSV
git -C "$wt_repo" branch handoff/w
wt_out="$(cd "$wt_repo" && "$HANDOFF" digest 2>&1)"
rmdir "$wt_repo/.handoff/worktrees/handoff_w"
gone_out="$(cd "$wt_repo" && "$HANDOFF" digest 2>&1)"
if grep -qE '^open +w ' <<<"$wt_out" && ! grep -qE '^merged ' <<<"$wt_out" &&
  grep -qE '^merged +1 unmarked' <<<"$gone_out" && ! grep -qE '^open ' <<<"$gone_out"; then
  printf 'ok   %s\n' "a branch with a live worktree is open even when it sits inside HEAD"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "a branch with a live worktree is open even when it sits inside HEAD"
  sed 's/^/    wt:   /' <<<"$wt_out" | head -6
  sed 's/^/    gone: /' <<<"$gone_out" | head -6
  FAIL=$((FAIL + 1))
fi

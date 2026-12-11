#!/usr/bin/env bash
# What makes a benchmark fixture "hard", "harder", "deadly", "impossible",
# "deadliest" or "opus-killer", checked mechanically:
#   test/hard-bench-gate.sh <category>/<name>
# 1. `handoff benchmark validate` passes (the check fails before solution.patch
#    and passes after).
# 2. meta.json says difficulty "hard", "harder", "deadly", "impossible",
#    "deadliest" or "opus-killer", and the brief names its category.
# 3. The repo has 4+ files and solution.patch changes 2+ of them: one-file
#    fixes are what easy and medium already cover.
# 4. brief.md is a realistic brief: 30 lines at most, with Scope:, Where to look:
#    and Acceptance: lines, so token cost per fixture matches a real run.
# 5. naive.patch, the tempting fix, applies and the check STILL fails: the
#    visible tests alone cannot tell a worker it is done.
# 6. harder: solution.patch changes 3+ files and 60+ lines (several related
#    bugs, not one). deadly and every tier above it: 150+ lines (a new
#    algorithm or a rewrite, not a fix). Every tier above hard runs its check
#    under `timeout`, since a wrong answer can be an endless loop.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
id="${1:?usage: hard-bench-gate.sh <category>/<name>}"
f="$root/test/benchmarks/$id"
fail() { echo "hard-bench-gate: $id: $*" >&2; exit 1; }
[[ -d "$f" ]] || fail "no such fixture"
"$root/bin/handoff" benchmark validate "$id" >/dev/null 2>&1 || fail "benchmark validate fails"
tier="$(jq -r .difficulty "$f/meta.json")"
case "$tier" in
hard | harder | deadly | impossible | deadliest | opus-killer) ;;
*) fail 'meta.json difficulty is not "hard", "harder", "deadly", "impossible", "deadliest" or "opus-killer"' ;;
esac
grep -qiE "^Category: *${id%%/*}\b" "$f/brief.md" || fail "brief.md has no Category: ${id%%/*} line"
grep -q '{{BENCH}}/check.sh' "$f/brief.md" || fail "brief.md Acceptance must run {{BENCH}}/check.sh"
# A fixture's brief is what a real one looks like, so token use per fixture
# compares with the briefs actually sent: short, with the usual lines.
[[ "$(wc -l <"$f/brief.md")" -le 30 ]] || fail "brief.md is over 30 lines"
for want in 'Scope:' 'Where to look:' 'Acceptance:'; do
  grep -q "^$want" "$f/brief.md" || fail "brief.md has no '$want' line, as a real brief does"
done
[[ "$(find "$f/repo" -type f | wc -l)" -ge 4 ]] || fail "repo/ has fewer than 4 files"
[[ "$(grep -c '^diff --git' "$f/solution.patch")" -ge 2 ]] || fail "solution.patch changes fewer than 2 files"
changed_lines="$(grep -c '^[+-][^+-]' "$f/solution.patch")"
changed_files="$(grep -c '^diff --git' "$f/solution.patch")"
if [[ "$tier" == harder ]]; then
  [[ "$changed_files" -ge 3 ]] || fail "a harder solution.patch changes fewer than 3 files"
  [[ "$changed_lines" -ge 60 ]] || fail "a harder solution.patch changes fewer than 60 lines"
fi
if [[ "$tier" != hard && "$tier" != harder ]]; then
  [[ "$changed_lines" -ge 150 ]] || fail "a $tier solution.patch changes fewer than 150 lines"
fi
if [[ "$tier" != hard ]]; then
  grep -q 'timeout ' "$f/check.sh" || fail "a $tier check.sh must run under timeout"
fi
[[ -f "$f/naive.patch" ]] || fail "naive.patch is missing"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp -a "$f/repo/." "$work/"
(cd "$work" && git init -q . && git add -A &&
  git -c user.name=g -c user.email=g@g commit -qm base) >/dev/null 2>&1 || fail "fixture repo cannot be committed"
(cd "$work" && git apply "$f/naive.patch") >/dev/null 2>&1 || fail "naive.patch does not apply"
if (cd "$work" && bash "$f/check.sh") >/dev/null 2>&1; then fail "the naive fix passes the check, so the task is not $tier"; fi
echo "ok   $id"

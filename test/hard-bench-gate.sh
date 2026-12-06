#!/usr/bin/env bash
# What makes a benchmark fixture "hard", checked mechanically:
#   test/hard-bench-gate.sh <category>/<name>
# 1. `handoff benchmark validate` passes (the check fails before solution.patch
#    and passes after).
# 2. meta.json says difficulty "hard", and the brief names its category.
# 3. The repo has 4+ files and solution.patch changes 2+ of them: one-file
#    fixes are what easy and medium already cover.
# 4. brief.md is a realistic brief: 30 lines at most, with Scope:, Where to look:
#    and Acceptance: lines, so token cost per fixture matches a real run.
# 5. naive.patch, the tempting fix, applies and the check STILL fails: the
#    visible tests alone cannot tell a worker it is done.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
id="${1:?usage: hard-bench-gate.sh <category>/<name>}"
f="$root/test/benchmarks/$id"
fail() { echo "hard-bench-gate: $id: $*" >&2; exit 1; }
[[ -d "$f" ]] || fail "no such fixture"
"$root/bin/handoff" benchmark validate "$id" >/dev/null 2>&1 || fail "benchmark validate fails"
[[ "$(jq -r .difficulty "$f/meta.json")" == hard ]] || fail 'meta.json difficulty is not "hard"'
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
[[ -f "$f/naive.patch" ]] || fail "naive.patch is missing"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp -a "$f/repo/." "$work/"
(cd "$work" && git init -q . && git add -A &&
  git -c user.name=g -c user.email=g@g commit -qm base) >/dev/null 2>&1 || fail "fixture repo cannot be committed"
(cd "$work" && git apply "$f/naive.patch") >/dev/null 2>&1 || fail "naive.patch does not apply"
if (cd "$work" && bash "$f/check.sh") >/dev/null 2>&1; then fail "the naive fix passes the check, so the task is not hard"; fi
echo "ok   $id"

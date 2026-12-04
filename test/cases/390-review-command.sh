# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- handoff review sends a branch's diff out for findings ----------------

# A branch with one commit changing hello.txt, checked out back on the default
# branch: what `review feature` sees.
feature_repo() {
  local dir orig
  dir="$(new_repo)"
  orig="$(git -C "$dir" symbolic-ref --short HEAD)"
  git -C "$dir" checkout -qb feature
  printf 'feature\n' >"$dir/hello.txt"
  git -C "$dir" add hello.txt
  git -C "$dir" commit -qm feature
  git -C "$dir" checkout -q "$orig"
  printf '%s\n' "$dir"
}

run_review() {
  local dir="$1"
  shift
  set +e
  (cd "$dir" && FAKE_MODE=findings PATH="$FAKE_BIN:$PATH" \
    "$HANDOFF" review "$@" >"$dir/out.txt" 2>"$dir/err.txt")
  rc=$?
  set -e
}

# One worker reviews the diff and its findings land in the run's JSON.
dir="$(feature_repo)"
run_review "$dir" feature --workers agy
if [[ "$rc" -eq 0 ]] &&
  jq -e '.findings | length == 2' "$dir"/.handoff/reviews/*/runs/agy.json >/dev/null 2>&1; then
  printf 'ok   %s\n' "review runs a worker"
  PASS=$((PASS + 1))
else
  printf 'FAIL review runs a worker: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# --dry-run writes the brief, runs nothing, and reports what it would do.
dir="$(feature_repo)"
before="$(cd "$dir/.handoff/reviews" 2>/dev/null && ls -1 || true)"
run_review "$dir" feature --workers agy --dry-run
new_dir="$(cd "$dir/.handoff/reviews" && ls -1 | grep -vxF "$before" | head -1)"
if [[ "$rc" -eq 0 ]] && grep -qxF '```diff' "$dir/.handoff/reviews/$new_dir/brief.md" &&
  [[ ! -e "$dir/.handoff/reviews/$new_dir/runs" ]]; then
  printf 'ok   %s\n' "review --dry-run"
  PASS=$((PASS + 1))
else
  printf 'FAIL review --dry-run: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# A branch that does not exist is refused, not reviewed.
dir="$(feature_repo)"
run_review "$dir" nope --workers agy
if [[ "$rc" -eq 3 ]]; then
  printf 'ok   %s\n' "review refuses a missing branch"
  PASS=$((PASS + 1))
else
  printf 'FAIL review refuses a missing branch: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# A diff past the limit is refused with the count, so it can be split up.
dir="$(new_repo)"
orig="$(git -C "$dir" symbolic-ref --short HEAD)"
git -C "$dir" checkout -qb big
seq 1 410 >"$dir/big.txt"
git -C "$dir" add big.txt
git -C "$dir" commit -qm big
git -C "$dir" checkout -q "$orig"
run_review "$dir" big --workers agy
if [[ "$rc" -eq 3 ]] && grep -qE 'diff is [0-9]+ lines' "$dir/err.txt"; then
  printf 'ok   %s\n' "review refuses an oversized diff"
  PASS=$((PASS + 1))
else
  printf 'FAIL review refuses an oversized diff: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# No --workers means the reviewers the machine has, claude excluded, and the
# configured default_worker first: an alphabetical cut alone would drop the
# cheap worker the user chose (vibe/deepseek) for a paid one.
dir="$(feature_repo)"
set_config "$dir" '.default_worker = "vibe" | .workers.claude = {"enabled": false}'
run_review "$dir" feature --dry-run
if [[ "$rc" -eq 0 ]] &&
  grep -qE '^workers: vibe( |$)' "$dir/out.txt"; then
  printf 'ok   %s\n' "review picks the default worker first"
  PASS=$((PASS + 1))
else
  printf 'FAIL review picks the default worker first: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: every benchmark under test/benchmarks/*/*/ validates ------------
# A benchmark is only worth running workers on if its own fix makes its own
# check pass: the fixture must FAIL before solution.patch and PASS after it.
# So each one is materialized into a scratch git repo, checked, patched, and
# checked again, and its brief and manifest must name the same category.
bench_ok() { # <label>
  printf 'ok   %s\n' "benchmark validates: $1"
  PASS=$((PASS + 1))
}

bench_fail() { # <label> <why>
  printf 'FAIL benchmark validates: %s — %s\n' "$1" "$2"
  FAIL=$((FAIL + 1))
}

for bench_dir in "$ROOT"/test/benchmarks/*/*/; do
  bench_dir="${bench_dir%/}"
  bench_category="$(basename "$(dirname "$bench_dir")")"
  bench_name="$(basename "$bench_dir")"
  bench_label="$bench_category/$bench_name"

  # A fixture that .gitignore hides still passes every check below, because the
  # files are on disk: the run reports success and the merge silently ships
  # nothing (batches 4c shipped ui alone that way). Refuse it here instead.
  bench_hidden="$(git -C "$ROOT" check-ignore -- "$bench_dir" 2>/dev/null || true)"

  bench_why=""
  if [[ -n "$bench_hidden" ]]; then
    bench_why=".gitignore hides this fixture ($bench_hidden), so it cannot be committed"
  elif ! grep -qxF "Category: $bench_category" "$bench_dir/brief.md" 2>/dev/null; then
    bench_why="brief.md has no 'Category: $bench_category' line"
  elif ! grep -qF '{{BENCH}}/check.sh' "$bench_dir/brief.md" 2>/dev/null; then
    bench_why="brief.md does not point Acceptance at {{BENCH}}/check.sh"
  elif [[ "$(jq -r '.category // empty' "$bench_dir/meta.json" 2>/dev/null)" != "$bench_category" ]]; then
    bench_why="meta.json category is not $bench_category"
  fi

  bench_work="$(mktemp -d)"
  bench_log="$bench_work.log"
  if [[ -z "$bench_why" ]]; then
    cp -a "$bench_dir/repo/." "$bench_work/" &&
      (cd "$bench_work" && git init -q . && git add -A &&
        git -c core.hooksPath=/nonexistent -c user.name=bench -c user.email=bench@test \
          commit -qm 'benchmark fixture') >"$bench_log" 2>&1 ||
      bench_why="the fixture repo could not be committed"
  fi

  if [[ -z "$bench_why" ]]; then
    set +e
    (cd "$bench_work" && bash "$bench_dir/check.sh") >"$bench_log" 2>&1
    bench_rc=$?
    set -e
    if [[ "$bench_rc" -eq 0 ]]; then
      bench_why="check.sh passes before solution.patch is applied"
    fi
  fi

  if [[ -z "$bench_why" ]]; then
    (cd "$bench_work" && git apply "$bench_dir/solution.patch") >"$bench_log" 2>&1 ||
      bench_why="solution.patch does not apply to the fixture"
  fi

  if [[ -z "$bench_why" ]]; then
    set +e
    (cd "$bench_work" && bash "$bench_dir/check.sh") >"$bench_log" 2>&1
    bench_rc=$?
    set -e
    if [[ "$bench_rc" -ne 0 ]]; then
      bench_why="check.sh still fails after solution.patch"
    fi
  fi

  if [[ -z "$bench_why" ]]; then
    bench_ok "$bench_label"
  else
    bench_fail "$bench_label" "$bench_why"
    sed 's/^/    /' "$bench_log" 2>/dev/null | tail -n 10
  fi
  rm -rf "$bench_work" "$bench_log"
done

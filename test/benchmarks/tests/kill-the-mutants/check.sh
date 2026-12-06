#!/usr/bin/env bash
# Run the worker's tests against the module, then against six broken copies of
# it. The suite must pass on the real module and must fail on at least five of
# the six: a suite that only walks the happy path proves nothing.
#
# Run this from a copy of repo/ (the directory that holds metering/).
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work="$(pwd)"
required=5

fail() { echo "check: $*" >&2; exit 1; }

command -v python3 >/dev/null 2>&1 || fail "python3 is required"
[[ -d "$work/metering" ]] || fail "run this from a copy of repo/ (no metering/ here)"
[[ -f "$work/test_module.py" ]] || fail "repo/test_module.py is missing; the tests belong there"
[[ -d "$here/mutants" ]] || fail "the mutants are missing from $here"

tmp="$(mktemp -d)" || fail "no temporary directory"
trap 'rm -rf "$tmp"' EXIT
log="$tmp/log"
cp -a "$work/metering" "$tmp/metering" || fail "could not snapshot metering/"

suite() { # the worker's tests, discovered as the README describes
  ( cd "$work" && python3 -m unittest discover -s . -p 'test_*.py' -t . ) >"$log" 2>&1
}

suite || { cat "$log" >&2; fail "the tests must pass on the module as it is"; }

killed=0
total=0
escaped=""
failed_list=""
for m in "$here"/mutants/*/; do
  [[ -d "$m" ]] || continue
  name="$(basename "$m")"
  total=$((total + 1))
  rm -rf "$work/metering"
  cp -a "$tmp/metering" "$work/metering" || fail "could not restore metering/"
  while IFS= read -r f; do
    rel="${f#"$m"}"
    cp "$f" "$work/$rel" || fail "could not plant mutant $name"
  done < <(find "$m" -type f)
  if suite; then
    escaped="$escaped $name"
  else
    killed=$((killed + 1))
    failed_list="$failed_list $name"
  fi
done

rm -rf "$work/metering"
cp -a "$tmp/metering" "$work/metering" || fail "could not restore metering/"

[[ "$total" -eq 6 ]] || fail "expected 6 mutants next to check.sh, found $total"
[[ "$killed" -ge "$required" ]] ||
  fail "the tests only fail on $killed of $total mutants ($failed_list ); at least $required must be caught, escaped:$escaped"

echo "ok: tests pass on the module and catch $killed of $total broken copies"
exit 0

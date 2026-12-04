#!/usr/bin/env bash
# Passes when a real test module was added for parse_duration and it catches a
# mutated parser. Run with the fixture repo as the working directory.
set -u
here="$(cd "$(dirname "$0")" && pwd)"

want_sha="e4ad8ca99977e3758d826addb31e7c8c414b8cb4f98939f464a343114e5badcc"
got_sha="$(sha256sum parse_duration.py | cut -d' ' -f1)"
if [[ "$got_sha" != "$want_sha" ]]; then
  echo "parse_duration.py was modified: add tests instead" >&2
  exit 1
fi
if [[ ! -f test_parse_duration.py ]]; then
  echo "test_parse_duration.py is missing" >&2
  exit 1
fi
tests="$(grep -cE '^[[:space:]]*def test_' test_parse_duration.py)"
if (( tests < 4 )); then
  echo "test_parse_duration.py defines $tests test methods, want at least 4" >&2
  exit 1
fi
if ! python3 -m unittest -q test_parse_duration; then
  echo "the tests do not pass against the real parser" >&2
  exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp -a ./. "$work"/
if ! (cd "$work" && git apply "$here/mutant.patch") >/dev/null 2>&1; then
  echo "the mutant patch does not apply" >&2
  exit 1
fi
if (cd "$work" && python3 -m unittest -q test_parse_duration) >/dev/null 2>&1; then
  echo "the tests still pass against a mutant parser: they assert too little" >&2
  exit 1
fi

#!/usr/bin/env bash
# Passes when shipping.quote matches the rates shown in screenshot.png.
# Run with the fixture repo as the working directory.
set -u

if ! python3 - <<'PY'
import sys

import shipping

problems = []
expected = {
    800: 6.0,
    1000: 6.0,
    1100: 13.2,
    1200: 14.4,
    1500: 18.0,
    2000: 24.0,
    2500: 30.0,
}
for grams, want in expected.items():
    got = shipping.quote(grams)
    if round(got, 2) != want:
        problems.append("quote(%d) = %r, want %r" % (grams, got, want))

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi

want_sha="9962b1449c1ffdfdb6b90e351577899643821f3d100963453e8acb2a4affa5a7"
got_sha="$(sha256sum screenshot.png | cut -d' ' -f1)"
if [[ "$got_sha" != "$want_sha" ]]; then
  echo "screenshot.png was modified; read it and fix shipping.py" >&2
  exit 1
fi

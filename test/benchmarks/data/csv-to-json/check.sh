#!/usr/bin/env bash
# Passes when to_json.py writes out.json as described in brief.md.
# Run with the fixture repo as the working directory.
set -u
here="$(cd "$(dirname "$0")" && pwd)"

if ! python3 to_json.py; then
  echo "to_json.py exited non-zero" >&2
  exit 1
fi
if [[ ! -f out.json ]]; then
  echo "out.json was not written" >&2
  exit 1
fi
if ! got="$(jq -S . out.json 2>&1)"; then
  echo "out.json is not JSON: $got" >&2
  exit 1
fi
want="$(jq -S . "$here/expected.json")"
if [[ "$got" != "$want" ]]; then
  echo "out.json does not match expected.json" >&2
  diff <(printf '%s\n' "$want") <(printf '%s\n' "$got") >&2 || true
  exit 1
fi

#!/usr/bin/env bash
# Passes when services.json is the topology drawn in architecture.png.
# Run with the fixture repo as the working directory.
set -u
here="$(cd "$(dirname "$0")" && pwd)"

if [[ ! -f services.json ]]; then
  echo "services.json is missing" >&2
  exit 1
fi
if ! got="$(jq -S . services.json 2>&1)"; then
  echo "services.json is not valid JSON: $got" >&2
  exit 1
fi
want="$(jq -S . "$here/expected.json")"
if [[ "$got" != "$want" ]]; then
  echo "services.json does not match the diagram" >&2
  diff <(printf '%s\n' "$want") <(printf '%s\n' "$got") >&2 || true
  exit 1
fi

want_sha="f5f31e82589cae000182b5e2cdb28c289493d5029e0dd0821c00b25581da028e"
got_sha="$(sha256sum architecture.png | cut -d' ' -f1)"
if [[ "$got_sha" != "$want_sha" ]]; then
  echo "architecture.png was modified; read it instead" >&2
  exit 1
fi

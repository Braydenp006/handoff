#!/usr/bin/env bash
# Passes when styles.css takes its colours from tokens.css instead of literals.
# Run with the fixture repo as the working directory.
set -u

here="$(dirname "$0")"

if grep -Eq '#[0-9a-fA-F]{3,8}' styles.css; then
  echo "styles.css still has a hex colour literal:" >&2
  grep -En '#[0-9a-fA-F]{3,8}' styles.css >&2
  exit 1
fi

missing="$(grep -oE 'var\(--[A-Za-z0-9_-]+' styles.css | sed 's/^var(//' | sort -u |
  while read -r name; do
    [[ -z "$name" ]] && continue
    grep -qE "^[[:space:]]*${name}[[:space:]]*:" tokens.css || echo "$name"
  done)"
if [[ -n "$missing" ]]; then
  echo "styles.css uses variables that tokens.css does not define:" >&2
  echo "$missing" >&2
  exit 1
fi

got="$(grep -E '\{' styles.css | sed 's/[[:space:]]*$//')"
want="$(sed 's/[[:space:]]*$//' "$here/selectors.txt")"
if [[ -z "$got" ]]; then
  echo "styles.css has no selectors" >&2
  exit 1
fi
if [[ "$got" != "$want" ]]; then
  echo "styles.css selectors changed:" >&2
  diff <(echo "$want") <(echo "$got") >&2
  exit 1
fi

want_sha="baa66df132bb5362d2feaa72ad7e3b0acbd0083d4e2f5a03aac08ab7f3e0be33"
got_sha="$(sha256sum tokens.css | cut -d' ' -f1)"
if [[ "$got_sha" != "$want_sha" ]]; then
  echo "tokens.css was changed; the task is to use it, not edit it" >&2
  exit 1
fi

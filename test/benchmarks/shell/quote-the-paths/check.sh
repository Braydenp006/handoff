#!/usr/bin/env bash
# Passes when backup.sh survives spaces in paths and rejects a bad source.
# Run with the fixture repo as the working directory.
set -u

bash -n backup.sh || { echo "backup.sh has a syntax error" >&2; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/src dir/with spaces" "$tmp/dst"
printf 'hello\n' >"$tmp/src dir/with spaces/f.txt"

if ! bash backup.sh "$tmp/src dir/with spaces" "$tmp/dst"; then
  echo "backup.sh failed on paths with spaces" >&2
  exit 1
fi
if [[ ! -f "$tmp/dst/with spaces.bak/f.txt" ]]; then
  echo "the copy is missing: dst/with spaces.bak/f.txt" >&2
  exit 1
fi

err="$(bash backup.sh "$tmp/nope" "$tmp/dst" 2>&1 >/dev/null)"
rc=$?
if [[ "$rc" -ne 1 ]]; then
  echo "a missing source should exit 1, got $rc" >&2
  exit 1
fi
if [[ -z "$err" ]]; then
  echo "a missing source should print a message on stderr" >&2
  exit 1
fi

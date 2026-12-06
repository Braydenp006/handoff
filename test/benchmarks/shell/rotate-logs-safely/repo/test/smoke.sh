#!/usr/bin/env bash
# A quick sanity run in a throwaway copy of the project.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cp -a "$here/rotate-logs.sh" "$here/lib" "$here/config" "$tmp/"
mkdir -p "$tmp/logs" "$tmp/archive"
printf 'first\n' >"$tmp/logs/app.log"
( cd "$tmp" && bash rotate-logs.sh ) || { echo "smoke: the rotation failed" >&2; exit 1; }
[ -f "$tmp/archive/app.log.1.gz" ] || { echo "smoke: app.log.1.gz is missing" >&2; exit 1; }
[ "$(gzip -cd -- "$tmp/archive/app.log.1.gz")" = first ] ||
  { echo "smoke: the archive does not hold the log content" >&2; exit 1; }
[ -s "$tmp/logs/app.log" ] &&
  { echo "smoke: the log was not emptied" >&2; exit 1; }
echo "smoke: ok"

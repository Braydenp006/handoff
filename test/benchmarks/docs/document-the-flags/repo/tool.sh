#!/usr/bin/env bash
# Read a text file, run a no-op transform over it, write the result.
set -u

usage() {
  cat <<'USAGE'
usage: tool.sh [options]

  --input <file>   the source text file to read (required)
  --output <file>  where to write the result (required)
  --dry-run        report what would happen, write nothing
  --verbose        print each step as it runs
  --limit <n>      process at most n lines, keeping the first n
USAGE
}

input=""
output=""
dry_run=0
verbose=0
limit=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --help) usage; exit 0 ;;
    --input) input="${2:-}"; shift 2 || shift ;;
    --output) output="${2:-}"; shift 2 || shift ;;
    --dry-run) dry_run=1; shift ;;
    --verbose) verbose=1; shift ;;
    --limit) limit="${2:-}"; shift 2 || shift ;;
    *) echo "tool.sh: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$input" || -z "$output" ]]; then
  echo "tool.sh: --input and --output are required" >&2
  usage >&2
  exit 2
fi
if [[ ! -f "$input" ]]; then
  echo "tool.sh: no such file: $input" >&2
  exit 1
fi

[[ "$verbose" -eq 1 ]] && echo "reading $input" >&2
text="$(cat "$input")"
if [[ -n "$limit" ]]; then
  [[ "$verbose" -eq 1 ]] && echo "keeping the first $limit lines" >&2
  text="$(head -n "$limit" <<<"$text")"
fi
[[ "$verbose" -eq 1 ]] && echo "writing $output" >&2

if [[ "$dry_run" -eq 1 ]]; then
  echo "would write $output"
  exit 0
fi

printf '%s\n' "$text" >"$output"

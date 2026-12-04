#!/usr/bin/env bash
# Passes when README.md documents every flag that tool.sh --help prints.
# Run with the fixture repo as the working directory.
set -u

if ! help="$(bash tool.sh --help 2>&1)"; then
  echo "bash tool.sh --help failed" >&2
  printf '%s\n' "$help" >&2
  exit 1
fi

section="$(awk '/^## Usage[[:space:]]*$/{f=1; next} f && /^## /{exit} f' README.md)"
if [[ -z "$(printf '%s' "$section" | tr -d '[:space:]')" ]]; then
  echo "README.md has no content between ## Usage and the next heading" >&2
  exit 1
fi

flags="$(printf '%s\n' "$help" | grep -oE -- '--[a-z][a-z-]*' | sort -u)"
documented="$(printf '%s\n' "$section" | grep -oE -- '--[a-z][a-z-]*' | sort -u)"

missing="$(comm -23 <(printf '%s\n' "$flags") <(printf '%s\n' "$documented"))"
if [[ -n "$missing" ]]; then
  echo "README.md does not document these flags:" >&2
  printf '%s\n' "$missing" >&2
  exit 1
fi

extra="$(comm -13 <(printf '%s\n' "$flags") <(printf '%s\n' "$documented"))"
if [[ -n "$extra" ]]; then
  echo "README.md documents flags that tool.sh does not have:" >&2
  printf '%s\n' "$extra" >&2
  exit 1
fi

want_sha="bc1210c1ecb5f5550257ff705bb5081eaea3416b2cb697579f96ed463cc1119f"
got_sha="$(sha256sum tool.sh | cut -d' ' -f1)"
if [[ "$got_sha" != "$want_sha" ]]; then
  echo "tool.sh was changed; the task is to document it, not to rewrite it" >&2
  exit 1
fi

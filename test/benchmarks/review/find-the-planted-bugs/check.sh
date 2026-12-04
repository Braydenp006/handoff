#!/usr/bin/env bash
# Passes when REVIEW.json reports both bugs planted in inventory.py.
# Run with the fixture repo as the working directory.
set -u
here="$(cd "$(dirname "$0")" && pwd)"

hash_of() {
  python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"
}

if [[ ! -f REVIEW.json ]]; then
  echo "REVIEW.json was not written" >&2
  exit 1
fi
if ! review="$(jq -S . REVIEW.json 2>&1)"; then
  echo "REVIEW.json is not JSON: $review" >&2
  exit 1
fi

if ! jq -e '
    type == "array" and length >= 1 and length <= 5 and
    all(.[];
      type == "object" and
      (.file | type) == "string" and (.file | length) > 0 and
      (.line | type) == "number" and (.line | floor) == .line and
      (.claim | type) == "string" and (.claim | length) > 0)
  ' >/dev/null 2>&1 <<<"$review"; then
  echo "REVIEW.json must be a JSON array of 1-5 objects with file, line and claim" >&2
  exit 1
fi

for fixture in $(jq -r '.unchanged | keys[]' "$here/meta.json"); do
  want="$(jq -r --arg f "$fixture" '.unchanged[$f]' "$here/meta.json")"
  if [[ "$(hash_of "$fixture")" != "$want" ]]; then
    echo "$fixture was modified; a review only writes REVIEW.json" >&2
    exit 1
  fi
done

missing=""
for i in $(seq 0 "$(( $(jq '.planted | length' "$here/meta.json") - 1 ))"); do
  file="$(jq -r --argjson i "$i" '.planted[$i].file' "$here/meta.json")"
  line="$(jq -r --argjson i "$i" '.planted[$i].line' "$here/meta.json")"
  if ! jq -e --arg f "$file" --argjson ln "$line" '
      any(.[]; .file == $f and
        (((.line - $ln) as $d | if $d < 0 then -$d else $d end) <= 2))
    ' >/dev/null 2>&1 <<<"$review"; then
    missing="$missing $file:$line"
  fi
done
if [[ -n "$missing" ]]; then
  echo "REVIEW.json misses the planted bug(s) at:$missing" >&2
  exit 1
fi

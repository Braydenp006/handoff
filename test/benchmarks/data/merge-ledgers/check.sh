#!/usr/bin/env bash
# Passes when merge.py merges the ledgers as brief.md describes.
# Run with the fixture repo as the working directory.
set -u
here="$(cd "$(dirname "$0")" && pwd)"

if ! python3 merge.py; then
  echo "merge.py exited non-zero" >&2
  exit 1
fi
if [[ ! -f merged.csv ]]; then
  echo "merged.csv was not written" >&2
  exit 1
fi
if ! cmp -s merged.csv "$here/expected/merged.csv"; then
  echo "merged.csv is not the merged ledger" >&2
  diff -u "$here/expected/merged.csv" merged.csv >&2 || true
  exit 1
fi

# A second ledger the fixture does not ship: the same rules, other rows.
tmp="$(mktemp -d "${TMPDIR:-/tmp}/merge-ledgers.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
cat >"$tmp/a.csv" <<'CSV'
id,updated_at,amount
ref-01,2026-04-10T22:40:00-07:00,"2,500.005"
ref-02,2026-04-11T06:00:00Z,-0.005
ref-03,2026-04-11T23:30:00+02:00,$9.999
CSV
cat >"$tmp/b.csv" <<'CSV'
id,updated_at,amount
ref-01,2026-04-11T05:45:00Z,2500.004
ref-03,2026-04-11T21:35:00+00:00,10.005
ref-04,2026-04-12T02:15:00+05:00,"0,000.125"
CSV
cat >"$tmp/c.json" <<'JSON'
[
  {"id": "ref-02", "updated_at": "2026-04-11T06:00:00Z", "amount": "-0.015"},
  {"id": "ref-04", "updated_at": "2026-04-11T21:20:00Z", "amount": "1.4995"},
  {"id": "ref-05", "updated_at": "2026-04-13T00:10:00-11:00", "amount": "$1,234.565"}
]
JSON
if ! python3 merge.py --out "$tmp/out.csv" "$tmp/a.csv" "$tmp/b.csv" "$tmp/c.json"; then
  echo "merge.py exited non-zero on other extracts" >&2
  exit 1
fi
if [[ ! -f "$tmp/out.csv" ]]; then
  echo "merge.py wrote no file for other extracts" >&2
  exit 1
fi
if ! cmp -s "$tmp/out.csv" "$here/expected/hidden.csv"; then
  echo "merge.py does not merge other extracts the same way" >&2
  diff -u "$here/expected/hidden.csv" "$tmp/out.csv" >&2 || true
  exit 1
fi

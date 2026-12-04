#!/usr/bin/env bash
# Passes when FINDINGS.json records the actual values, types and source layers.
# Run with the fixture repo as the working directory.
set -u

if [[ ! -f FINDINGS.json ]]; then
  echo "FINDINGS.json was not written" >&2
  exit 1
fi

if ! python3 - <<'PY'
import json
import sys

problems = []

def fail(message):
    problems.append(message)

try:
    findings = json.load(open("FINDINGS.json", encoding="utf-8"))
except ValueError as exc:
    print("FINDINGS.json is not JSON: %s" % exc, file=sys.stderr)
    sys.exit(1)
if not isinstance(findings, dict):
    print("FINDINGS.json must be a JSON object", file=sys.stderr)
    sys.exit(1)

if set(findings) != {"port", "debug", "workers", "db_url"}:
    fail("FINDINGS.json must contain exactly port, debug, workers and db_url")

expected = {
    "port": ("9100", "env", str),
    "debug": ("true", "file", str),
    "workers": (8, "cli", int),
    "db_url": ("postgres://env/db", "env", str),
}
for key, (value, source, value_type) in expected.items():
    entry = findings.get(key)
    if not isinstance(entry, dict):
        fail("%s must be an object" % key)
        continue
    if set(entry) != {"value", "source"}:
        fail("%s must contain exactly value and source" % key)
        continue
    got = entry["value"]
    if type(got) is not value_type or got != value:
        fail("%s.value = %r (%s), want %r (%s)" % (
            key, got, type(got).__name__, value, value_type.__name__))
    if entry["source"] != source:
        fail("%s.source = %r, want %r" % (key, entry["source"], source))

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi

hash_of() {
  python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"
}
for pair in \
  "README.md:7591b3b0872e47f489ec6ead44ecf6a9f3c8ba2d997306bb14c5fcdaccc76390" \
  "config.py:189f4eabc5692161e7bef6aa1c211656943d2b9e39093f2ea6d6aec1d7074abe" \
  "settings.ini:f833562754ad13f0f509f4024517862e3846453b906c7b986b10680f24588a16" \
  "demo.py:f8ba748023239d3da33a8b52e56d25168fcd8bccb2e03dc7b7c80100ef88ea3b"; do
  file="${pair%%:*}"
  want="${pair#*:}"
  if [[ "$(hash_of "$file")" != "$want" ]]; then
    echo "$file was modified; the deliverable is FINDINGS.json only" >&2
    exit 1
  fi
done

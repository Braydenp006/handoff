#!/usr/bin/env bash
# Passes when the csv exporter is auto-discovered and quotes correctly.
# Run with the fixture repo as the working directory.
set -u

if ! python3 - <<'PY'
import subprocess
import sys

from exporters import export, load_all

problems = []

def fail(message):
    problems.append(message)

load_all()
import exporters

if "json" not in exporters.names():
    fail("the json exporter disappeared")
if "csv" not in exporters.names():
    fail("the csv exporter was not registered")

if export("csv", []) != "":
    fail("export('csv', []) must return an empty string")

rows = [
    {"id": 1, "name": "Ada, Lovelace", "note": 'said "hi"\nnext'},
    {"id": 2, "name": "Bob", "note": None},
    {"id": 3, "name": "line\rbreak", "note": "plain"},
]
expected = (
    "id,name,note\n"
    '1,"Ada, Lovelace","said ""hi""\nnext"\n'
    "2,Bob,\n"
    '3,"line\rbreak",plain\n'
)
got = export("csv", rows)
if got != expected:
    fail("csv output does not match the contract")
    print("--- got ---", file=sys.stderr)
    print(repr(got), file=sys.stderr)
    print("--- want ---", file=sys.stderr)
    print(repr(expected), file=sys.stderr)

if export("json", [{"b": 1, "a": 2}]) != '[{"a":2,"b":1}]':
    fail("the json exporter changed behaviour")

result = subprocess.run(
    [sys.executable, "-m", "unittest", "-q", "test_exporters"],
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
)
if result.returncode != 0:
    fail("the existing test_exporters suite fails")
    sys.stderr.buffer.write(result.stdout + result.stderr)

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
  "README.md:2310adadfefb19316bd8b4ce2852a6c6215ed3a577c5944c4bd0432b1d3b1817" \
  "exporters/__init__.py:81ca62cf8d611d526cd85841526b5fe78f3ad84e26b64d50df0c20e9d40900a4" \
  "exporters/loader.py:9f871e6d0af49378e639d51b138048109c8980171a8365b5cce167363bdb37d3" \
  "exporters/json_exporter.py:b7e96f605c572bd76073db14c9078141f7df117a4f8b4ff57d5c0c4362b8a2a7" \
  "test_exporters.py:9aa01f96114af917662da2d4965eb41128a92d45ed515e839865b6ab5db99238"; do
  file="${pair%%:*}"
  want="${pair#*:}"
  if [[ "$(hash_of "$file")" != "$want" ]]; then
    echo "$file was modified; add exporters/csv_exporter.py only" >&2
    exit 1
  fi
done

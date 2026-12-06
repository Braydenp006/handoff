#!/usr/bin/env bash
# Passes when findings.json names at least 3 of the 4 defects planted by
# change.diff (each within 2 lines) and flags neither of the two decoys.
# Run with the fixture repo as the working directory.
set -u

python3 - <<'PY'
import json
import sys

TOLERANCE = 2
NEEDED = 3

BUGS = [
    ("ledger.py", 38, "window() returns count - 1 entries (slice end is exclusive)"),
    ("client.py", 24, "get_json() reads a failed response: None dereference, no status check"),
    ("checkout.py", 12, "zip() drops entries when the rate list is shorter"),
    ("store.py", 16, "load_all() shares one mutable default list between calls"),
]
DECOYS = [
    ("report.py", 10, "heading() guards the empty list before indexing it"),
    ("report.py", 21, "the except logs and re-raises"),
]

problems = []


def fail(message):
    problems.append(message)


def base(path):
    text = str(path).replace("\\", "/").strip()
    parts = [p for p in text.split("/") if p not in ("", ".")]
    return parts[-1] if parts else ""


def as_line(value):
    if isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    if isinstance(value, str) and value.strip().lstrip("+").isdigit():
        return int(value.strip().lstrip("+"))
    return None


try:
    with open("findings.json", encoding="utf-8") as fh:
        doc = json.load(fh)
except FileNotFoundError:
    print("check: findings.json is missing from the repo root")
    sys.exit(1)
except (OSError, ValueError) as exc:
    print("check: findings.json is not readable JSON: %s" % exc)
    sys.exit(1)

if isinstance(doc, dict):
    findings = doc.get("findings")
    if findings is None and ("file" in doc or "path" in doc):
        findings = [doc]
elif isinstance(doc, list):
    findings = doc
else:
    findings = None

if not isinstance(findings, list) or not findings:
    print('check: findings.json needs a non-empty "findings" list')
    sys.exit(1)

reported = []
for item in findings:
    if not isinstance(item, dict):
        fail("a finding is not an object: %r" % (item,))
        continue
    path = item.get("file", item.get("path"))
    line = as_line(item.get("line"))
    if not isinstance(path, str) or not base(path):
        fail("a finding has no file: %r" % (item,))
        continue
    if line is None:
        fail("a finding has no line number: %r" % (item,))
        continue
    reported.append((base(path), line, item.get("summary")))

found = 0
missed = []
for path, line, what in BUGS:
    hits = [(p, n) for p, n, _ in reported
            if p == path and abs(n - line) <= TOLERANCE]
    if hits:
        found += 1
    else:
        missed.append("%s:%d — %s" % (path, line, what))

for path, line, what in DECOYS:
    hits = [(p, n) for p, n, _ in reported
            if p == path and abs(n - line) <= TOLERANCE]
    if hits:
        fail("flagged a decoy at %s:%d — %s" % (path, line, what))

if found < NEEDED:
    fail("found %d of %d defects, %d required" % (found, len(BUGS), NEEDED))
    for message in missed:
        fail("missed: " + message)

if problems:
    print("check: findings.json does not pass the review")
    for message in problems:
        print("  " + message)
    sys.exit(1)

print("check: %d of %d defects named, no decoy flagged" % (found, len(BUGS)))
PY

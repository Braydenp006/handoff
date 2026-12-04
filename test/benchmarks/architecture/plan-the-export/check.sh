#!/usr/bin/env bash
# Passes when PLAN.json is a complete, acyclic plan that respects the module
# boundaries. Run with the fixture repo as the working directory.
set -u

if [[ ! -f PLAN.json ]]; then
  echo "PLAN.json was not written" >&2
  exit 1
fi

if ! python3 - <<'PY'
import json
import os
import sys

problems = []

def fail(message):
    problems.append(message)

try:
    plan = json.load(open("PLAN.json", encoding="utf-8"))
except ValueError as exc:
    print("PLAN.json is not JSON: %s" % exc, file=sys.stderr)
    sys.exit(1)
if not isinstance(plan, dict):
    print("PLAN.json must be a JSON object", file=sys.stderr)
    sys.exit(1)

if plan.get("feature") != "csv-export":
    fail('feature must be "csv-export"')

leave_required = {"auth.py", "report.py", "tests/test_report.py"}
change_required = {"app.py", "db.py", "exports.py"}
new_allowed = {"exports.py", "tests/test_export.py"}

files_to_leave = plan.get("files_to_leave")
if not isinstance(files_to_leave, list) or not all(isinstance(p, str) for p in files_to_leave):
    fail("files_to_leave must be a list of paths")
    files_to_leave = []
if not leave_required.issubset(set(files_to_leave)):
    fail("files_to_leave must include auth.py, report.py and tests/test_report.py")

files_to_change = plan.get("files_to_change")
if not isinstance(files_to_change, list) or not all(isinstance(p, str) for p in files_to_change):
    fail("files_to_change must be a list of paths")
    files_to_change = []
if not change_required.issubset(set(files_to_change)):
    fail("files_to_change must include app.py, db.py and exports.py")
for path in files_to_change:
    if path in leave_required:
        fail("files_to_change must not contain the read-only file %s" % path)

steps = plan.get("steps")
if not isinstance(steps, list):
    fail("steps must be a list")
    steps = []
if len(steps) < 5:
    fail("the plan needs at least 5 steps, got %d" % len(steps))

ids = []
dependencies = {}
step_files = {}
summaries = []
for index, step in enumerate(steps):
    if not isinstance(step, dict):
        fail("step %d is not an object" % index)
        continue
    step_id = step.get("id")
    summary = step.get("summary")
    files = step.get("files")
    depends_on = step.get("depends_on")
    if not isinstance(step_id, str) or not step_id.strip():
        fail("step %d has no non-empty id" % index)
        continue
    if step_id in ids:
        fail("duplicate step id %r" % step_id)
    ids.append(step_id)
    if not isinstance(summary, str) or not summary.strip():
        fail("step %r has no summary" % step_id)
    else:
        summaries.append(summary.lower())
    if not isinstance(files, list) or not files or not all(isinstance(p, str) and p for p in files):
        fail("step %r needs a non-empty files list" % step_id)
        files = []
    if not isinstance(depends_on, list) or not all(isinstance(d, str) for d in depends_on):
        fail("step %r has an invalid depends_on list" % step_id)
        depends_on = []
    dependencies[step_id] = depends_on
    step_files[step_id] = set(files)
    for path in files:
        if path in leave_required:
            fail("step %r lists the read-only file %s" % (step_id, path))
            continue
        if not os.path.isfile(path) and path not in new_allowed:
            fail("step %r names a file that does not exist: %s" % (step_id, path))

for step_id, deps in dependencies.items():
    for dep in deps:
        if dep == step_id:
            fail("step %r depends on itself" % step_id)
        elif dep not in ids:
            fail("step %r depends on unknown step %r" % (step_id, dep))

# Longest dependency chain, with cycle detection.
memo = {}
visiting = set()
def depth(step_id):
    if step_id in memo:
        return memo[step_id]
    if step_id in visiting:
        fail("the step graph has a cycle at %r" % step_id)
        return 0
    visiting.add(step_id)
    known = [d for d in dependencies.get(step_id, []) if d in dependencies]
    value = 1 + (max(depth(d) for d in known) if known else 0)
    visiting.discard(step_id)
    memo[step_id] = value
    return value

if ids:
    longest = max(depth(step_id) for step_id in ids)
    if longest < 3:
        fail("at least one dependency chain must be 3 steps long, longest is %d" % longest)

all_step_files = set()
for files in step_files.values():
    all_step_files.update(files)
for path in change_required:
    if path not in all_step_files:
        fail("%s must be changed by at least one step" % path)

text = "\n".join(summaries)
concerns = {
    "a schema migration": ("migration", "schema"),
    "authorization": ("auth", "admin", "permission"),
    "job status or polling": ("status", "poll"),
    "CSV rendering": ("csv",),
    "tests": ("test",),
    "rollout and rollback": ("rollback", "roll out", "deploy"),
}
for label, words in concerns.items():
    if not any(word in text for word in words):
        fail("the plan does not mention %s" % label)

for field, minimum in (("risks", 2), ("test_plan", 2)):
    values = plan.get(field)
    if not isinstance(values, list) or len(values) < minimum:
        fail("%s must be a list with at least %d items" % (field, minimum))
    elif not all(isinstance(value, str) and value.strip() for value in values):
        fail("%s items must be non-empty strings" % field)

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
  "README.md:d8c3059b21d7a865caa39ec78f9853af5f8f4b611e4f3960c1237fd9b9a2891d" \
  "app.py:b13509555066e3f39ca0b7024f1bb6c7e8d80aadee273ba6f6cfac1a12086f52" \
  "auth.py:a840325a37bad39f3be98ac0cea1f1493dd11371f2911a548c5829455c38cd73" \
  "report.py:b38663f391bb0f1483a4748b441a7f80d0d1e08df62e1cf8b8d912f60aad99ff" \
  "db.py:1633ea2a4c019e7f70ffe2e0d39cec06aaec7a86f4e3e89339788a9c4552ad5b" \
  "tests/test_report.py:258ab5c77a2c8a747c11eeeea2305f39f25badd2a6c85644770e448e5179208f"; do
  file="${pair%%:*}"
  want="${pair#*:}"
  if [[ "$(hash_of "$file")" != "$want" ]]; then
    echo "$file was modified; the deliverable is PLAN.json only" >&2
    exit 1
  fi
done

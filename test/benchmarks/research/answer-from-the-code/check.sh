#!/usr/bin/env bash
# Passes when answers.json holds the five real answers and NOTES.md agrees.
# Run with the fixture repo as the working directory.
set -u

if [[ ! -f answers.json ]]; then
  echo "answers.json was not written" >&2
  exit 1
fi

if ! python3 - <<'PY'
import json
import re
import sys

problems = []

# The five answers, in the JSON type each one must have.
EXPECTED = {
    "timeout_seconds": 3,
    "mutating_function": "reserve_budget",
    "audit_call_sites": 3,
    "timeout_exit_code": 3,
    "worker_threads": 4,
}

try:
    with open("answers.json", encoding="utf-8") as handle:
        answers = json.load(handle)
except ValueError as exc:
    print("answers.json is not JSON: %s" % exc, file=sys.stderr)
    sys.exit(1)
if not isinstance(answers, dict):
    print("answers.json must be a JSON object", file=sys.stderr)
    sys.exit(1)

if set(answers) != set(EXPECTED):
    problems.append(
        "answers.json must contain exactly %s, not %s"
        % (", ".join(sorted(EXPECTED)), ", ".join(sorted(answers)))
    )
for key, want in EXPECTED.items():
    if key not in answers:
        continue
    got = answers[key]
    if type(got) is not type(want) or got != want:
        problems.append(
            "%s = %r (%s), want %r (%s)"
            % (key, got, type(got).__name__, want, type(want).__name__)
        )

# The stale notes must now carry the same five answers, one `key = value` line
# each, in the "## Answers" section.
try:
    with open("NOTES.md", encoding="utf-8") as handle:
        notes = handle.read()
except OSError as exc:
    problems.append("NOTES.md cannot be read: %s" % exc)
    notes = ""

section = notes
match = re.search(r"^## Answers\s*$", notes, re.MULTILINE)
if match:
    section = notes[match.end():]
    following = re.search(r"^## ", section, re.MULTILINE)
    if following:
        section = section[: following.start()]

for key, want in EXPECTED.items():
    hits = re.findall(r"^\s*%s\s*=\s*(.*?)\s*$" % re.escape(key), section, re.MULTILINE)
    if len(hits) != 1:
        problems.append(
            "NOTES.md's Answers section needs exactly one '%s = ...' line, found %d"
            % (key, len(hits))
        )
        continue
    if hits[0] != str(want):
        problems.append(
            "NOTES.md still says '%s = %s', the code says '%s = %s'"
            % (key, hits[0], key, want)
        )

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
# The answer has to come from reading the code, so the code itself is pinned.
for pair in \
  "README.md:d4077157ca4a6543f3d4faa2b9fb532d8e3d4fad21b76d7a4f17027505c29482" \
  "questions.md:b7a8f0d4493c2f0da839f1c7b6335ccbb46620993968a9abd43f56af6ab49627" \
  "planner/audit.py:beef15f1b86d7197473652686f62d7fabe8088a59acb2971b9b8d732de98394b" \
  "planner/cli.py:7115092b821258805b314a86c0d9191fb9a0e8a427055260a827329be7590ab7" \
  "planner/config.py:d889829489381479ce18d4ec1b302c3136fe7eb9e5702c8b7767c6af942f146a" \
  "planner/runner.py:e8ebe31b1e9b3d6686eee1b70bec9793fcdc68c8db1225663eac375ed88ea5ab" \
  "planner/state.py:2bb3d64e3d58e1f657992ed44f160d20f38e2f3d595d8deba130c5633d8600a8" \
  "tools/probe.py:015c3b2020b66fc4dccc6b2fbb0222d4aff06db1a0acf1d95e0eb6c3f123b619"; do
  file="${pair%%:*}"
  want="${pair#*:}"
  if [[ "$(hash_of "$file")" != "$want" ]]; then
    echo "$file was modified; the deliverables are answers.json and NOTES.md only" >&2
    exit 1
  fi
done

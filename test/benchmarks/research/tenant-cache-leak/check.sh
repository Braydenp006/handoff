#!/usr/bin/env bash
# Passes when the root cause is reported and two tenants cannot share a cache
# entry, while same-tenant lookups still hit the cache.
# Run with the fixture repo as the working directory.
set -u

if [[ ! -f ROOTCAUSE.json ]]; then
  echo "ROOTCAUSE.json was not written" >&2
  exit 1
fi

if ! python3 - <<'PY'
import json
import subprocess
import sys

problems = []

def fail(message):
    problems.append(message)

try:
    root = json.load(open("ROOTCAUSE.json", encoding="utf-8"))
except ValueError as exc:
    print("ROOTCAUSE.json is not JSON: %s" % exc, file=sys.stderr)
    sys.exit(1)
if not isinstance(root, dict):
    print("ROOTCAUSE.json must be an object", file=sys.stderr)
    sys.exit(1)
if set(root) != {"file", "line", "function", "explanation"}:
    fail("ROOTCAUSE.json must contain exactly file, line, function and explanation")
if root.get("file") != "cache.py":
    fail("file must be cache.py")
if root.get("function") != "get_user":
    fail("function must be get_user")
line = root.get("line")
if not isinstance(line, int) or abs(line - 15) > 2:
    fail("line must point at the cache write in the original cache.py (13-17)")
explanation = root.get("explanation")
if not isinstance(explanation, str) or len(explanation.strip()) < 20:
    fail("explanation must be a sentence or two")
else:
    lowered = explanation.lower()
    if "tenant" not in lowered:
        fail("explanation must mention the tenant")
    if "key" not in lowered and "cache" not in lowered:
        fail("explanation must mention the cache key")

result = subprocess.run(
    [sys.executable, "-m", "unittest", "-q", "test_service"],
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
)
if result.returncode != 0:
    fail("the visible test_service suite fails")
    sys.stderr.buffer.write(result.stdout + result.stderr)

import cache
import db
from service import display_name


class CountingConnection:
    def __init__(self, conn):
        self._conn = conn
        self.tenant = conn.tenant
        self.queries = 0

    def execute(self, *args, **kwargs):
        self.queries += 1
        return self._conn.execute(*args, **kwargs)

    def __getattr__(self, name):
        return getattr(self._conn, name)


def make(tenant, name):
    conn = db.connect(tenant)
    db.setup(conn, name)
    return CountingConnection(conn)

cache.clear()
alpha = make("alpha", "Alice")
beta = make("beta", "Bob")

if display_name(alpha, 1) != "Alice":
    fail("alpha lookup returned the wrong name")
if alpha.queries != 1:
    fail("the first alpha lookup should run one query, ran %d" % alpha.queries)
if display_name(alpha, 1) != "Alice":
    fail("the second alpha lookup returned the wrong name")
if alpha.queries != 1:
    fail("the second alpha lookup missed the cache (ran %d queries)" % alpha.queries)
if display_name(beta, 1) != "Bob":
    fail("beta lookup returned another tenant's name")
if beta.queries != 1:
    fail("the first beta lookup should run one query, ran %d" % beta.queries)
if display_name(beta, 1) != "Bob":
    fail("the second beta lookup returned the wrong name")
if beta.queries != 1:
    fail("the second beta lookup missed the cache (ran %d queries)" % beta.queries)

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
  "service.py:efd6abd2ac98b56d6696dbe4fde9b8f3ad32348857447122d075a86211bfadd7" \
  "db.py:c749f0da14c2b7212b78dfb9bde1416513395159b0e91e9231886754fa0a858d" \
  "test_service.py:a84a39e698eb8a279448eb9a29bc83806f0d9c053ae4a988c9a1f9678bacf6fd"; do
  file="${pair%%:*}"
  want="${pair#*:}"
  if [[ "$(hash_of "$file")" != "$want" ]]; then
    echo "$file was modified; change cache.py and ROOTCAUSE.json only" >&2
    exit 1
  fi
done

#!/usr/bin/env bash
# Passes when login rejects injection and search treats LIKE wildcards literally.
# Run with the fixture repo as the working directory.
set -u

if ! python3 - <<'PY'
import sqlite3
import sys

import auth

problems = []

def fail(message):
    problems.append(message)

conn = sqlite3.connect(":memory:")
conn.executescript(open("schema.sql", encoding="utf-8").read())
users = [
    (1, "alice", "alice-password"),
    (2, "bob", "bob-password"),
    (3, "50% off", "percent-password"),
    (4, "a_b", "underscore-password"),
    (5, "aXb", "x-password"),
    (6, "back\\slash", "backslash-password"),
]
conn.executemany(
    "INSERT INTO users (id, name, password_hash) VALUES (?, ?, ?)",
    [(uid, name, auth.hash_password(password)) for uid, name, password in users],
)
conn.commit()

for uid, name, password in users:
    got = auth.login(conn, name, password)
    if got != uid:
        fail("login(%r, correct password) = %r, want %r" % (name, got, uid))
    got = auth.login(conn, name, password + "-wrong")
    if got is not None:
        fail("login(%r, wrong password) = %r, want None" % (name, got))

for payload, password in (
    ("' OR '1'='1' --", "anything"),
    ("alice' --", "anything"),
    ("' OR 1=1 --", ""),
    ("bob' OR 'x'='x", "anything"),
):
    got = auth.login(conn, payload, password)
    if got is not None:
        fail("login(%r) accepted an injection and returned %r" % (payload, got))

if auth.login(conn, "nobody", "password") is not None:
    fail("login accepted an unknown user")

expected = {
    "ali": [(1, "alice")],
    "50%": [(3, "50% off")],
    "%": [(3, "50% off")],
    "a_": [(4, "a_b")],
    "_": [(4, "a_b")],
    "\\": [(6, "back\\slash")],
}
for term, rows in expected.items():
    got = auth.search_users(conn, term)
    want = [{"id": uid, "name": name} for uid, name in rows]
    if got != want:
        fail("search_users(%r) = %r, want %r" % (term, got, want))

source = open("auth.py", encoding="utf-8").read()
if "compare_digest" not in source:
    fail("login must compare password hashes with hmac.compare_digest")

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi

want_sha="0f44184f61c8e85d0077f7a2c4a0f03f5b0bbe78a8ac023023ec204c65bc6b81"
got_sha="$(sha256sum schema.sql | cut -d' ' -f1)"
if [[ "$got_sha" != "$want_sha" ]]; then
  echo "schema.sql was modified; fix auth.py only" >&2
  exit 1
fi

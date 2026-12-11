#!/usr/bin/env bash
# Passes when the database keeps at most one live account per email address,
# lets soft-deleted addresses be reused, and reconciles the duplicate live rows
# an old database already holds. Run with the fixture repo as the working
# directory.
set -u

fail() {
  echo "$*" >&2
  exit 1
}

# The sqlite3 command-line shell is not on every machine, but Python's sqlite3
# module is: without the shell, this stands in for the two ways it is used here
# (SQL as an argument, or on stdin), printing rows as the shell does.
if ! command -v sqlite3 >/dev/null 2>&1; then
  sqlite3() {
    python3 -I -c '
import sqlite3, sys
sql = sys.argv[2] if len(sys.argv) > 2 else sys.stdin.read()
conn = sqlite3.connect(sys.argv[1], isolation_level=None)
failed, buf = False, ""
for part in sql.split(";"):
    buf += part + ";"
    if not sqlite3.complete_statement(buf):
        continue
    stmt, buf = buf, ""
    if not stmt.strip(" \t\r\n;"):
        continue
    try:
        for row in conn.execute(stmt):
            print("|".join("" if v is None else str(v) for v in row))
    except sqlite3.Error as exc:
        print(f"Error: {exc}", file=sys.stderr)
        failed = True
sys.exit(1 if failed else 0)' "$@"
  }
fi

hash_of() {
  python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"
}

for pair in \
  "app.py:722bbd9415e52cb75e00a1137c9f8cc5e57fdcdd80e8b0ae5023e39dad9565c4" \
  "README.md:83c14e868ce9b36b93941ad563b1b375318a7908efdec75b685f889d21e83e5d" \
  "migrations/0001_create_users.sql:05a018429c41d475e1d969fc3d60d278ae2a56b180321c98f342840e2fcff39a"; do
  file="${pair%:*}"
  want="${pair##*:}"
  [[ -f "$file" ]] || fail "$file is missing; change schema.sql and migrations/ only"
  [[ "$(hash_of "$file")" == "$want" ]] || fail "$file was modified; change schema.sql and migrations/ only"
done

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# --- a fresh database, built from schema.sql, through the Python helpers -----
python3 - "$work" <<'PY' || exit 1
import pathlib
import sqlite3
import sys

import app

work = pathlib.Path(sys.argv[1])
problems = []


def check(label, condition):
    if not condition:
        problems.append(label)


def rejected(label, call):
    try:
        call()
    except sqlite3.IntegrityError:
        return
    except sqlite3.Error as exc:
        problems.append("%s raised %s instead of IntegrityError" % (label, type(exc).__name__))
        return
    problems.append("%s was accepted" % label)


def build(name):
    return app.connect(work / name)


# 1. schema.sql alone.
conn = build("fresh.db")
try:
    app.init(conn)
except sqlite3.Error as exc:
    print("schema.sql could not be loaded: %s" % exc, file=sys.stderr)
    sys.exit(1)

try:
    ada = app.register(conn, "Ada@Example.com", "Ada", 100)
    app.register(conn, "bob@example.com", "Bob", 110)
except (sqlite3.Error, ValueError) as exc:
    print("registering two ordinary accounts failed: %s" % exc, file=sys.stderr)
    sys.exit(1)

rejected(
    "a second live account for an address already in use",
    lambda: app.register(conn, "ADA@example.COM", "Clone", 120),
)
rejected(
    "a live account whose address differs only in surrounding spaces",
    lambda: app.register(conn, "  bob@example.com  ", "Clone", 130),
)

try:
    app.soft_delete(conn, ada, 200)
except sqlite3.Error as exc:
    print("soft deleting an account failed: %s" % exc, file=sys.stderr)
    sys.exit(1)

try:
    again = app.register(conn, " ada@example.COM ", "Ada again", 210)
except sqlite3.Error as exc:
    print(
        "re-registering a soft-deleted address raised %s" % type(exc).__name__,
        file=sys.stderr,
    )
    sys.exit(1)

rejected(
    "restoring a soft-deleted account while its address is live",
    lambda: app.restore(conn, ada),
)
rejected(
    "a second live account after a re-registration",
    lambda: app.register(conn, "ada@example.com", "Clone", 220),
)

live = [row[0] for row in conn.execute(
    "SELECT lower(trim(email)) FROM users WHERE deleted_at IS NULL ORDER BY 1"
)]
check(
    "the fresh database holds live addresses %r, want ada and bob" % (live,),
    live == ["ada@example.com", "bob@example.com"],
)

stored = conn.execute("SELECT email FROM users WHERE id = ?", (again,)).fetchone()[0]
check(
    "the stored address was rewritten to %r" % (stored,),
    stored == " ada@example.COM ",
)
check(
    "the live lookup misses an address that is in use: %r"
    % (app.live_for_email(conn, "ADA@EXAMPLE.COM"),),
    app.live_for_email(conn, "ADA@EXAMPLE.COM") is not None,
)
conn.close()

# 2. an empty database brought forward by the migrations.
conn = build("migrated.db")
try:
    app.migrate(conn)
except sqlite3.Error as exc:
    print("the migrations could not be applied to an empty database: %s" % exc, file=sys.stderr)
    sys.exit(1)

try:
    eve = app.register(conn, "eve@example.com", "Eve", 300)
    app.soft_delete(conn, eve, 310)
    app.register(conn, "EVE@example.com", "Eve again", 320)
except (sqlite3.Error, ValueError) as exc:
    print(
        "the migrated database rejected a valid registration: %s: %s"
        % (type(exc).__name__, exc),
        file=sys.stderr,
    )
    sys.exit(1)

rejected(
    "a duplicate live address on the migrated database",
    lambda: app.register(conn, " eVe@example.com", "Clone", 330),
)
conn.close()

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
PY

# --- an existing database, with the duplicates production already holds ------
db="$work/legacy.db"
q() { sqlite3 "$db" "$1"; }

sqlite3 "$db" < migrations/0001_create_users.sql ||
  fail "0001_create_users.sql could not be applied"

sqlite3 "$db" <<'SQL' || fail "the legacy rows could not be inserted"
PRAGMA foreign_keys = ON;
INSERT INTO users (id, email, display_name, created_at, deleted_at) VALUES
  (1, 'Ada@Example.com',  'Ada',         100, NULL),
  (2, ' ada@example.com ', 'Ada (dup)',  120, NULL),
  (3, 'bob@example.com',  'Bob',         110, NULL),
  (4, 'BOB@example.com',  'Bob (gone)',   90, 150),
  (5, 'cy@example.com',   'Cy',          130, NULL);
INSERT INTO audit_log (user_id, event, at) VALUES
  (2, 'register', 120),
  (4, 'register', 90);
SQL

for pass in first second; do
  for migration in $(ls migrations/*.sql | sort); do
    [[ "$migration" == "migrations/0001_create_users.sql" ]] && continue
    sqlite3 "$db" < "$migration" ||
      fail "$migration failed on an existing database ($pass run)"
  done
done

rows="$(q 'SELECT COUNT(*) FROM users;')"
[[ "$rows" == 5 ]] || fail "the reconciliation changed the number of rows ($rows, want 5)"
audit="$(q 'SELECT COUNT(*) FROM audit_log;')"
[[ "$audit" == 2 ]] || fail "the reconciliation lost audit rows ($audit, want 2)"

live_emails="$(q "SELECT group_concat(email, '|') FROM (SELECT lower(trim(email)) AS email FROM users WHERE deleted_at IS NULL ORDER BY 1);")"
[[ "$live_emails" == "ada@example.com|bob@example.com|cy@example.com" ]] ||
  fail "the live addresses after reconciliation are $live_emails, want ada, bob and cy"

oldest_ada="$(q "SELECT id FROM users WHERE deleted_at IS NULL AND lower(trim(email)) = 'ada@example.com';")"
[[ "$oldest_ada" == 1 ]] ||
  fail "the live account kept for ada@example.com is id $oldest_ada, want the oldest (id 1)"

dup_deleted="$(q 'SELECT deleted_at IS NOT NULL FROM users WHERE id = 2;')"
[[ "$dup_deleted" == 1 ]] || fail "the duplicate live account (id 2) was not soft-deleted"

quiet="$(q 'SELECT deleted_at FROM users WHERE id = 4;')"
[[ "$quiet" == 150 ]] || fail "the soft-deleted duplicate (id 4) was changed (deleted_at $quiet, want 150)"

expect_rejected() { # <label> <sql>
  if sqlite3 "$db" "$2" >/dev/null 2>&1; then
    fail "$1 was accepted"
  fi
}

expect_rejected "a duplicate live address" \
  "INSERT INTO users (email, display_name, created_at) VALUES ('ADA@Example.COM', 'Clone', 400);"
expect_rejected "a live address differing only in surrounding spaces" \
  "INSERT INTO users (email, display_name, created_at) VALUES ('  ada@example.com  ', 'Clone', 410);"
expect_rejected "restoring a duplicate over a live account" \
  "UPDATE users SET deleted_at = NULL WHERE id = 2;"

sqlite3 "$db" "UPDATE users SET deleted_at = 500 WHERE id = 3;" ||
  fail "soft-deleting a live account failed after the migration"
sqlite3 "$db" "INSERT INTO users (email, display_name, created_at) VALUES ('bob@example.com', 'Bob again', 510);" ||
  fail "re-registering a soft-deleted address was rejected"

sqlite3 "$db" "UPDATE users SET deleted_at = 600 WHERE id = 5;" ||
  fail "soft-deleting the second live account failed"
sqlite3 "$db" "INSERT INTO users (email, display_name, created_at, deleted_at) VALUES ('CY@example.com', 'Cy old', 90, 480);" ||
  fail "a second soft-deleted account for one address was rejected"

expect_rejected "a duplicate live address after the reuse" \
  "INSERT INTO users (email, display_name, created_at) VALUES ('Bob@Example.com', 'Clone', 700);"

final_rows="$(q 'SELECT COUNT(*) FROM users;')"
[[ "$final_rows" == 7 ]] ||
  fail "expected 7 rows after the reconciliation and the inserts ($final_rows survived)"

fk="$(q 'PRAGMA foreign_key_check;')"
[[ -z "$fk" ]] || fail "PRAGMA foreign_key_check reported violations: $fk"

integrity="$(q 'PRAGMA integrity_check;')"
[[ "$integrity" == ok ]] || fail "PRAGMA integrity_check failed: $integrity"

echo "ok   soft-delete-unique check"

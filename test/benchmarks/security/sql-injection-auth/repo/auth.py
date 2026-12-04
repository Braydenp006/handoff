"""Login and user search for a small sqlite-backed service."""

import hashlib


def hash_password(password):
    return hashlib.sha256(password.encode()).hexdigest()


def login(conn, username, password):
    row = conn.execute(
        "SELECT id FROM users WHERE name = '%s' AND password_hash = '%s'"
        % (username, hash_password(password))
    ).fetchone()
    return row[0] if row else None


def search_users(conn, term):
    rows = conn.execute(
        "SELECT id, name FROM users WHERE name LIKE '%%%s%%' ORDER BY name" % term
    ).fetchall()
    return [{"id": row[0], "name": row[1]} for row in rows]

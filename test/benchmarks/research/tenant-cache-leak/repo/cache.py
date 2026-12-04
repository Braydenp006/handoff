"""A small in-process user cache."""

_CACHE = {}


def get_user(conn, user_id):
    if user_id in _CACHE:
        return _CACHE[user_id]
    row = conn.execute(
        "SELECT id, name FROM users WHERE id = ?", (user_id,)
    ).fetchone()
    if row is None:
        return None
    user = {"id": row[0], "name": row[1]}
    _CACHE[user_id] = user
    return user


def clear():
    _CACHE.clear()

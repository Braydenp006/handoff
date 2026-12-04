"""User-facing helpers."""

from cache import get_user


def display_name(conn, user_id):
    user = get_user(conn, user_id)
    return user["name"] if user else "unknown"

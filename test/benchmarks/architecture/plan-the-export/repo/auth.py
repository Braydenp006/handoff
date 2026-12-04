"""Authorization helpers."""


def require_admin(headers):
    if headers.get("X-Role") != "admin":
        raise PermissionError("admin only")

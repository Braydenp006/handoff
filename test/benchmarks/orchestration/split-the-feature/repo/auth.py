"""Who may do what. Protected: see README.md."""

ALLOWED = {
    "clerk": {"order"},
    "manager": {"order", "report"},
}


def can(user, action):
    return action in ALLOWED.get(user.get("role"), set())

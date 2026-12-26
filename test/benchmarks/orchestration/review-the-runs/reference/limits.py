"""How much a member may borrow."""

MOST = {"adult": 5, "child": 3, "staff": 20}


def allowed(member, loans):
    """May this member take one more book?"""
    if member.get("blocked"):
        return False
    mine = [l for l in loans if l["member"] == member["id"]]
    return len(mine) < MOST[member.get("kind", "adult")]

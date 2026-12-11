"""Upgrade and downgrade plans. The rules are in README.md."""

from errors import PlanError
from graph import ordered


def upgrade(migrations, applied, target=None):
    by_id = {m.id: m for m in migrations}
    for m in migrations:
        for d in m.depends_on:
            if d not in by_id:
                raise PlanError("unknown", m.id)
    if target is None:
        wanted = [m.id for m in migrations]
    else:
        wanted, todo = [], [target]
        while todo:
            n = todo.pop()
            if n not in wanted:
                wanted.append(n)
                todo.extend(by_id[n].depends_on)
    todo = [n for n in wanted if n not in applied]
    return ordered(todo, {n: by_id[n].depends_on for n in todo})


def downgrade(migrations, applied, target):
    keep = set(upgrade(migrations, [], target))
    return [n for n in reversed(applied) if n not in keep]

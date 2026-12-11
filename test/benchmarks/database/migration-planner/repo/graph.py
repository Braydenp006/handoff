"""Graph helpers: ordering and cycles."""

from errors import PlanError


def ordered(nodes, before):
    """Depth-first: every b in before[n] comes before n."""
    out, visiting, done = [], [], set()

    def visit(n):
        if n in done:
            return
        if n in visiting:
            raise PlanError("cycle", visiting[visiting.index(n):])
        visiting.append(n)
        for b in before[n]:
            if b in nodes:
                visit(b)
        visiting.pop()
        done.add(n)
        out.append(n)

    for n in nodes:
        visit(n)
    return out

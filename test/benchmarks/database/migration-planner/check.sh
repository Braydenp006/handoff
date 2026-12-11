#!/usr/bin/env bash
# Passes when migration.load, plan.upgrade and plan.downgrade follow README.md:
# the manifest syntax, tie order by plain string comparison, the error order
# and details, every id on a cycle, and irreversible migrations. Hand-picked
# cases, then 3,000 random graphs against a slow, obvious reference.
# Run with the fixture repo as the working directory.
set -u
set +e
output="$(timeout 60 python3 - <<'PY' 2>&1
import random
import sys

sys.path.insert(0, ".")
from errors import PlanError  # noqa: E402
import migration  # noqa: E402
import plan  # noqa: E402

problems = []


def outcome(fn):
    try:
        return ("ok", fn())
    except PlanError as exc:
        return ("error", exc.kind, exc.detail)
    except RecursionError:
        return ("RecursionError",)
    except Exception as exc:
        return ("crash", "%s: %s" % (type(exc).__name__, exc))


def as_tuples(ms):
    return [(m.id, tuple(m.depends_on), bool(m.irreversible)) for m in ms]


# --- the manifest
cases = [
    ("0001:\n0002: 0001\n", ("ok", [("0001", (), False), ("0002", ("0001",), False)])),
    ("  # a comment\n\n a :  \n b : a ,c \nc:!irreversible\n",
     ("ok", [("a", (), False), ("b", ("a", "c"), False), ("c", (), True)])),
    ("x: y   !irreversible  \n", ("ok", [("x", ("y",), True)])),
    ("x: y\n\nno colon here\n", ("error", "syntax", 3)),
    ("x: y,,z\n", ("error", "syntax", 1)),
    (": y\n", ("error", "syntax", 1)),
    ("x: y,\n", ("error", "syntax", 1)),
]
for text, want in cases:
    got = outcome(lambda: as_tuples(migration.load(text)))
    if got != want:
        problems.append("load(%r) gave %r, want %r" % (text, got, want))


# --- the reference
def ref(kind, ms, applied, target):
    ids = [m[0] for m in ms]
    dups = sorted({i for i in ids if ids.count(i) > 1})
    if dups:
        return ("error", "duplicate", dups[0])
    deps = {m[0]: list(m[1]) for m in ms}
    bad = sorted(m[0] for m in ms if any(d not in deps for d in m[1]))
    if bad:
        return ("error", "unknown", bad[0])
    if target is not None and target not in deps:
        return ("error", "unknown", target)

    def reach(start):
        seen, todo = set(), list(deps[start])
        while todo:
            n = todo.pop()
            if n not in seen:
                seen.add(n)
                todo.extend(deps[n])
        return seen

    cyc = sorted(i for i in deps if i in reach(i))
    if cyc:
        return ("error", "cycle", cyc)
    app = set(applied)
    wrong = sorted(a for a in app if a not in deps or any(d not in app for d in deps[a]))
    if wrong:
        return ("error", "inconsistent", wrong[0])
    if kind == "up":
        want = set(deps) if target is None else reach(target) | {target}
        todo, out = want - app, []
        while todo:
            n = min(x for x in todo if not any(d in todo for d in deps[x]))
            out.append(n)
            todo.discard(n)
        return ("ok", out)
    above = {i for i in deps if target in reach(i)} & app
    stuck = sorted(i for i in above if [m for m in ms if m[0] == i][0][2])
    if stuck:
        return ("error", "irreversible", stuck[0])
    todo, out = set(above), []
    while todo:
        n = max(x for x in todo if not any(x in deps[y] for y in todo))
        out.append(n)
        todo.discard(n)
    return ("ok", out)


def objs(ms):
    return [migration.Migration(i, d, irr) for i, d, irr in ms]


def compare(label, kind, ms, applied, target):
    want = ref(kind, ms, applied, target)
    if kind == "up":
        got = outcome(lambda: plan.upgrade(objs(ms), list(applied), target))
    else:
        got = outcome(lambda: plan.downgrade(objs(ms), list(applied), target))
    if got != want:
        problems.append("%s: %s(%r, applied=%r, target=%r) gave %r, want %r"
                        % (label, "upgrade" if kind == "up" else "downgrade", ms, sorted(applied), target, got, want))


# --- hand-picked
D = [("b10", (), False), ("b9", (), False), ("a", (), False), ("c", ("b9",), False)]
compare("ties use plain string order", "up", D, [], None)
compare("target pulls in its dependencies only", "up", D + [("d", ("c", "b10"), False), ("e", (), False)], ["b9"], "d")
compare("downgrade reverts dependents, largest first", "down",
        [("1", (), False), ("2", ("1",), False), ("3", ("1",), False), ("4", ("2", "3"), False), ("5", (), False)],
        ["1", "2", "3", "4", "5"], "1")
compare("downgrade skips what is not applied", "down",
        [("1", (), False), ("2", ("1",), False), ("3", ("2",), False)], ["1", "2"], "1")
compare("irreversible blocks the whole plan", "down",
        [("1", (), False), ("2", ("1",), True), ("3", ("2",), True)], ["1", "2", "3"], "1")
compare("irreversible above the target only", "down",
        [("1", (), True), ("2", ("1",), False)], ["1", "2"], "1")
compare("self dependency is a cycle", "up", [("a", ("a",), False), ("b", (), False)], [], None)
compare("every id on any cycle, not one path", "up",
        [("a", ("b",), False), ("b", ("c",), False), ("c", ("a",), False), ("d", ("a",), False),
         ("x", ("y",), False), ("y", ("x",), False)], [], None)
compare("a cycle outside the target still fails", "up",
        [("a", (), False), ("x", ("y",), False), ("y", ("x",), False)], [], "a")
compare("duplicate before unknown", "up", [("a", ("zz",), False), ("b", (), False), ("b", (), False)], [], None)
compare("unknown before cycle", "up", [("a", ("a",), False), ("b", ("zz",), False)], [], None)
compare("unknown target", "up", [("a", (), False)], [], "q")
compare("cycle before inconsistent", "up", [("a", ("a",), False), ("b", (), False)], ["zz"], None)
compare("applied id that is not a migration", "up", [("a", (), False)], ["a", "ghost"], None)
compare("applied without its dependency", "up", [("a", (), False), ("b", ("a",), False)], ["b"], None)
long_chain = [("n%05d" % i, ("n%05d" % (i - 1),) if i else (), False) for i in range(3000)]
compare("a chain of 3,000", "up", long_chain, [], None)
compare("a cycle of 3,000", "up", long_chain[1:] + [("n00000", ("n02999",), False)], [], None)

# --- random graphs
rng = random.Random(7)
POOL = ["a", "b", "b10", "b9", "c", "m1", "m10", "m2", "x", "y", "z"]
for n in range(3000):
    size = rng.randint(1, 8)
    ids = rng.sample(POOL, size)
    if rng.random() < 0.05:
        ids.append(rng.choice(ids))
    ms = []
    for pos, i in enumerate(ids):
        earlier = ids[:pos]
        deps = rng.sample(earlier, rng.randint(0, min(3, len(earlier)))) if earlier else []
        if rng.random() < 0.06:
            deps.append(rng.choice(ids))
        if rng.random() < 0.03:
            deps.append("ghost")
        ms.append((i, tuple(deps), rng.random() < 0.15))
    rng.shuffle(ms)
    known = [m[0] for m in ms]
    applied = set()
    for m in sorted(ms, key=lambda m: ids.index(m[0])):
        if rng.random() < 0.5 and all(d in applied for d in m[1]):
            applied.add(m[0])
    if rng.random() < 0.05:
        applied.add(rng.choice(known + ["ghost"]))
    kind = rng.choice(["up", "down"])
    target = rng.choice(known) if kind == "down" or rng.random() < 0.6 else None
    compare("random graph %d" % n, kind, ms, applied, target)
    if len(problems) > 8:
        break

if problems:
    print("\n".join(p[:600] for p in problems[:8]), file=sys.stderr)
    sys.exit(1)
PY
)"
rc=$?
if [[ $rc -eq 124 ]]; then echo "the check did not finish within 60 seconds" >&2; exit 1; fi
if [[ $rc -ne 0 ]]; then printf '%s\n' "$output" >&2; exit 1; fi

"""Replay generated cases on the engine in the current directory.

python3 -I replay.py <repo> <cases.json[.gz]>  -> prints problems, exit 1 if any
sqlite3 is blocked, so the engine has to compute every answer itself.
"""

import gzip
import json
import sys

sys.modules["sqlite3"] = None
sys.modules["_sqlite3"] = None
sys.setrecursionlimit(1000)


def untag(t):
    if t is None:
        return None
    k, s = t
    if k == "i":
        return int(s)
    if k == "r":
        return float.fromhex(s)
    return s


def tag(v):
    if v is None:
        return None
    if type(v) is bool:
        return ["bool", str(v)]
    if type(v) is int:
        return ["i", str(v)]
    if type(v) is float:
        return ["r", v.hex()]
    if type(v) is str:
        return ["t", v]
    return ["?", repr(v)]


def show(rows, n=6):
    s = json.dumps(rows[:n])
    return s if len(s) < 600 else s[:600] + "..."


def main():
    sys.path.insert(0, sys.argv[1])
    from minisql import Database, SqlError
    path = sys.argv[2]
    data = json.load(gzip.open(path, "rt") if path.endswith(".gz") else open(path))
    problems = 0
    total = 0
    for wi, world in enumerate(data["worlds"]):
        db = Database()
        for t in world["tables"]:
            db.create_table(t["name"], [tuple(c) for c in t["cols"]])
            db.insert(t["name"], [tuple(untag(v) for v in r) for r in t["rows"]])
        for case in world["cases"]:
            total += 1
            sql = case["sql"]
            try:
                got = db.query(sql)
                err = None
            except SqlError as e:
                got, err = None, e
            except Exception as e:  # noqa: BLE001 - any crash is a wrong answer
                got, err = None, e
            bad = None
            if case["mode"] == "error":
                if not isinstance(err, SqlError):
                    bad = "expected SqlError, got %s" % (repr(err) if err else show([[tag(v) for v in r] for r in got]))
            elif err is not None:
                bad = "raised %r" % (err,)
            elif not isinstance(got, list) or not all(isinstance(r, tuple) for r in got):
                bad = "query() must return a list of tuples"
            else:
                g = [[tag(v) for v in r] for r in got]
                want = case["rows"]
                if case["mode"] == "seq":
                    groups = case.get("groups") or [1] * len(want)
                    ok = len(g) == len(want)
                    i = 0
                    for n in groups:
                        if not ok:
                            break
                        ok = sorted(map(json.dumps, g[i:i + n])) == sorted(map(json.dumps, want[i:i + n]))
                        i += n
                    if not ok:
                        bad = "rows (in order) %s, want %s" % (show(g), show(want))
                else:
                    if sorted(map(json.dumps, g)) != sorted(map(json.dumps, want)):
                        bad = "rows %s, want %s (any order)" % (show(g), show(want))
            if bad:
                problems += 1
                if problems <= 15:
                    print("world %d: %s\n    %s" % (wi, sql, bad))
    print("%d of %d queries wrong" % (problems, total))
    sys.exit(1 if problems else 0)


main()

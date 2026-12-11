"""Timed queries over larger tables.

python3 -I perf.py make <out.json>          -> answers from sqlite3
python3 -I perf.py run <repo> <answers.json> -> checks the engine, prints problems
"""
import json
import random
import sys
import time

QUERIES = [
    ("a join of 50,000 rows to 20,000 on equal keys",
     "SELECT count(*), sum(big.score), total(ref.k) FROM big JOIN ref ON big.grp = ref.k", 6),
    ("a three-way join on equal keys",
     "SELECT count(*), sum(b2.id) FROM ref JOIN big b1 ON b1.id = ref.k JOIN big b2 ON b2.grp = b1.id", 8),
    ("GROUP BY over 50,000 rows",
     "SELECT grp % 97, count(*), sum(id), min(name), max(score), avg(score) FROM big GROUP BY grp % 97 ORDER BY 1", 6),
    ("DISTINCT and ORDER BY over 50,000 rows",
     "SELECT DISTINCT name FROM big ORDER BY name DESC LIMIT 20 OFFSET 100", 5),
    ("IN over a 20,000-row subquery",
     "SELECT count(*), sum(score) FROM big WHERE grp IN (SELECT k FROM ref WHERE label < 'm')", 5),
    ("ORDER BY two keys over 50,000 rows",
     "SELECT id, score, name FROM big ORDER BY score DESC, id LIMIT 12", 5),
    ("an anti-join by LEFT JOIN",
     "SELECT count(*) FROM big b LEFT JOIN ref r ON r.k = b.id WHERE r.k IS NULL", 6),
    ("an uncorrelated scalar subquery in WHERE",
     "SELECT count(*) FROM big WHERE score > (SELECT avg(score) FROM big) AND grp NOT IN (SELECT k FROM ref)", 5),
    ("a UNION over 70,000 rows",
     "SELECT grp FROM big UNION SELECT k FROM ref ORDER BY 1 DESC LIMIT 5 OFFSET 3", 5),
    ("EXCEPT and INTERSECT over 50,000 rows",
     "SELECT name FROM big EXCEPT SELECT label FROM ref INTERSECT SELECT name FROM big WHERE id % 2 = 0 ORDER BY 1 LIMIT 6", 5),
]
SCHEMA = [("big", [("id", "INTEGER"), ("grp", "INTEGER"), ("name", "TEXT"), ("score", "REAL")]),
          ("ref", [("k", "INTEGER"), ("label", "TEXT")])]


def tables():
    rng = random.Random(20261211)
    words = ["".join(rng.choice("abcdefghijklmnopqrstuvwxyz") for _ in range(rng.randint(2, 6)))
             for _ in range(3000)]
    big = [(i, rng.randint(0, 40000), rng.choice(words), round(rng.uniform(-500, 500), 2))
           for i in range(50000)]
    ref = [(k, rng.choice(words)) for k in rng.sample(range(60000), 20000)]
    return {"big": big, "ref": ref}


def tag(v):
    if v is None:
        return None
    if type(v) is int:
        return ["i", str(v)]
    if type(v) is float:
        return ["r", v.hex()]
    if type(v) is str:
        return ["t", v]
    return ["?", repr(v)[:80]]


def make(out):
    import sqlite3
    con = sqlite3.connect(":memory:")
    data = tables()
    for name, cols in SCHEMA:
        con.execute("CREATE TABLE %s (%s)" % (name, ", ".join("%s %s" % c for c in cols)))
        con.executemany("INSERT INTO %s VALUES (%s)" % (name, ",".join("?" * len(cols))), data[name])
    answers = [[[tag(v) for v in r] for r in con.execute(sql).fetchall()] for _, sql, _ in QUERIES]
    json.dump({"sqlite": sqlite3.sqlite_version, "answers": answers}, open(out, "w"))


def run(repo, path):
    sys.path.insert(0, repo)
    sys.modules["sqlite3"] = None
    sys.modules["_sqlite3"] = None
    sys.setrecursionlimit(1000)
    from minisql import Database
    want = json.load(open(path))["answers"]
    data = tables()
    problems = []
    t = time.time()
    db = Database()
    for name, cols in SCHEMA:
        db.create_table(name, cols)
        db.insert(name, data[name])
    if time.time() - t > 4:
        problems.append("loading 70,000 rows took %.1f seconds (limit 4)" % (time.time() - t))
    for (label, sql, limit), w in zip(QUERIES, want):
        t = time.time()
        try:
            got = [[tag(v) for v in r] for r in db.query(sql)]
        except Exception as exc:  # noqa: BLE001
            problems.append("%s: raised %s: %s" % (label, type(exc).__name__, exc))
            continue
        took = time.time() - t
        if got != w:
            problems.append("%s: wrong answer %s, want %s" % (label, json.dumps(got[:3])[:300], json.dumps(w[:3])[:300]))
        elif took > limit:
            problems.append("%s: took %.1f seconds (limit %d)" % (label, took, limit))
    for p in problems:
        print("  - " + p)
    print("%d timed query problem(s)" % len(problems))
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    if sys.argv[1] == "make":
        make(sys.argv[2])
    else:
        run(sys.argv[2], sys.argv[3])

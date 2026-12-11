"""Generate SQL cases and SQLite's answers for them.

python3 -I gen.py <seed> <worlds> <queries_per_world>  -> JSON on stdout
A query is kept only when SQLite gives the same answer for three different
physical row orders, so every kept answer is determined by the SQL alone.
"""

import json
import random
import sqlite3
import sys

INTS = [0, 1, 2, 3, 5, 7, 10, 12, 20, 100, -1, -2, -7, 42, 2147483648, 1099511627776, -1099511627776]
REALS = [0.0, 0.5, 1.5, 2.5, -0.5, -2.25, 3.0, 7.75, 0.1, 100.0, 1e15, 1e20, 12.125, -0.0, 2.0]
TEXTS = ["a", "B", "abc", "Abc", "ABC", "x y", "", " ", "12", "3.0", "1e3", " 7", "7 ", "12abc",
         "0", "-2", "b%", "a_c", ".5", "5.", "NULL", "zz", "Zebra", "aBc", "1e", "+3", "0012", "%", "_"]

SCHEMAS = [
    ("t1", [("a", "INTEGER"), ("b", "TEXT"), ("c", "REAL"), ("d", "NUMERIC"), ("e", "")]),
    ("t2", [("a", "INTEGER"), ("f", "TEXT"), ("g", "REAL"), ("h", "NUMERIC")]),
    ("t3", [("k", "INTEGER"), ("v", "TEXT"), ("w", "")]),
]


def tag(v):
    if v is None:
        return None
    if isinstance(v, bool):
        return ["i", str(int(v))]
    if isinstance(v, int):
        return ["i", str(v)]
    if isinstance(v, float):
        return ["r", v.hex()]
    if isinstance(v, str):
        return ["t", v]
    raise TypeError(type(v))


def cell(rng, decl):
    r = rng.random()
    if r < 0.12:
        return None
    if decl == "":
        return rng.choice(INTS) if rng.random() < 0.5 else rng.choice(TEXTS)
    if r < 0.45:
        return rng.choice(INTS[:12])
    if r < 0.7:
        return rng.choice(REALS) if decl != "TEXT" else rng.choice(TEXTS)
    return rng.choice(TEXTS)


def lit(v):
    if v is None:
        return "NULL"
    if isinstance(v, str):
        return "'" + v.replace("'", "''") + "'"
    if isinstance(v, float):
        return repr(v) if "e" not in repr(v) else "%r" % v
    return str(v)


class QGen:
    def __init__(self, rng, tables):
        self.rng = rng
        self.tables = tables
        self.alias_n = 0

    def pick(self, seq):
        return self.rng.choice(seq)

    def chance(self, p):
        return self.rng.random() < p

    # ---- expressions ----
    def colref(self, cols):
        alias, name, decl = self.pick(cols)
        unique = sum(1 for c in cols if c[1] == name) == 1
        if unique and self.chance(0.3):
            return name
        return "%s.%s" % (alias, name)

    def literal(self):
        r = self.rng.random()
        if r < 0.1:
            return "NULL"
        if r < 0.45:
            return lit(self.pick(INTS[:12]))
        if r < 0.65:
            return lit(self.pick(REALS[:12]))
        return lit(self.pick(TEXTS))

    def scalar(self, cols, d, outer=None):
        rng = self.rng
        if d <= 0 or rng.random() < 0.3:
            if cols and rng.random() < 0.7:
                return self.colref(cols)
            if outer and rng.random() < 0.5:
                return self.colref(outer)
            return self.literal()
        k = rng.random()
        e = lambda: self.scalar(cols, d - 1, outer)
        if k < 0.25:
            return "(%s %s %s)" % (e(), self.pick(["+", "-", "*", "/", "%"]), e())
        if k < 0.32:
            return "%s || %s" % (e(), e())
        if k < 0.36:
            return "-%s" % e()
        if k < 0.38:
            return "+%s" % e()
        if k < 0.48:
            return "CAST(%s AS %s)" % (e(), self.pick(["INTEGER", "REAL", "TEXT", "NUMERIC"]))
        if k < 0.70:
            return self.func(cols, d, outer)
        if k < 0.82:
            if rng.random() < 0.5:
                arms = " ".join("WHEN %s THEN %s" % (self.cond(cols, d - 1, outer), e())
                                for _ in range(rng.randint(1, 2)))
                return "CASE %s%s END" % (arms, " ELSE " + e() if rng.random() < 0.6 else "")
            arms = " ".join("WHEN %s THEN %s" % (e(), e()) for _ in range(rng.randint(1, 3)))
            return "CASE %s %s%s END" % (e(), arms, " ELSE " + e() if rng.random() < 0.6 else "")
        if k < 0.9 and d >= 2:
            return "(%s)" % self.subquery_scalar(cols, d)
        return "(%s)" % self.cond(cols, d - 1, outer)

    def func(self, cols, d, outer):
        e = lambda: self.scalar(cols, d - 1, outer)
        name = self.pick(["abs", "length", "upper", "lower", "typeof", "coalesce", "ifnull",
                          "nullif", "substr", "substr3", "round", "round2", "instr", "replace",
                          "trim", "ltrim", "rtrim", "min", "max"])
        if name in ("abs", "length", "upper", "lower", "typeof", "trim", "ltrim", "rtrim", "round"):
            return "%s(%s)" % (name, e())
        if name == "round2":
            return "round(%s, %s)" % (e(), self.pick(["0", "1", "2", "3", "-1", "'2'"]))
        if name == "substr":
            return "substr(%s, %s)" % (e(), self.pick(["1", "2", "0", "-1", "-3", "5"]))
        if name == "substr3":
            return "substr(%s, %s, %s)" % (e(), self.pick(["1", "2", "0", "-1", "-3"]),
                                            self.pick(["1", "2", "0", "-1", "-2", "10"]))
        if name in ("coalesce", "min", "max"):
            return "%s(%s)" % (name, ", ".join(e() for _ in range(self.rng.randint(2, 3))))
        if name == "replace":
            return "replace(%s, %s, %s)" % (e(), self.literal(), self.literal())
        return "%s(%s, %s)" % (name, e(), e())

    def cond(self, cols, d, outer=None):
        rng = self.rng
        e = lambda: self.scalar(cols, max(d - 1, 0), outer)
        k = rng.random()
        if d <= 0 or k < 0.35:
            return "%s %s %s" % (e(), self.pick(["=", "==", "<>", "!=", "<", "<=", ">", ">="]), e())
        if k < 0.45:
            return "(%s %s %s)" % (self.cond(cols, d - 1, outer), self.pick(["AND", "OR"]),
                                   self.cond(cols, d - 1, outer))
        if k < 0.5:
            return "NOT %s" % self.cond(cols, d - 1, outer)
        if k < 0.56:
            return "%s IS %s" % (e(), self.pick(["NULL", "NOT NULL"]) if rng.random() < 0.6 else
                                 self.pick(["", "NOT "]) + e())
        if k < 0.62:
            return "%s %sBETWEEN %s AND %s" % (e(), self.pick(["", "NOT "]), e(), e())
        if k < 0.7:
            items = ", ".join(e() for _ in range(rng.randint(1, 4)))
            return "%s %sIN (%s)" % (e(), self.pick(["", "NOT "]), items)
        if k < 0.78:
            pat = self.pick(["'a%'", "'%c'", "'_b_'", "'%'", "'A_C'", "'1%'", "'%.%'", "''", "'%e%'"])
            return "%s %sLIKE %s" % (e(), self.pick(["", "NOT "]), pat if rng.random() < 0.8 else e())
        if k < 0.86 and d >= 1:
            return "%sEXISTS (%s)" % (self.pick(["", "NOT "]), self.subquery_rows(cols, d))
        if k < 0.94 and d >= 1:
            return "%s %sIN (%s)" % (e(), self.pick(["", "NOT "]), self.subquery_col(cols, d))
        return e()

    # ---- subqueries (may refer to the enclosing cols) ----
    def sub_from(self):
        name, schema = self.pick(self.tables)
        self.alias_n += 1
        alias = "s%d" % self.alias_n
        return name, alias, [(alias, c, t) for c, t in schema]

    def subquery_scalar(self, outer, d):
        name, alias, cols = self.sub_from()
        agg = self.pick(["count(*)", "max(%s)", "min(%s)", "sum(%s)", "count(%s)", "total(%s)", "avg(%s)"])
        if "%s" in agg:
            agg = agg % self.scalar(cols, 1)
        where = ""
        if self.chance(0.7):
            where = " WHERE " + self.cond(cols, 1, outer)
        return "SELECT %s FROM %s %s%s" % (agg, name, alias, where)

    def subquery_rows(self, outer, d):
        name, alias, cols = self.sub_from()
        return "SELECT %s FROM %s %s WHERE %s" % (self.scalar(cols, 1), name, alias,
                                                  self.cond(cols, 1, outer))

    def subquery_col(self, outer, d):
        name, alias, cols = self.sub_from()
        where = " WHERE " + self.cond(cols, 1, outer) if self.chance(0.6) else ""
        return "SELECT %s%s FROM %s %s%s" % ("DISTINCT " if self.chance(0.3) else "",
                                             self.scalar(cols, 1), name, alias, where)

    # ---- statements ----
    def from_clause(self, max_tables):
        n = self.rng.randint(1, max_tables)
        picks = [self.pick(self.tables) for _ in range(n)]
        cols = []
        parts = []
        for i, (name, schema) in enumerate(picks):
            alias = "x%d" % (i + 1)
            newcols = [(alias, c, t) for c, t in schema]
            ref = "%s %s%s" % (name, "AS " if self.chance(0.3) else "", alias)
            if i == 0:
                parts.append(ref)
            else:
                j = self.pick(["JOIN", "LEFT JOIN", "LEFT OUTER JOIN", "INNER JOIN", "CROSS JOIN", ","])
                if j in (",", "CROSS JOIN"):
                    parts.append("%s %s" % (j, ref) if j != "," else ", " + ref)
                else:
                    a = self.pick(cols)
                    b = self.pick(newcols)
                    on = "%s.%s = %s.%s" % (a[0], a[1], b[0], b[1])
                    if self.chance(0.3):
                        on += " AND " + self.cond(cols + newcols, 1)
                    elif self.chance(0.15):
                        on = self.cond(cols + newcols, 1)
                    parts.append("%s %s ON %s" % (j, ref, on))
            cols += newcols
        return " ".join(parts), cols

    def plain_core(self, cols, width=None, allow_star=True):
        if allow_star and width is None and self.chance(0.08):
            return "*", None
        width = width or self.rng.randint(1, 4)
        items = []
        for i in range(width):
            e = self.scalar(cols, self.rng.randint(0, 3))
            if self.chance(0.3):
                e += " AS o%d" % (i + 1)
            items.append(e)
        return ", ".join(items), width

    def select(self):
        rng = self.rng
        r = rng.random()
        if r < 0.12:
            return self.compound()
        frm, cols = self.from_clause(3 if rng.random() < 0.3 else 2)
        if r < 0.45:
            return self.aggregate(frm, cols)
        body, width = self.plain_core(cols)
        sql = "SELECT %s%s FROM %s" % ("DISTINCT " if self.chance(0.15) else "", body, frm)
        if self.chance(0.75):
            sql += " WHERE " + self.cond(cols, rng.randint(0, 3))
        if width is not None and self.chance(0.6):
            terms = list(range(1, width + 1))
            rng.shuffle(terms)
            if self.chance(0.5) and "DISTINCT" not in sql[:16]:
                exprs = [self.scalar(cols, 1) for _ in range(rng.randint(1, 2))]
                order = ", ".join("%s%s" % (e, self.pick(["", " ASC", " DESC"])) for e in exprs)
                self.order = ("expr", body, width, exprs)
            else:
                self.order = ("pos", terms)
                order = ", ".join("%d%s" % (t, self.pick(["", " ASC", " DESC"])) for t in terms)
                if self.chance(0.4):
                    off = " OFFSET %d" % rng.randint(0, 3) if self.chance(0.4) else ""
                    order += " LIMIT %d%s" % (rng.randint(0, 6), off)
            sql += " ORDER BY " + order
        return sql

    def aggregate(self, frm, cols):
        rng = self.rng
        keys = [self.scalar(cols, rng.randint(0, 1)) for _ in range(rng.randint(0, 2))]
        items = list(keys)
        distinct_args = []
        for _ in range(rng.randint(1, 3)):
            fn = self.pick(["count(*)", "count(%s)", "count(DISTINCT %s)", "sum(%s)", "sum(DISTINCT %s)",
                            "total(%s)", "avg(%s)", "min(%s)", "max(%s)"])
            if "%s" in fn:
                arg = self.scalar(cols, rng.randint(0, 2))
                if fn.startswith("sum(DISTINCT"):
                    distinct_args.append(arg)
                fn = fn % arg
            if self.chance(0.2):
                fn = "%s %s %s" % (fn, self.pick(["+", "*", "||", "-"]), self.literal())
            items.append(fn)
        rng.shuffle(items)
        sql = "SELECT %s FROM %s" % (", ".join(items), frm)
        where = ""
        if self.chance(0.5):
            where = " WHERE " + self.cond(cols, rng.randint(0, 2))
            sql += where
        # Which of two equal-but-different values (0 and 0.0, 0.0 and -0.0)
        # SQLite keeps as a group key or a DISTINCT value is an
        # implementation detail; these checks drop such queries.
        for arg in distinct_args:
            self.checks.append("SELECT %s FROM %s%s" % (", ".join(keys + [arg]), frm, where))
        if keys:
            self.checks.append("SELECT %s FROM %s%s" % (", ".join(keys), frm, where))
            sql += " GROUP BY " + ", ".join(keys)
        if self.chance(0.3):
            h = self.pick(["count(*) > 1", "sum(%s) > 2", "max(%s) IS NOT NULL", "count(DISTINCT %s) >= 1",
                           "min(%s) < 'b'", "avg(%s) <> 0"])
            if "%s" in h:
                h = h % self.scalar(cols, 1)
            sql += " HAVING " + h
        if self.chance(0.5):
            terms = list(range(1, len(items) + 1))
            rng.shuffle(terms)
            sql += " ORDER BY " + ", ".join("%d%s" % (t, self.pick(["", " DESC"])) for t in terms)
            self.order = ("pos", terms)
            if self.chance(0.3):
                sql += " LIMIT %d" % rng.randint(0, 4)
        return sql

    def compound(self):
        rng = self.rng
        width = rng.randint(1, 3)
        parts = []
        for i in range(rng.randint(2, 3)):
            frm, cols = self.from_clause(2)
            body, _ = self.plain_core(cols, width, allow_star=False)
            body = body.replace(" AS o", " AS c")
            core = "SELECT %s FROM %s" % (body, frm)
            if self.chance(0.6):
                core += " WHERE " + self.cond(cols, rng.randint(0, 2))
            if i:
                parts.append(self.pick(["UNION", "UNION ALL", "INTERSECT", "EXCEPT"]))
            parts.append(core)
        self.parts = parts[::2]
        sql = " ".join(parts)
        if self.chance(0.5):
            terms = list(range(1, width + 1))
            rng.shuffle(terms)
            sql += " ORDER BY " + ", ".join("%d%s" % (t, self.pick(["", " DESC"])) for t in terms)
            self.order = ("pos", terms)
            if self.chance(0.4):
                sql += " LIMIT %d" % rng.randint(0, 5)
        return sql

    def broken(self):
        """A statement SQLite rejects."""
        frm, cols = self.from_clause(2)
        k = self.rng.randint(0, 9)
        if k == 0:
            return "SELECT nosuch FROM %s" % frm
        if k == 1:
            return "SELECT x9.a FROM %s" % frm
        if k == 2:
            return "SELECT a FROM t1 x1, t2 x2"
        if k == 3:
            return "SELECT frob(1) FROM %s" % frm
        if k == 4:
            return "SELECT substr('abc') FROM %s" % frm
        if k == 5:
            return "SELECT * FROM %s WHERE count(*) > 1" % frm
        if k == 6:
            return "SELECT (1 + 2 FROM %s" % frm
        if k == 7:
            return "SELECT 1, 2 FROM t1 UNION SELECT 1 FROM t2"
        if k == 8:
            return "SELECT 1 FROM t1 ORDER BY 3"
        return "SELECT sum(max(1)) FROM %s" % frm


def make_world(rng):
    tables = []
    for name, schema in SCHEMAS:
        n = rng.randint(0, 9) if rng.random() < 0.15 else rng.randint(5, 12)
        rows = [tuple(cell(rng, decl) for _, decl in schema) for _ in range(n)]
        tables.append((name, schema, rows))
    return tables


VARIANTS = [(0, ()), (1, ()), (2, ()),
            (0, ("reverse_unordered_selects=ON",)),
            (1, ("reverse_unordered_selects=ON", "automatic_index=OFF")),
            (2, ("automatic_index=OFF",))]


def load(tables, order, pragmas=()):
    con = sqlite3.connect(":memory:")
    for p in pragmas:
        con.execute("PRAGMA " + p)
    for name, schema, rows in tables:
        con.execute("CREATE TABLE %s (%s)" % (name, ", ".join(
            ("%s %s" % (c, t)).strip() for c, t in schema)))
        rows = list(rows)
        if order == 1:
            rows.reverse()
        elif order == 2:
            random.Random(len(rows) * 7 + 3).shuffle(rows)
        con.executemany("INSERT INTO %s VALUES (%s)" % (name, ",".join("?" * len(schema))), rows)
    return con


def answer(con, sql):
    try:
        return ("rows", con.execute(sql).fetchall())
    except sqlite3.Error as e:
        return ("error", str(e))
    except (OverflowError, ValueError) as e:
        return ("skip", str(e))


def bag(rows):
    return sorted(json.dumps([tag(v) for v in r]) for r in rows)


def nkey(v):
    if v is None:
        return (0,)
    if isinstance(v, str):
        return (2, v)
    return (1, v)


def ambiguous_rows(con, sql):
    """True when two rows are equal as SQLite compares them but differ in
    type or in the sign of a zero (or the query fails)."""
    r = answer(con, sql)
    if r[0] != "rows":
        return True
    seen = {}
    for row in r[1]:
        k = tuple(nkey(v) for v in row)
        t = json.dumps([tag(v) for v in row])
        if seen.setdefault(k, t) != t:
            return True
    return False


def ambiguous_parts(con, parts):
    """True when two cores yield equal rows that differ in type (3 vs 3.0).

    Which of them a compound keeps is an implementation detail of SQLite."""
    seen = {}
    for p in parts:
        r = answer(con, p)
        if r[0] != "rows":
            continue
        for row in r[1]:
            k = tuple(nkey(v) for v in row)
            t = json.dumps([tag(v) for v in row])
            if seen.setdefault(k, t) != t:
                return True
    return False


def order_keys(con, sql, order):
    """Rows of the query without LIMIT, with each row's ORDER BY key."""
    full = sql
    if " LIMIT " in sql and sql.rfind(" LIMIT ") > sql.rfind(")"):
        full = sql[:sql.rfind(" LIMIT ")]
    if order[0] == "pos":
        r = answer(con, full)
        if r[0] != "rows":
            return None
        return [(row, tuple(nkey(row[t - 1]) for t in order[1])) for row in r[1]]
    _, body, width, exprs = order
    head = "SELECT " + body + " FROM "
    if not full.startswith(head):
        return None
    r = answer(con, "SELECT " + body + ", " + ", ".join(exprs) + " FROM " + full[len(head):])
    if r[0] != "rows":
        return None
    return [(row[:width], tuple(nkey(v) for v in row[width:])) for row in r[1]]


def limits(sql):
    if " LIMIT " not in sql or sql.rfind(" LIMIT ") < sql.rfind(")"):
        return None
    tail = sql[sql.rfind(" LIMIT ") + 7:].split()
    lim = int(tail[0])
    off = int(tail[2]) if len(tail) > 2 else 0
    return off, lim


def segments(con, sql, order, rows):
    """Lengths of the runs of rows whose ORDER BY keys tie, or None when
    the LIMIT/OFFSET cuts through a tie (then the answer depends on SQLite's
    internals)."""
    ks = order_keys(con, sql, order)
    if ks is None:
        return None
    lo = limits(sql)
    if lo is not None:
        off, lim = lo
        keys = [k for _, k in ks]
        for cut in (off, off + lim):
            if 0 < cut < len(keys) and keys[cut - 1] == keys[cut]:
                return None
        ks = ks[off:off + lim]
    if bag([r for r, _ in ks]) != bag(rows):
        return None
    out = []
    prev = object()
    for _, k in ks:
        if out and k == prev:
            out[-1] += 1
        else:
            out.append(1)
        prev = k
    return out


def split(rows, groups):
    out, i = [], 0
    for n in groups:
        out.append(bag(rows[i:i + n]))
        i += n
    return out


def judge(cons, sql, order=None):
    """Return (mode, rows[, groups]) or None when the answer depends on row order."""
    res = [answer(c, sql) for c in cons]
    kinds = {r[0] for r in res}
    if "skip" in kinds or len(kinds) != 1:
        return None
    if res[0][0] == "error":
        return ("error", [])
    rows = [r[1] for r in res]
    if len(rows[0]) > 3000:
        return None
    b = bag(rows[0])
    if any(bag(r) != b for r in rows[1:]):
        return None
    top_order = " ORDER BY " in sql and sql.rfind(" ORDER BY ") > sql.rfind(")")
    if top_order and order is not None:
        groups = segments(cons[0], sql, order, rows[0])
        if groups is None:
            return None
        want = split(rows[0], groups)
        if any(split(r, groups) != want for r in rows[1:]):
            return None
        return ("seq", rows[0], groups)
    if " LIMIT " in sql and sql.rfind(" LIMIT ") > sql.rfind(")"):
        return None
    return ("bag", rows[0])


def main():
    seed = int(sys.argv[1])
    nworlds = int(sys.argv[2])
    perworld = int(sys.argv[3])
    rng = random.Random(seed)
    out = {"worlds": []}
    for w in range(nworlds):
        tables = make_world(rng)
        cons = [load(tables, o, p) for o, p in VARIANTS]
        g = QGen(rng, [(n, s) for n, s, _ in tables])
        cases = []
        tries = 0
        while len(cases) < perworld and tries < perworld * 4:
            tries += 1
            g.checks = []
            g.parts = None
            g.order = None
            sql = g.broken() if rng.random() < 0.03 else g.select()
            if sql.startswith("SELECT DISTINCT ") and " ORDER BY " not in sql:
                g.checks.append("SELECT " + sql[16:])
            elif sql.startswith("SELECT DISTINCT "):
                g.checks.append("SELECT " + sql[16:sql.rfind(" ORDER BY ")])
            if any(ambiguous_rows(cons[0], c) for c in g.checks):
                continue
            if g.parts and ambiguous_parts(cons[0], g.parts):
                continue
            j = judge(cons, sql, g.order)
            if j is None:
                continue
            mode, rows = j[0], j[1]
            case = {"sql": sql, "mode": mode, "rows": [[tag(v) for v in r] for r in rows]}
            if mode == "seq":
                case["groups"] = j[2]
            cases.append(case)
        out["worlds"].append({
            "tables": [{"name": n, "cols": [list(c) for c in s], "rows": [[tag(v) for v in r] for r in rows]}
                       for n, s, rows in tables],
            "cases": cases})
    json.dump(out, sys.stdout)


if __name__ == "__main__":
    main()

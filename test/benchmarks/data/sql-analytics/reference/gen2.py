"""Generate the opus-killer SQL cases and SQLite's answers for them.

python3 -I gen2.py <seed> <worlds> <queries_per_world>  -> JSON on stdout

Builds on gen.py's checks: a query is kept only when SQLite gives the same
answer for six physical row orders and settings, so every kept answer is
determined by the SQL alone. Ties under ORDER BY are found with the
collation each term uses, and window functions are generated so their
results do not depend on the order of rows that sort the same.
"""

import json
import random
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen  # noqa: E402
from gen import INTS, REALS, TEXTS, tag, lit, answer, bag, VARIANTS

SCHEMAS = [
    ("t1", [("id", "INTEGER"), ("a", "INTEGER"), ("b", "TEXT"), ("c", "REAL"), ("d", "NUMERIC"), ("e", "")]),
    ("t2", [("id", "INTEGER"), ("a", "INTEGER"), ("f", "TEXT"), ("g", "REAL"), ("n", "INTEGER")]),
    ("t3", [("id", "INTEGER"), ("k", "INTEGER"), ("v", "TEXT"), ("w", ""), ("p", "INTEGER")]),
]
# columns that only ever hold integers or NULL
INTCOLS = {("t1", "id"), ("t2", "id"), ("t2", "n"), ("t3", "id"), ("t3", "p")}
COLLS = ["NOCASE", "RTRIM", "BINARY"]
FMTS = ["%d", "%5d", "%-5d|", "%05d", "%+d", "%x", "%X", "%o", "%,d", "%.2f", "%10.3f", "%-8.1f|",
        "%e", "%.3e", "%g", "%.3g", "%G", "%!.20g", "%s", "%.2s", "%5s|", "%-5s|", "%q", "%Q", "%w",
        "%c", "%%", "%i", "%u", "%#x", "%#o", "% d", "%.0f", "%!.3f", "%.10g", "%z", "%5.1s|"]


def nkey(v, coll="BINARY"):
    if v is None:
        return (0,)
    if isinstance(v, str):
        if coll == "NOCASE":
            v = v.translate(_LOWER)
        elif coll == "RTRIM":
            v = v.rstrip(" ")
        return (2, v)
    return (1, v)


_LOWER = {c: c + 32 for c in range(65, 91)}


def cell(rng, decl, name):
    if name == "id":
        return None  # filled in by make_world
    if name == "n":
        return None if rng.random() < 0.1 else rng.choice([0, 1, 2, 3, 5, 7, 10, -1, -4, 42, 3, 5])
    if name == "p":
        return None
    return gen.cell(rng, decl)


def make_world(rng):
    tables = []
    for name, schema in SCHEMAS:
        n = rng.randint(0, 6) if rng.random() < 0.1 else rng.randint(5, 13)
        ids = rng.sample(range(1, 40), n)
        rows = []
        for i in range(n):
            r = [cell(rng, decl, c) for c, decl in schema]
            r[0] = ids[i]
            if name == "t3" and rng.random() < 0.8 and i:
                r[4] = rng.choice(ids[:i]) if rng.random() < 0.9 else rng.choice(ids)
            rows.append(tuple(r))
        tables.append((name, schema, rows))
    return tables


def load(tables, order, pragmas=()):
    return gen.load(tables, order, pragmas)


class QGen2(gen.QGen):
    def __init__(self, rng, tables):
        super().__init__(rng, tables)
        self.base_tables = list(tables)

    # ---- more scalar forms ----
    def scalar(self, cols, d, outer=None):
        if d > 0 and self.rng.random() < 0.18:
            return self.func2(cols, d, outer)
        return super().scalar(cols, d, outer)

    def func2(self, cols, d, outer):
        e = lambda: self.scalar(cols, d - 1, outer)
        rng = self.rng
        k = rng.randint(0, 14)
        if k <= 2:
            fmt = "".join(rng.choice(["", "[", "x="]) + self.pick(FMTS) for _ in range(rng.randint(1, 2)))
            nargs = fmt.count("%") - 2 * fmt.count("%%")
            return "%s(%s%s)" % (self.pick(["printf", "format"]), lit(fmt),
                                 "".join(", " + e() for _ in range(max(nargs, 0))))
        if k == 3:
            return "quote(%s)" % e()
        if k == 4:
            return "hex(%s)" % e()
        if k == 5:
            return "char(%s)" % ", ".join(self.pick(["65", "97", "122", "48", "32", "126", "90"])
                                         for _ in range(rng.randint(1, 3)))
        if k == 6:
            return "unicode(%s)" % e()
        if k == 7:
            return "concat(%s)" % ", ".join(e() for _ in range(rng.randint(1, 3)))
        if k == 8:
            return "concat_ws(%s, %s)" % (self.pick(["','", "'-'", "''", "NULL", "' '"]),
                                          ", ".join(e() for _ in range(rng.randint(1, 3))))
        if k == 9:
            return "sign(%s)" % e()
        if k == 10:
            return "iif(%s, %s, %s)" % (self.cond(cols, d - 1, outer), e(), e())
        if k == 11:
            return "substring(%s, %s%s)" % (e(), self.pick(["1", "2", "-2", "0"]),
                                            ", " + self.pick(["1", "3", "-1"]) if rng.random() < 0.6 else "")
        if k == 12:
            return "%s COLLATE %s" % (e(), self.pick(COLLS))
        if k == 13:
            return "like(%s, %s)" % (self.pick(["'a%'", "'%B%'", "'_'", "'%!%%'"]), e())
        return "glob(%s, %s)" % (self.pick(["'a*'", "'*[0-9]*'", "'?'", "'[A-Z]*'", "'*'"]), e())

    def cond(self, cols, d, outer=None):
        rng = self.rng
        if d > 0 and rng.random() < 0.2:
            e = lambda: self.scalar(cols, d - 1, outer)
            k = rng.randint(0, 4)
            if k == 0:
                return "%s %sGLOB %s" % (e(), self.pick(["", "NOT "]),
                                         self.pick(["'a*'", "'*b*'", "'[a-c]*'", "'?'", "'[!a]*'", "'*[0-9]'", "'A?C'"]))
            if k == 1:
                return "%s %sLIKE %s ESCAPE '!'" % (e(), self.pick(["", "NOT "]),
                                                     self.pick(["'%!%%'", "'!_%'", "'a!%'", "'%!!%'", "'b%'"]))
            if k == 2:
                return "%s COLLATE %s %s %s" % (e(), self.pick(COLLS), self.pick(["=", "<", ">=", "<>"]), e())
            if k == 3:
                return "%s %sIN (%s) " % (e() + " COLLATE NOCASE", self.pick(["", "NOT "]),
                                          ", ".join(self.literal() for _ in range(rng.randint(1, 3))))
            return "%s COLLATE %s BETWEEN %s AND %s" % (e(), self.pick(COLLS), e(), e())
        return super().cond(cols, d, outer)

    # ---- helpers ----
    def table_cols(self, name, alias, schema):
        return [(alias, c, t) for c, t in schema]

    def int_args(self, cols):
        """Column refs that only ever hold integers (or NULL)."""
        out = []
        for (alias, c, t) in cols:
            src = self.alias_src.get(alias)
            if (src, c) in INTCOLS:
                out.append("%s.%s" % (alias, c))
        return out

    def one_from(self, n=None):
        """FROM over base tables only, remembering which table each alias is."""
        save = self.tables
        self.tables = self.base_tables
        frm, cols = self.from_clause(n or (2 if self.chance(0.3) else 1))
        self.tables = save
        self.alias_src = {}
        for part in frm.replace(",", " , ").split():
            pass
        # from_clause names aliases x1, x2, ... in order; recover the table names
        names = []
        toks = frm.split()
        for i, tk in enumerate(toks):
            if tk in ("t1", "t2", "t3"):
                names.append(tk)
        for i, nm in enumerate(names):
            self.alias_src["x%d" % (i + 1)] = nm
        return frm, cols

    def id_keys(self, cols):
        aliases = []
        for a, c, t in cols:
            if c == "id" and a not in aliases:
                aliases.append(a)
        return ["%s.id" % a for a in aliases]

    # ---- window functions ----
    def window(self, cols, named=None):
        rng = self.rng
        ints = self.int_args(cols)
        ids = self.id_keys(cols)
        part = ""
        if self.chance(0.5):
            ps = [self.scalar(cols, rng.randint(0, 1)) for _ in range(rng.randint(1, 2))]
            if self.chance(0.2):
                ps[0] += " COLLATE " + self.pick(COLLS)
            part = "PARTITION BY " + ", ".join(ps)
        kind = rng.random()
        if kind < 0.45:
            total = True
        else:
            total = False
        order_terms = []
        if total or self.chance(0.75):
            for _ in range(rng.randint(0, 2) if total else rng.randint(1, 2)):
                order_terms.append(self.scalar(cols, rng.randint(0, 1)) + self.pick(["", " DESC", " ASC"]) +
                                   self.pick(["", "", " NULLS FIRST", " NULLS LAST"]))
            if total:
                order_terms += [i + self.pick(["", " DESC"]) for i in ids]
        frame = ""
        fn = None
        if total:
            fn = self.pick(["row_number()", "rank()", "dense_rank()", "percent_rank()", "cume_dist()",
                            "ntile(%s)" % self.pick(["1", "2", "3", "4", "'2'", "2.0", "a"]),
                            "lag(%s)", "lead(%s)", "lag(%s, %s)", "lead(%s, %s, %s)",
                            "first_value(%s)", "last_value(%s)", "nth_value(%s, %s)",
                            "count(*)", "count(%s)", "sum(%s)", "total(%s)", "avg(%s)", "min(%s)", "max(%s)",
                            "group_concat(%s)", "group_concat(%s, %s)", "string_agg(%s, %s)"])
            if fn.startswith("ntile(a"):
                fn = "ntile(%s)" % self.pick(ints or ["2"])
            if "%s" in fn:
                args = [self.scalar(cols, rng.randint(0, 1))]
                if fn.startswith(("lag", "lead")) and fn.count("%s") >= 2:
                    args.append(self.pick(["0", "1", "2", "3", "-1", "'1'", "1.5", "NULL"] + ints))
                    if fn.count("%s") == 3:
                        args.append(self.scalar(cols, 0))
                elif fn.startswith("nth_value"):
                    args.append(self.pick(["1", "2", "3", "'2'", "2.0"]))
                elif fn.count("%s") == 2:
                    args.append(self.pick(["'-'", "'|'", "', '"]))
                if fn.startswith(("group_concat", "string_agg")):
                    # empty strings and empty or NULL separators hit quirks
                    # in SQLite 3.45's group_concat window code; keep clear
                    args[0] = "nullif(%s, '')" % args[0]
                fn = fn % tuple(args)
            if fn.startswith(("min(", "max(")):
                self.minmax_args.append(fn[4:-1])
            if self.chance(0.6):
                frame = self.frame(order_terms, rows_ok=True)
        else:
            choices = ["rank()", "dense_rank()", "percent_rank()", "cume_dist()", "count(*)"]
            if ints:
                choices += ["count(%s)", "sum(%s)", "total(%s)", "min(%s)", "max(%s)", "avg(%s)"]
            fn = self.pick(choices)
            if "%s" in fn:
                fn = fn % self.pick(ints)
            if order_terms and fn[0] not in "rdpc" or fn.startswith("count"):
                if self.chance(0.6):
                    frame = self.frame(order_terms, rows_ok=False, ints=ints)
        filt = ""
        # SQLite 3.45 ignores FILTER on min()/max() windows that use its
        # ephemeral-index path, so those are never generated with FILTER.
        if fn.split("(")[0] in ("count", "sum", "total", "avg", "group_concat", "string_agg") \
                and self.chance(0.2):
            filt = " FILTER (WHERE %s)" % self.cond(cols, 1)
        parts = [p for p in (part, ("ORDER BY " + ", ".join(order_terms)) if order_terms else "", frame) if p]
        spec = " ".join(parts)
        if named is not None and self.chance(0.5):
            named.append(spec)
            return "%s%s OVER w%d" % (fn, filt, len(named))
        return "%s%s OVER (%s)" % (fn, filt, spec)

    def frame(self, order_terms, rows_ok, ints=()):
        rng = self.rng
        units = ["GROUPS"]
        if rows_ok:
            units.append("ROWS")
        if order_terms or True:
            units.append("RANGE")
        unit = self.pick(units)
        num = lambda: self.pick(["0", "1", "2", "3"])
        if unit == "RANGE" and (len(order_terms) != 1 or rng.random() < 0.5):
            sb = self.pick(["UNBOUNDED PRECEDING", "CURRENT ROW"])
            eb = self.pick(["CURRENT ROW", "UNBOUNDED FOLLOWING"])
        else:
            sb = self.pick(["UNBOUNDED PRECEDING", "%s PRECEDING", "CURRENT ROW", "%s FOLLOWING"])
            eb = self.pick(["%s PRECEDING", "CURRENT ROW", "%s FOLLOWING", "UNBOUNDED FOLLOWING"])
            if "%s" in sb:
                sb = sb % num()
            if "%s" in eb:
                eb = eb % num()
        if self.chance(0.15) and sb != "UNBOUNDED PRECEDING" and "FOLLOWING" not in sb:
            fr = "%s %s" % (unit, sb)
        else:
            fr = "%s BETWEEN %s AND %s" % (unit, sb, eb)
        if self.chance(0.25):
            fr += " EXCLUDE " + self.pick(["NO OTHERS", "CURRENT ROW", "GROUP", "TIES"])
        return fr

    def window_select(self):
        rng = self.rng
        frm, cols = self.one_from()
        self.minmax_args = []
        named = []
        items = []
        for ident in self.id_keys(cols)[:1]:
            items.append(ident)
        for _ in range(rng.randint(0, 2)):
            items.append(self.scalar(cols, rng.randint(0, 2)))
        for i in range(rng.randint(1, 3)):
            items.append(self.window(cols, named if self.chance(0.3) else None) + " AS w%d" % (i + 1))
        rng.shuffle(items)
        where = ""
        if self.chance(0.5):
            where = " WHERE " + self.cond(cols, rng.randint(0, 2))
        sql = "SELECT %s FROM %s%s" % (", ".join(items), frm, where)
        if named:
            sql += " WINDOW " + ", ".join("w%d AS (%s)" % (i + 1, s) for i, s in enumerate(named))
        for arg in self.minmax_args:
            self.checks.append("SELECT %s FROM %s%s" % (arg, frm, where))
        self.top_order(sql, len(items))
        return self.last_sql

    def top_order(self, sql, width, lim=True):
        rng = self.rng
        self.last_sql = sql
        if self.chance(0.5):
            terms = list(range(1, width + 1))
            rng.shuffle(terms)
            terms = terms[:rng.randint(1, width)]
            spec = []
            parts = []
            for t in terms:
                coll = self.pick(COLLS) if self.chance(0.2) else None
                parts.append("%d%s%s%s" % (t, " COLLATE " + coll if coll else "", self.pick(["", " DESC", " ASC"]),
                                           self.pick(["", "", " NULLS FIRST", " NULLS LAST"])))
                spec.append((t, coll or "BINARY"))
            sql += " ORDER BY " + ", ".join(parts)
            self.order = ("cpos", spec)
            if lim and self.chance(0.4):
                sql += " LIMIT %d" % rng.randint(0, 6)
                if self.chance(0.4):
                    sql += " OFFSET %d" % rng.randint(0, 3)
            self.last_sql = sql

    # ---- aggregates with FILTER and ordered group_concat ----
    def agg2_select(self):
        rng = self.rng
        frm, cols = self.one_from()
        ids = self.id_keys(cols)
        keys = []
        if self.chance(0.7):
            for _ in range(rng.randint(1, 2)):
                k = self.scalar(cols, rng.randint(0, 1))
                keys.append(k)
        nocase = False
        if keys and self.chance(0.3):
            nocase = True
        items = []
        for k in keys:
            items.append(("lower(%s)" % k) if nocase else k)
        for _ in range(rng.randint(1, 3)):
            f = self.pick(["count(*)", "count(%s)", "sum(%s)", "total(%s)", "avg(%s)", "min(%s)", "max(%s)",
                           "group_concat(%s, %s ORDER BY %s)", "string_agg(%s, %s ORDER BY %s)",
                           "group_concat(%s ORDER BY %s)", "count(DISTINCT %s)"])
            if f.startswith(("group_concat", "string_agg")):
                ob = [self.scalar(cols, rng.randint(0, 1)) + self.pick(["", " DESC"]) for _ in range(rng.randint(0, 1))]
                if self.chance(0.25):
                    ob = [self.scalar(cols, 0) + " COLLATE NOCASE"] + ob
                ob += [i + self.pick(["", " DESC"]) for i in ids]
                args = [self.scalar(cols, rng.randint(0, 2))]
                if f.count("%s") == 3:
                    args.append(self.pick(["'-'", "''", "', '", "'|'"]))
                args.append(", ".join(ob))
                f = f % tuple(args)
            elif "%s" in f:
                f = f % self.scalar(cols, rng.randint(0, 2))
            if self.chance(0.4):
                f += " FILTER (WHERE %s)" % self.cond(cols, rng.randint(0, 1))
            items.append(f)
        rng.shuffle(items)
        where = ""
        if self.chance(0.4):
            where = " WHERE " + self.cond(cols, rng.randint(0, 2))
        sql = "SELECT %s FROM %s%s" % (", ".join(items), frm, where)
        if keys:
            sql += " GROUP BY " + ", ".join(k + (" COLLATE NOCASE" if nocase else "") for k in keys)
            if not nocase:
                self.checks.append("SELECT %s FROM %s%s" % (", ".join(keys), frm, where))
        for it in items:
            for fn in ("min(", "max("):
                if it.startswith(fn):
                    self.checks.append("SELECT %s FROM %s%s" % (it[4:it.index(")")] if ")" in it else it[4:],
                                                                frm, where))
        if self.chance(0.3):
            sql += " HAVING " + self.pick(["count(*) > 1", "count(*) FILTER (WHERE %s) > 0" % self.cond(cols, 0),
                                           "sum(%s) > 0" % self.scalar(cols, 0)])
        self.top_order(sql, len(items))
        return self.last_sql

    # ---- CTEs and derived tables ----
    def inner_select(self):
        """A SELECT with named columns c1..cN whose rows do not depend on row order."""
        rng = self.rng
        frm, cols = self.one_from()
        if self.chance(0.3):
            sql = self.agg2_select_inner(frm, cols)
            if sql:
                return sql
        width = rng.randint(1, 3)
        items = [self.scalar(cols, rng.randint(0, 2)) for _ in range(width)]
        if self.chance(0.4):
            items[0] = self.pick(self.id_keys(cols))
        where = " WHERE " + self.cond(cols, rng.randint(0, 2)) if self.chance(0.6) else ""
        dist = self.chance(0.15)
        if dist:
            self.checks.append("SELECT %s FROM %s%s" % (", ".join(items), frm, where))
        self.inner_width = width
        return "SELECT %s%s FROM %s%s" % ("DISTINCT " if dist else "",
                                           ", ".join("%s AS c%d" % (e, i + 1) for i, e in enumerate(items)),
                                           frm, where)

    def agg2_select_inner(self, frm, cols):
        rng = self.rng
        keys = [self.scalar(cols, rng.randint(0, 1))]
        aggs = [self.pick(["count(*)", "sum(%s)", "max(%s)", "total(%s)", "count(%s)"]) for _ in range(rng.randint(1, 2))]
        aggs = [a % self.scalar(cols, 1) if "%s" in a else a for a in aggs]
        items = keys + aggs
        self.checks.append("SELECT %s FROM %s" % (keys[0], frm))
        self.inner_width = len(items)
        return "SELECT %s FROM %s GROUP BY %s" % (", ".join("%s AS c%d" % (e, i + 1) for i, e in enumerate(items)),
                                                 frm, keys[0])

    def cte_select(self):
        rng = self.rng
        ctes = []
        n = rng.randint(1, 2)
        extra = []
        for i in range(n):
            name = "q%d" % (i + 1)
            if i and self.chance(0.6):
                # build on the previous CTE
                prev = extra[-1]
                body = "SELECT %s FROM %s WHERE %s" % (
                    ", ".join("%s AS c%d" % (self.scalar([(prev[0], "c%d" % (j + 1), "") for j in range(prev[2])], 1), j + 1)
                              for j in range(prev[2])),
                    prev[0], self.cond([(prev[0], "c%d" % (j + 1), "") for j in range(prev[2])], 1))
                width = prev[2]
            else:
                body = self.inner_select()
                width = self.inner_width
            if self.chance(0.3):
                ctes.append("%s(%s) AS (%s)" % (name, ", ".join("c%d" % (j + 1) for j in range(width)),
                                                body.replace(" AS c", " AS z")))
            else:
                ctes.append("%s AS (%s)" % (name, body))
            extra.append((name, [("c%d" % (j + 1), "") for j in range(width)], width))
        save = self.tables
        self.tables = [(e[0], e[1]) for e in extra] + [(e[0], e[1]) for e in extra] + self.base_tables
        r = rng.random()
        try:
            if r < 0.35:
                frm, cols = self.from_clause(2)
                ids = []
                self.alias_src = {}
                items = [self.scalar(cols, rng.randint(0, 2)) for _ in range(rng.randint(1, 3))]
                where = " WHERE " + self.cond(cols, rng.randint(0, 2)) if self.chance(0.6) else ""
                dist = self.chance(0.15)
                sql = "SELECT %s%s FROM %s%s" % ("DISTINCT " if dist else "", ", ".join(items), frm, where)
                if dist:
                    self.checks.append("SELECT %s FROM %s%s" % (", ".join(items), frm, where))
                self.top_order(sql, len(items))
                sql = self.last_sql
            else:
                sql = gen.QGen.select(self)
        finally:
            self.tables = save
        return "WITH %s %s" % (", ".join(ctes), sql)

    def derived_select(self):
        body = self.inner_select()
        width = self.inner_width
        sq = "(%s)" % body
        save = self.tables
        self.tables = [(sq, [("c%d" % (j + 1), "") for j in range(width)])] * 2 + self.base_tables
        try:
            sql = gen.QGen.select(self)
        finally:
            self.tables = save
        return sql

    # ---- recursive CTEs ----
    def recursive(self):
        rng = self.rng
        k = rng.randint(0, 7)
        if k == 0:
            start = self.pick(["1", "0", "-3", "1.5", "'1'"])
            step = self.pick(["1", "2", "3", "-1", "0.5"])
            lim = rng.randint(0, 12)
            cmp_ = "<" if not step.startswith("-") else ">"
            if step.startswith("-"):
                lim = -lim
            body = "SELECT %s UNION ALL SELECT n + %s FROM r WHERE n %s %d" % (start, step, cmp_, lim)
            if self.chance(0.3):
                body = "SELECT %s UNION ALL SELECT n + %s FROM r LIMIT %d" % (start, step, rng.randint(0, 9))
            cte = "r(n) AS (%s)" % body
            rcols = [("r", "n", "")]
        elif k == 1:
            depth = rng.randint(1, 6)
            seed = self.pick(["p IS NULL", "id = (SELECT min(id) FROM t3)", "k > 3", "v LIKE 'a%'"])
            cte = ("r(id, depth, path) AS (SELECT id, 0, CAST(id AS TEXT) FROM t3 WHERE %s "
                   "UNION ALL SELECT t3.id, r.depth + 1, r.path || '/' || t3.id FROM t3 JOIN r ON t3.p = r.id "
                   "WHERE r.depth < %d)" % (seed, depth))
            rcols = [("r", "id", ""), ("r", "depth", ""), ("r", "path", "")]
        elif k == 2:
            seed = self.pick(["SELECT id FROM t3 WHERE p IS NULL", "SELECT %d" % rng.randint(1, 39),
                              "SELECT min(id) FROM t3", "SELECT id FROM t3 WHERE k = 2"])
            op = self.pick(["UNION", "UNION", "UNION ALL"])
            cte = ("r(x) AS (%s %s SELECT t3.id FROM t3 JOIN r ON t3.p = r.x%s)" %
                   (seed, op, "" if op == "UNION" else " LIMIT 60"))
            rcols = [("r", "x", "")]
        elif k == 3:
            n = rng.randint(1, 20)
            cte = "r(i, a, b) AS (SELECT 1, 0, 1 UNION ALL SELECT i + 1, b, a + b FROM r WHERE i < %d)" % n
            rcols = [("r", "i", ""), ("r", "a", ""), ("r", "b", "")]
        elif k == 4:
            word = self.pick(["'abc'", "'hello world'", "'SQLite'", "''", "'a b c'"])
            cte = ("r(i, s) AS (SELECT 0, %s UNION ALL SELECT i + 1, substr(s, 2) || substr(s, 1, 1) FROM r "
                   "WHERE i < length(s) + %d)" % (word, rng.randint(-1, 2)))
            rcols = [("r", "i", ""), ("r", "s", "")]
        elif k == 5:
            cte = ("r(lvl, total) AS (SELECT 0, (SELECT count(*) FROM t1) UNION ALL "
                   "SELECT lvl + 1, total / 2 FROM r WHERE total > %d)" % rng.randint(0, 2))
            rcols = [("r", "lvl", ""), ("r", "total", "")]
        elif k == 6:
            # two recursive arms
            cte = ("r(n, tag) AS (SELECT 1, 'a' UNION ALL SELECT n * 2, tag || 'x' FROM r WHERE n < %d "
                   "UNION ALL SELECT n * 3, tag || 'y' FROM r WHERE n < %d)" % (rng.randint(5, 40), rng.randint(3, 20)))
            rcols = [("r", "n", ""), ("r", "tag", "")]
        else:
            # ordered queue: deepest first, ties broken by id
            cte = ("r(id, depth) AS (SELECT id, 0 FROM t3 WHERE p IS NULL UNION ALL "
                   "SELECT t3.id, r.depth + 1 FROM t3 JOIN r ON t3.p = r.id ORDER BY 2 DESC, 1 LIMIT %d)" % rng.randint(1, 15))
            rcols = [("r", "id", ""), ("r", "depth", "")]
        outer = rng.random()
        width = len(rcols)
        if outer < 0.35:
            sql = "SELECT * FROM r"
            self.top_order(sql, width)
            sql = self.last_sql
        elif outer < 0.6:
            a = self.pick([c for _, c, _ in rcols])
            sql = "SELECT count(*), %s FROM r" % self.pick(["sum(%s)" % a, "max(%s)" % a, "min(%s)" % a,
                                                            "group_concat(%s, ',' ORDER BY %s)" % (a, a),
                                                            "count(DISTINCT %s)" % a, "total(%s)" % a])
        elif outer < 0.8:
            a = self.pick([c for _, c, _ in rcols])
            frm = "r JOIN t3 ON t3.id = r.%s" % a if self.chance(0.5) else "r, t2 x2"
            cols = rcols + ([("t3", c, t) for c, t in SCHEMAS[2][1]] if "t3" in frm else
                            [("x2", c, t) for c, t in SCHEMAS[1][1]])
            items = [self.scalar(cols, rng.randint(0, 1)) for _ in range(rng.randint(1, 3))]
            sql = "SELECT %s FROM %s WHERE %s" % (", ".join(items), frm, self.cond(cols, 1))
            self.top_order(sql, len(items))
            sql = self.last_sql
        else:
            a = self.pick([c for _, c, _ in rcols])
            sql = "SELECT %s, row_number() OVER (ORDER BY %s, %s) FROM r" % (
                ", ".join(c for _, c, _ in rcols), a, ", ".join(c for _, c, _ in rcols))
            self.checks.append("SELECT %s FROM r" % ", ".join(c for _, c, _ in rcols))
        self.cte_prefix = "WITH RECURSIVE %s " % cte
        self.checks = [self.cte_prefix + c for c in self.checks]
        return self.cte_prefix + sql

    def broken2(self):
        k = self.rng.randint(0, 19)
        bad = [
            "SELECT row_number() FROM t1",
            "SELECT sum(a) OVER (ROWS BETWEEN 1 FOLLOWING AND CURRENT ROW) FROM t1",
            "SELECT sum(a) OVER (RANGE 1 PRECEDING) FROM t1",
            "SELECT sum(a) OVER (ORDER BY a, b RANGE BETWEEN 1 PRECEDING AND CURRENT ROW) FROM t1",
            "SELECT ntile(0) OVER (ORDER BY id) FROM t1",
            "SELECT nth_value(a, 0) OVER (ORDER BY id) FROM t1",
            "SELECT count(DISTINCT a) OVER () FROM t1",
            "SELECT rank() FILTER (WHERE a > 1) OVER () FROM t1",
            "SELECT abs(a) OVER () FROM t1",
            "SELECT a FROM t1 WHERE row_number() OVER () > 1",
            "SELECT sum(a) OVER w FROM t1",
            "SELECT sum(a) OVER (w ORDER BY id) FROM t1 WINDOW w AS (ORDER BY a)",
            "SELECT sum(a) OVER (w PARTITION BY b) FROM t1 WINDOW w AS (ORDER BY a)",
            "WITH c AS (SELECT 1), c AS (SELECT 2) SELECT * FROM c",
            "WITH c(x, y) AS (SELECT 1) SELECT * FROM c",
            "WITH RECURSIVE r(n) AS (SELECT 1 UNION ALL SELECT max(n) + 1 FROM r) SELECT * FROM r",
            "WITH RECURSIVE r(n) AS (SELECT 1 UNION ALL SELECT r.n + 1 FROM r, r AS s WHERE r.n < 3) SELECT * FROM r",
            "SELECT a FROM t1 GROUP BY a HAVING b",
            "SELECT lag(a, 1, 2, 3) OVER (ORDER BY id) FROM t1",
            "SELECT sum(a) OVER (ROWS BETWEEN -1 PRECEDING AND CURRENT ROW) FROM t1",
        ]
        return bad[k]

    def select2(self):
        self.cte_prefix = ""
        r = self.rng.random()
        if r < 0.22:
            return self.window_select()
        if r < 0.36:
            return self.cte_select()
        if r < 0.5:
            return self.recursive()
        if r < 0.62:
            return self.derived_select()
        if r < 0.76:
            return self.agg2_select()
        return gen.QGen.select(self)


def ambiguous_rows(con, sql):
    return gen.ambiguous_rows(con, sql)


def segments(con, sql, order, rows):
    if order[0] != "cpos":
        return gen.segments(con, sql, order, rows)
    full = sql
    lo = None
    if " LIMIT " in sql and sql.rfind(" LIMIT ") > sql.rfind(")"):
        full = sql[:sql.rfind(" LIMIT ")]
        lo = gen.limits(sql)
    r = answer(con, full)
    if r[0] != "rows":
        return None
    ks = [(row, tuple(nkey(row[t - 1], coll) for t, coll in order[1])) for row in r[1]]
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


def judge(cons, sql, order=None):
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
    if order is not None:
        groups = segments(cons[0], sql, order, rows[0])
        if groups is None:
            return None
        want = gen.split(rows[0], groups)
        if any(gen.split(r, groups) != want for r in rows[1:]):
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
    stats = {}
    for w in range(nworlds):
        tables = make_world(rng)
        cons = [load(tables, o, p) for o, p in VARIANTS]
        g = QGen2(rng, [(n, s) for n, s, _ in tables])
        cases = []
        tries = 0
        while len(cases) < perworld and tries < perworld * 6:
            tries += 1
            g.checks = []
            g.parts = None
            g.order = None
            g.alias_src = {}
            g.minmax_args = []
            if rng.random() < 0.04:
                sql = g.broken2() if rng.random() < 0.7 else g.broken()
            else:
                try:
                    sql = g.select2()
                except IndexError:
                    continue
            if sql.startswith("SELECT DISTINCT ") and " ORDER BY " not in sql:
                g.checks.append("SELECT " + sql[16:])
            if any(ambiguous_rows(cons[0], c) for c in g.checks):
                continue
            if g.parts and gen.ambiguous_parts(cons[0], g.parts):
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

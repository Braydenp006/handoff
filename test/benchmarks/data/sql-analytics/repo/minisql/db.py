"""The engine: tables in lists, one table per query, rows checked one by one."""

import functools

from .errors import SqlError
from .parser import parse
from . import values as V


class Database:
    def __init__(self):
        self.tables = {}

    def create_table(self, name, columns):
        self.tables[name.lower()] = ([c.lower() for c, _ in columns], [])

    def insert(self, name, rows):
        cols, data = self.tables[name.lower()]
        for r in rows:
            data.append(tuple(r))

    def query(self, sql):
        q = parse(sql)
        if q["table"] not in self.tables:
            raise SqlError("no such table: %s" % q["table"])
        cols, data = self.tables[q["table"]]
        env_rows = [dict(zip(cols, r)) for r in data]
        out = []
        for env in env_rows:
            if q["where"] is not None and not self.eval(q["where"], env, q):
                continue
            out.append(env)
        if q["order"]:
            def cmp(x, y):
                for e, desc in q["order"]:
                    c = V.compare(self.eval(e, x, q), self.eval(e, y, q))
                    if c:
                        return -c if desc else c
                return 0
            out.sort(key=functools.cmp_to_key(cmp))
        if q["limit"] is not None:
            out = out[:self.eval(q["limit"], {}, q)]
        if any(isinstance(e, tuple) and e[0] == "call" and e[1] == "count" for e, _ in q["cols"]):
            return [(len(out),)]
        result = []
        for env in out:
            row = []
            for e, _ in q["cols"]:
                if e == "star":
                    row.extend(env[c] for c in cols)
                else:
                    row.append(self.eval(e, env, q))
            result.append(tuple(row))
        return result

    def eval(self, e, env, q):
        kind = e[0]
        if kind == "lit":
            return e[1]
        if kind == "col":
            if e[1] not in (None, q["alias"]) or e[2] not in env:
                raise SqlError("no such column: %s" % e[2])
            return env[e[2]]
        if kind == "neg":
            v = self.eval(e[1], env, q)
            return None if v is None else -V.to_number(v)
        if kind == "arith":
            a, b = self.eval(e[2], env, q), self.eval(e[3], env, q)
            if a is None or b is None:
                return None
            a, b = V.to_number(a), V.to_number(b)
            if e[1] == "+":
                return a + b
            if e[1] == "-":
                return a - b
            if e[1] == "*":
                return a * b
            if b == 0:
                return None
            return a / b
        if kind == "cmp":
            a, b = self.eval(e[2], env, q), self.eval(e[3], env, q)
            if a is None or b is None:
                return None
            c = V.compare(a, b)
            return int({"=": c == 0, "==": c == 0, "!=": c != 0, "<>": c != 0, "<": c < 0,
                        "<=": c <= 0, ">": c > 0, ">=": c >= 0}[e[1]])
        if kind == "isnull":
            v = self.eval(e[2], env, q) is None
            return int(not v if e[1] else v)
        if kind == "not":
            v = self.eval(e[1], env, q)
            return None if v is None else int(not v)
        if kind in ("and", "or"):
            a, b = self.eval(e[1], env, q), self.eval(e[2], env, q)
            if kind == "and":
                return int(bool(a) and bool(b))
            return int(bool(a) or bool(b))
        if kind == "call":
            args = [self.eval(a, env, q) for a in e[2] if a != "*"]
            fn = {"abs": abs, "length": len, "upper": str.upper, "lower": str.lower}.get(e[1])
            if fn is None:
                raise SqlError("no such function: %s" % e[1])
            return None if args[0] is None else fn(args[0])
        raise SqlError("cannot evaluate %r" % (kind,))

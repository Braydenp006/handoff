"""Parser: SELECT list FROM table [WHERE] [ORDER BY] [LIMIT]."""

from .errors import SqlError
from .lexer import tokenize


class Parser:
    def __init__(self, sql):
        self.toks = tokenize(sql)
        self.i = 0

    def peek(self):
        return self.toks[self.i]

    def take(self):
        t = self.toks[self.i]
        self.i += 1
        return t

    def accept(self, kind, val):
        if self.peek() == (kind, val):
            self.i += 1
            return True
        return False

    def expect(self, kind, val):
        if not self.accept(kind, val):
            raise SqlError("near %r: syntax error" % (self.peek()[1],))

    def select(self):
        self.expect("kw", "SELECT")
        cols = []
        while True:
            if self.accept("op", "*"):
                cols.append(("star", None))
            else:
                e = self.expr()
                name = None
                if self.accept("kw", "AS"):
                    name = self.take()[1]
                cols.append((e, name))
            if not self.accept("op", ","):
                break
        self.expect("kw", "FROM")
        table = self.take()[1]
        alias = table
        if self.accept("kw", "AS") or self.peek()[0] == "name":
            alias = self.take()[1]
        where = None
        if self.accept("kw", "WHERE"):
            where = self.expr()
        order = []
        if self.accept("kw", "ORDER"):
            self.expect("kw", "BY")
            while True:
                e = self.expr()
                desc = self.accept("kw", "DESC")
                if not desc:
                    self.accept("kw", "ASC")
                order.append((e, desc))
                if not self.accept("op", ","):
                    break
        limit = None
        if self.accept("kw", "LIMIT"):
            limit = self.expr()
        if self.peek()[0] != "eof":
            raise SqlError("near %r: syntax error" % (self.peek()[1],))
        return {"cols": cols, "table": table, "alias": alias, "where": where,
                "order": order, "limit": limit}

    def expr(self):
        left = self.and_expr()
        while self.accept("kw", "OR"):
            left = ("or", left, self.and_expr())
        return left

    def and_expr(self):
        left = self.not_expr()
        while self.accept("kw", "AND"):
            left = ("and", left, self.not_expr())
        return left

    def not_expr(self):
        if self.accept("kw", "NOT"):
            return ("not", self.not_expr())
        return self.compare()

    def compare(self):
        left = self.add()
        while True:
            t = self.peek()
            if t[0] == "op" and t[1] in ("=", "==", "!=", "<>", "<", "<=", ">", ">="):
                self.take()
                left = ("cmp", t[1], left, self.add())
            elif self.accept("kw", "IS"):
                neg = self.accept("kw", "NOT")
                self.expect("kw", "NULL")
                left = ("isnull", neg, left)
            else:
                return left

    def add(self):
        left = self.mul()
        while self.peek() in (("op", "+"), ("op", "-")):
            op = self.take()[1]
            left = ("arith", op, left, self.mul())
        return left

    def mul(self):
        left = self.unary()
        while self.peek() in (("op", "*"), ("op", "/")):
            op = self.take()[1]
            left = ("arith", op, left, self.unary())
        return left

    def unary(self):
        if self.accept("op", "-"):
            return ("neg", self.unary())
        return self.primary()

    def primary(self):
        t = self.take()
        if t[0] in ("num", "str"):
            return ("lit", t[1])
        if t == ("kw", "NULL"):
            return ("lit", None)
        if t == ("op", "("):
            e = self.expr()
            self.expect("op", ")")
            return e
        if t[0] == "name":
            if self.accept("op", "("):
                args = []
                if self.accept("op", "*"):
                    args = ["*"]
                elif not self.accept("op", ")"):
                    args.append(self.expr())
                    while self.accept("op", ","):
                        args.append(self.expr())
                if args == ["*"] or args:
                    self.expect("op", ")")
                return ("call", t[1], args)
            if self.accept("op", "."):
                return ("col", t[1], self.take()[1])
            return ("col", None, t[1])
        raise SqlError("near %r: syntax error" % (t[1],))


def parse(sql):
    return Parser(sql).select()

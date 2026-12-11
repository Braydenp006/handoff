"""Formula text to a tree."""

import re

_TOKEN = re.compile(r"\s*(?:(\d+\.?\d*(?:[eE][+-]?\d+)?)|(\"[^\"]*\")|([A-Za-z_][A-Za-z0-9_]*)|(<>|<=|>=|[-+*/^&=<>(),:]))")


class ParseError(Exception):
    pass


def tokenize(text):
    pos, out = 0, []
    text = text.rstrip()
    while pos < len(text):
        m = _TOKEN.match(text, pos)
        if not m:
            raise ParseError(text[pos:])
        num, string, name, op = m.groups()
        if num:
            out.append(("num", float(num)))
        elif string:
            out.append(("str", string[1:-1]))
        elif name:
            out.append(("name", name))
        else:
            out.append(("op", op))
        pos = m.end()
    out.append(("end", None))
    return out


class Parser:
    def __init__(self, text):
        self.toks = tokenize(text)
        self.i = 0

    def peek(self):
        return self.toks[self.i]

    def next(self):
        self.i += 1
        return self.toks[self.i - 1]

    def binary(self, ops, sub):
        node = sub()
        while self.peek() in [("op", o) for o in ops]:
            node = ("bin", self.next()[1], node, sub())
        return node

    def expr(self):
        return self.binary(["=", "<>", "<", "<=", ">", ">="], self.concat)

    def concat(self):
        return self.binary(["&"], self.add)

    def add(self):
        return self.binary(["+", "-"], self.mul)

    def mul(self):
        return self.binary(["*", "/"], self.pow)

    def pow(self):
        return self.binary(["^"], self.unary)

    def unary(self):
        if self.peek() == ("op", "-"):
            self.next()
            return ("neg", self.unary())
        return self.atom()

    def atom(self):
        kind, val = self.next()
        if kind in ("num", "str"):
            return ("val", val)
        if (kind, val) == ("op", "("):
            node = self.expr()
            if self.next() != ("op", ")"):
                raise ParseError("missing )")
            return node
        if kind == "name":
            if self.peek() == ("op", "("):
                self.next()
                args = []
                while self.peek() != ("op", ")"):
                    args.append(self.expr())
                    if self.peek() == ("op", ","):
                        self.next()
                self.next()
                return ("call", val.upper(), args)
            if self.peek() == ("op", ":"):
                self.next()
                return ("range", val.upper(), self.next()[1].upper())
            if val.upper() in ("TRUE", "FALSE"):
                return ("val", val.upper() == "TRUE")
            return ("ref", val.upper())
        raise ParseError("unexpected %r" % (val,))


def parse(text):
    p = Parser(text)
    node = p.expr()
    if p.peek()[0] != "end":
        raise ParseError("trailing input")
    return node

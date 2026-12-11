"""Formula text to a tree. A formula that does not parse raises ParseError."""

import re

from numfmt import literal_value, scan_unsigned

ARITY = {
    "SUM": (1, None), "AVERAGE": (1, None), "MIN": (1, None), "MAX": (1, None),
    "COUNT": (1, None), "AND": (1, None), "OR": (1, None), "CONCAT": (1, None),
    "NOT": (1, 1), "IF": (2, 3), "IFERROR": (2, 2), "LEN": (1, 1), "ABS": (1, 1),
    "ROUND": (2, 2),
}

_NAME = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
_REF = re.compile(r"([A-Za-z]+)([0-9]+)\Z")
_OPS = ["<>", "<=", ">=", "+", "-", "*", "/", "^", "&", "=", "<", ">", "(", ")", ",", ":"]


class ParseError(Exception):
    pass


def cell_key(col_letters, row_digits):
    """(col, row) numbers for a valid reference, else None."""
    if len(col_letters) > 2 or row_digits[0] == "0" or len(row_digits) > 4:
        return None
    col = 0
    for ch in col_letters.upper():
        col = col * 26 + (ord(ch) - 64)
    return (col, int(row_digits))


def tokenize(text):
    tokens = []
    i, n = 0, len(text)
    while i < n:
        ch = text[i]
        if ch in " \t":
            i += 1
            continue
        if ch.isascii() and (ch.isdigit() or ch == "."):
            end = scan_unsigned(text, i)
            if end is None:
                raise ParseError("bad number")
            tokens.append(("num", literal_value(text[i:end])))
            i = end
            continue
        if ch == '"':
            j = i + 1
            out = []
            while True:
                if j >= n:
                    raise ParseError("unterminated string")
                if text[j] == '"':
                    if j + 1 < n and text[j + 1] == '"':
                        out.append('"')
                        j += 2
                        continue
                    break
                out.append(text[j])
                j += 1
            tokens.append(("str", "".join(out)))
            i = j + 1
            continue
        m = _NAME.match(text, i)
        if m:
            tokens.append(("name", m.group()))
            i = m.end()
            continue
        for op in _OPS:
            if text.startswith(op, i):
                tokens.append(("op", op))
                i += len(op)
                break
        else:
            raise ParseError("bad character %r" % ch)
    tokens.append(("end", None))
    return tokens


class _Parser:
    def __init__(self, tokens):
        self.t = tokens
        self.i = 0

    def peek(self):
        return self.t[self.i]

    def take(self):
        tok = self.t[self.i]
        self.i += 1
        return tok

    def is_op(self, *ops):
        kind, val = self.peek()
        return kind == "op" and val in ops

    def expect(self, op):
        if not self.is_op(op):
            raise ParseError("expected %s" % op)
        self.take()

    def formula(self):
        node = self.compare()
        if self.peek()[0] != "end":
            raise ParseError("trailing input")
        return node

    def compare(self):
        node = self.concat()
        while self.is_op("=", "<>", "<", "<=", ">", ">="):
            op = self.take()[1]
            node = ("bin", op, node, self.concat())
        return node

    def concat(self):
        node = self.additive()
        while self.is_op("&"):
            self.take()
            node = ("bin", "&", node, self.additive())
        return node

    def additive(self):
        node = self.term()
        while self.is_op("+", "-"):
            op = self.take()[1]
            node = ("bin", op, node, self.term())
        return node

    def term(self):
        node = self.unary()
        while self.is_op("*", "/"):
            op = self.take()[1]
            node = ("bin", op, node, self.unary())
        return node

    def unary(self):
        if self.is_op("-", "+"):
            op = self.take()[1]
            return ("neg" if op == "-" else "pos", self.unary())
        return self.power()

    def power(self):
        base = self.primary()
        if self.is_op("^"):
            self.take()
            return ("bin", "^", base, self.unary())
        return base

    def reference(self, text):
        m = _REF.match(text)
        if not m:
            return None
        return ("ref", cell_key(m.group(1), m.group(2)))

    def primary(self):
        kind, val = self.take()
        if kind == "num":
            return ("val", val)
        if kind == "str":
            return ("val", val)
        if kind == "op" and val == "(":
            node = self.compare()
            self.expect(")")
            return ("paren", node)
        if kind == "name":
            if self.is_op("("):
                self.take()
                args = []
                if not self.is_op(")"):
                    args.append(self.argument())
                    while self.is_op(","):
                        self.take()
                        args.append(self.argument())
                self.expect(")")
                fname = val.upper()
                if fname in ARITY:
                    lo, hi = ARITY[fname]
                    if len(args) < lo or (hi is not None and len(args) > hi):
                        raise ParseError("wrong number of arguments")
                return ("call", fname, args)
            ref = self.reference(val)
            if ref is not None:
                if self.is_op(":"):
                    self.take()
                    kind2, val2 = self.take()
                    other = self.reference(val2) if kind2 == "name" else None
                    if other is None or self.is_op("("):
                        raise ParseError("bad range")
                    return ("range", ref[1], other[1])
                return ref
            if val.upper() in ("TRUE", "FALSE"):
                return ("val", val.upper() == "TRUE")
            return ("name", val)
        raise ParseError("unexpected token")

    def argument(self):
        return self.compare()


def parse(text):
    return _Parser(tokenize(text)).formula()


MAX_RANGE = 10000


def range_cells(a, b):
    """The cells of a range, row by row, or None when it is bad."""
    if a is None or b is None:
        return None
    c0, c1 = sorted((a[0], b[0]))
    r0, r1 = sorted((a[1], b[1]))
    if (c1 - c0 + 1) * (r1 - r0 + 1) > MAX_RANGE:
        return None
    return [(c, r) for r in range(r0, r1 + 1) for c in range(c0, c1 + 1)]


def dependencies(node, out):
    kind = node[0]
    if kind == "ref":
        if node[1] is not None:
            out.add(node[1])
    elif kind == "range":
        cells = range_cells(node[1], node[2])
        if cells:
            out.update(cells)
    elif kind in ("neg", "pos", "paren"):
        dependencies(node[1], out)
    elif kind == "bin":
        dependencies(node[2], out)
        dependencies(node[3], out)
    elif kind == "call":
        for arg in node[2]:
            dependencies(arg, out)
    return out

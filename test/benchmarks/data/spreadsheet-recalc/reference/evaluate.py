"""Working out a parsed formula, given the values of the cells it names."""

from fractions import Fraction

from errors import SheetError
from numfmt import display, literal_value, strip_blanks
from parser import ARITY, range_cells

EMPTY = None
_RANGE_VALUE = SheetError("#VALUE!")


def is_err(v):
    return isinstance(v, SheetError)


def is_num(v):
    return isinstance(v, Fraction)


def to_number(v):
    if is_num(v):
        return v
    if v is None:
        return Fraction(0)
    if isinstance(v, bool):
        return Fraction(int(v))
    q = literal_value(strip_blanks(v))
    return q if q is not None else SheetError("#VALUE!")


def to_text(v):
    if v is None:
        return ""
    if isinstance(v, bool):
        return "TRUE" if v else "FALSE"
    if is_num(v):
        return display(v)
    return v


def to_bool(v):
    if isinstance(v, bool):
        return v
    if v is None:
        return False
    if is_num(v):
        return v != 0
    t = strip_blanks(v).upper()
    if t == "TRUE":
        return True
    if t == "FALSE":
        return False
    return SheetError("#VALUE!")


def _fold(s):
    return s.translate(_LOWER)


_LOWER = {c: c + 32 for c in range(65, 91)}


def _kind(v):
    if is_num(v):
        return 0
    if isinstance(v, bool):
        return 2
    return 1


def compare(op, a, b):
    if a is None and b is None:
        c = 0
    else:
        if a is None:
            a = Fraction(0) if is_num(b) else (False if isinstance(b, bool) else "")
        if b is None:
            b = Fraction(0) if is_num(a) else (False if isinstance(a, bool) else "")
        ka, kb = _kind(a), _kind(b)
        if ka != kb:
            c = -1 if ka < kb else 1
        else:
            if ka == 1:
                a, b = _fold(a), _fold(b)
            c = (a > b) - (a < b)
    return {"=": c == 0, "<>": c != 0, "<": c < 0, "<=": c <= 0, ">": c > 0, ">=": c >= 0}[op]


def power(a, b):
    if b.denominator != 1 or abs(b) > 1000:
        return SheetError("#NUM!")
    if a == 0 and b < 0:
        return SheetError("#DIV/0!")
    return a ** int(b)


def arith(op, a, b):
    if op == "+":
        return a + b
    if op == "-":
        return a - b
    if op == "*":
        return a * b
    if op == "/":
        return SheetError("#DIV/0!") if b == 0 else a / b
    return power(a, b)


class Evaluator:
    def __init__(self, get):
        self.get = get  # (col, row) -> value

    def single(self, node):
        if node[0] == "range":
            return _RANGE_VALUE
        return self.eval(node)

    def eval(self, node):
        kind = node[0]
        if kind == "val":
            return node[1]
        if kind == "ref":
            return SheetError("#REF!") if node[1] is None else self.get(node[1])
        if kind == "range":
            return _RANGE_VALUE
        if kind == "name":
            return SheetError("#NAME?")
        if kind == "paren":
            return self.single(node[1])
        if kind in ("neg", "pos"):
            v = self.eval(node[1])
            if is_err(v):
                return v
            q = to_number(v)
            if is_err(q):
                return q
            return -q if kind == "neg" else q
        if kind == "bin":
            return self.binary(node[1], self.eval(node[2]), self.eval(node[3]))
        if kind == "call":
            return self.call(node[1], node[2])
        raise AssertionError(kind)

    def binary(self, op, a, b):
        if is_err(a):
            return a
        if is_err(b):
            return b
        if op == "&":
            return to_text(a) + to_text(b)
        if op in ("=", "<>", "<", "<=", ">", ">="):
            return compare(op, a, b)
        x = to_number(a)
        if is_err(x):
            return x
        y = to_number(b)
        if is_err(y):
            return y
        return arith(op, x, y)

    def values(self, args):
        """[(is_range_cell, value)] in order, ranges flattened."""
        out = []
        for arg in args:
            if arg[0] == "range":
                cells = range_cells(arg[1], arg[2])
                if cells is None:
                    out.append((False, SheetError("#REF!")))
                else:
                    out.extend((True, self.get(c)) for c in cells)
            else:
                out.append((False, self.eval(arg)))
        return out

    def call(self, name, args):
        if name not in ARITY:
            return SheetError("#NAME?")
        if name == "IF":
            test = self.single(args[0])
            if is_err(test):
                return test
            b = to_bool(test)
            if is_err(b):
                return b
            if b:
                return self.single(args[1])
            return self.single(args[2]) if len(args) == 3 else False
        if name == "IFERROR":
            v = self.single(args[0])
            return self.single(args[1]) if is_err(v) else v
        if name == "COUNT":
            return Fraction(sum(1 for _, v in self.values(args) if is_num(v)))
        single_only = name in ("NOT", "LEN", "ABS", "ROUND")
        if single_only:
            vals = [(False, self.single(a)) for a in args]
        else:
            vals = self.values(args)
        for _, v in vals:
            if is_err(v):
                return v
        if name in ("SUM", "AVERAGE", "MIN", "MAX"):
            nums = []
            for in_range, v in vals:
                if in_range:
                    if is_num(v):
                        nums.append(v)
                else:
                    q = to_number(v)
                    if is_err(q):
                        return q
                    nums.append(q)
            if name == "SUM":
                return sum(nums, Fraction(0))
            if name == "AVERAGE":
                return SheetError("#DIV/0!") if not nums else sum(nums, Fraction(0)) / len(nums)
            if not nums:
                return Fraction(0)
            return min(nums) if name == "MIN" else max(nums)
        if name in ("AND", "OR"):
            bools = []
            for in_range, v in vals:
                if in_range:
                    if isinstance(v, bool):
                        bools.append(v)
                    elif is_num(v):
                        bools.append(v != 0)
                else:
                    b = to_bool(v)
                    if is_err(b):
                        return b
                    bools.append(b)
            if not bools:
                return SheetError("#VALUE!")
            return all(bools) if name == "AND" else any(bools)
        if name == "CONCAT":
            return "".join(to_text(v) for _, v in vals)
        if name == "NOT":
            b = to_bool(vals[0][1])
            return b if is_err(b) else not b
        if name == "LEN":
            return Fraction(len(to_text(vals[0][1])))
        if name == "ABS":
            q = to_number(vals[0][1])
            return q if is_err(q) else abs(q)
        if name == "ROUND":
            x = to_number(vals[0][1])
            if is_err(x):
                return x
            p = to_number(vals[1][1])
            if is_err(p):
                return p
            places = int(p)  # toward zero
            if abs(places) > 10:
                return SheetError("#NUM!")
            scale = Fraction(10) ** places
            y = abs(x) * scale
            n = int(y)
            if y - n >= Fraction(1, 2):
                n += 1
            r = Fraction(n) / scale
            return -r if x < 0 else r
        return SheetError("#NAME?")

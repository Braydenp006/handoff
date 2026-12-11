"""Builds the check's cases and works out what the contract says they give.

Run as: python3 -I gen.py <this dir> <seed>  ->  JSON on stdout.
Uses only the reference engine next to it, never the worker's code.
"""

import json
import random
import sys

sys.path.insert(0, sys.argv[1])
sys.set_int_max_str_digits(0)
from fractions import Fraction  # noqa: E402

from errors import BadName, SheetError  # noqa: E402
from sheet import Sheet  # noqa: E402

rng = random.Random(int(sys.argv[2]))


def encode(v):
    if v is None:
        return ["empty"]
    if isinstance(v, bool):
        return ["bool", v]
    if isinstance(v, Fraction):
        return ["num", "%d/%d" % (v.numerator, v.denominator)]
    if isinstance(v, SheetError):
        return ["err", v.code]
    return ["text", v]


GRID = ["%s%d" % (c, r) for c in "ABC" for r in range(1, 5)]
BAD_REFS = ["A0", "A01", "ABC1", "AAA7", "B10000", "zzz3"]
FAR_REFS = ["ZZ9999", "zz1", "AB12", "d4"]


def spaced(s):
    return (" " * rng.choice([0, 0, 0, 1])) + s + (" " * rng.choice([0, 0, 0, 1]))


def case(name):
    r = rng.random()
    if r < 0.4:
        return name.lower()
    if r < 0.5:
        return name[0].lower() + name[1:]
    return name


def ref():
    r = rng.random()
    if r < 0.85:
        return case(rng.choice(GRID))
    if r < 0.93:
        return case(rng.choice(FAR_REFS))
    return rng.choice(BAD_REFS)


def rng_range():
    if rng.random() < 0.08:
        return rng.choice(["A1:A0", "ABC1:A2", "A1:J1001", "a1:B01"])
    a, b = rng.choice(GRID), rng.choice(GRID)
    return case(a) + ":" + case(b)


NUM_LITS = ["0", "1", "2", "3", "10", "2.5", ".5", "0.1", "1e2", "1E-3", "12.", "7", "4", "1.25",
            "0.000000000005", "0.00000000015", "1e20", "3"]
STR_LITS = ['""', '"abc"', '"ABC"', '" 4 "', '"3"', '"2.5e1"', '"TRUE"', '"false"', '"x""y"',
            '"-.5"', '"+2"', '"1e"', '"Ab"', '"b"', '" true "', '"0"', '"1e1234"']
FUNCS1 = ["SUM", "AVERAGE", "MIN", "MAX", "COUNT", "AND", "OR", "CONCAT"]


def literal():
    r = rng.random()
    if r < 0.5:
        return rng.choice(NUM_LITS)
    if r < 0.8:
        return rng.choice(STR_LITS)
    return rng.choice(["TRUE", "FALSE", "true", "False"])


def call(depth):
    r = rng.random()
    if r < 0.45:
        name = rng.choice(FUNCS1)
        args = [rng_range() if rng.random() < 0.4 else expr(depth + 1) for _ in range(rng.randint(1, 3))]
    elif r < 0.6:
        name = "IF"
        args = [expr(depth + 1), expr(depth + 1)] + ([expr(depth + 1)] if rng.random() < 0.6 else [])
        if rng.random() < 0.1:
            args[rng.randrange(len(args))] = rng_range()
    elif r < 0.7:
        name = "IFERROR"
        args = [expr(depth + 1), expr(depth + 1)]
        if rng.random() < 0.1:
            args[0] = rng_range()
    elif r < 0.9:
        name = rng.choice(["NOT", "LEN", "ABS"])
        args = [rng_range() if rng.random() < 0.08 else expr(depth + 1)]
    elif r < 0.96:
        name = "ROUND"
        args = [expr(depth + 1), rng.choice(["0", "1", "2", "-1", "1.9", "-1.5", "11", "10", '"2"', ref()])]
    else:
        name = rng.choice(["FOO", "SUMM", "Iff"])
        args = [expr(depth + 1) for _ in range(rng.randint(0, 2))]
    if rng.random() < 0.04:
        # wrong number of arguments
        args = args + [expr(depth + 1)] if name in ("NOT", "LEN", "ABS", "IFERROR", "ROUND") else []
    fname = rng.choice([name, name.lower(), name.title()])
    return fname + rng.choice(["", "", " "]) + "(" + ",".join(spaced(a) for a in args) + ")"


def expr(depth=0):
    if depth >= 3:
        r = rng.random()
        return literal() if r < 0.5 else ref()
    r = rng.random()
    if r < 0.18:
        return literal()
    if r < 0.38:
        return ref()
    if r < 0.43:
        return rng.choice(["foo", "x_1", "A1B"])
    if r < 0.63:
        return call(depth)
    if r < 0.7:
        return rng.choice(["-", "+", "--", "-+"]) + expr(depth + 1)
    if r < 0.76:
        return "(" + expr(depth + 1) + ")"
    if r < 0.8:
        return rng.choice(["-", ""]) + expr(depth + 2) + "^" + rng.choice(["2", "-1", "3", "0", "0.5", "-2", "-" + ref(), "1001"])
    op = rng.choice(["+", "-", "*", "/", "&", "&", "=", "<>", "<", "<=", ">", ">=", "*", "-"])
    return expr(depth + 1) + spaced(op) + expr(depth + 1)


CONSTS = ["3", " 2.50 ", "-.5", "1e2", "+7", "0.1", "1e-3", "abc", "3x", "'5", "'TRUE", "true",
          "FALSE\t", "1e1234", "٣", "Hello", "B", "a", "12.", " ", "0", "-0", "1/2", "'",
          "2.5E+1", "--1", "1e999"]


def mutate(f):
    if not f:
        return f
    i = rng.randrange(len(f))
    r = rng.random()
    if r < 0.4:
        return f[:i] + f[i + 1:]
    if r < 0.8:
        return f[:i] + rng.choice(list("(),:+*^&\"$!% 1aA.")) + f[i:]
    return f[:i]


def content():
    r = rng.random()
    if r < 0.25:
        return rng.choice(CONSTS)
    if r < 0.28:
        return ""
    f = expr()
    if rng.random() < 0.12:
        f = mutate(f)
    if rng.random() < 0.03:
        f = rng.choice(["", " ", "A1:B2", "SUM(1,)", "SUM(,1)", "1 2", "SUM()", "IF(1)", "NOT(1,2)"])
    return "=" + f


def sequence():
    ops = []
    for name in rng.sample(GRID, rng.randint(4, 10)):
        ops.append(["set", case(name), content()])
    for name in GRID:
        ops.append(["get", case(name)])
    for _ in range(rng.randint(1, 5)):
        name = rng.choice(GRID)
        ops.append(["set", case(name), content()])
        for name in rng.sample(GRID, 6):
            ops.append(["get", name])
    return ops


def run(ops):
    s = Sheet()
    out = []
    for op in ops:
        if op[0] == "set":
            s.set(op[1], op[2])
            out.append(op)
        else:
            v = s.value(op[1])
            d = s.display(op[1])
            if len(d) > 1200:
                return None
            out.append(["get", op[1], encode(v), d])
    return out


HAND = [
    # (cells, cell, display, kind)
    ({"A1": "=1/3"}, "A1", "0.3333333333"),
    ({"A1": "=2/3"}, "A1", "0.6666666667"),
    ({"A1": "=0.00000000005"}, "A1", "0"),
    ({"A1": "=0.00000000015"}, "A1", "0.0000000002"),
    ({"A1": "=-1/10^12"}, "A1", "0"),
    ({"A1": "=10^20"}, "A1", "100000000000000000000"),
    ({"A1": " 2.50 "}, "A1", "2.5"),
    ({"A1": "=-2^2"}, "A1", "-4"),
    ({"A1": "=2^-1"}, "A1", "0.5"),
    ({"A1": "=2^3^2"}, "A1", "512"),
    ({"A1": "=0^0"}, "A1", "1"),
    ({"A1": "=0^-1"}, "A1", "#DIV/0!"),
    ({"A1": "=2^0.5"}, "A1", "#NUM!"),
    ({"A1": "=1^1001"}, "A1", "#NUM!"),
    ({"A1": "=ROUND(2.5,0)"}, "A1", "3"),
    ({"A1": "=ROUND(-2.5,0)"}, "A1", "-3"),
    ({"A1": "=ROUND(1250,-2)"}, "A1", "1300"),
    ({"A1": "=ROUND(1.25,1.9)"}, "A1", "1.3"),
    ({"A1": "=ROUND(1,11)"}, "A1", "#NUM!"),
    ({"A1": '="x"+1/0'}, "A1", "#DIV/0!"),
    ({"A1": '=" 4 "*2'}, "A1", "8"),
    ({"A1": '="TRUE"+1'}, "A1", "#VALUE!"),
    ({"A1": "=TRUE+1"}, "A1", "2"),
    ({"A1": '="B"<"a"'}, "A1", "FALSE"),
    ({"A1": '=1<"0"'}, "A1", "TRUE"),
    ({"A1": '="z"<FALSE'}, "A1", "TRUE"),
    ({"A1": '=B1=""'}, "A1", "TRUE"),
    ({"A1": "=B1=0"}, "A1", "TRUE"),
    ({"A1": "=B1"}, "A1", "0"),
    ({"A1": '=IF(TRUE,B1)&"x"'}, "A1", "x"),
    ({"A1": "=IF(FALSE,1)"}, "A1", "FALSE"),
    ({"A1": '=IF(" true ",1,2)'}, "A1", "1"),
    ({"A1": '=IF("yes",1,2)'}, "A1", "#VALUE!"),
    ({"A1": "=IF(FALSE,1/0,2)"}, "A1", "2"),
    ({"C1": "=A1:B2"}, "C1", "#VALUE!"),
    ({"A2": "=SUM((B1:B2))"}, "A2", "#VALUE!"),
    ({"A1": "=SUM(A2:A3)", "A2": "x", "A3": "4"}, "A1", "4"),
    ({"A1": '=SUM(A2:A3,"x")', "A2": "1", "A3": "4"}, "A1", "#VALUE!"),
    ({"A1": '=SUM("x",A2:A3)', "A2": "=1/0"}, "A1", "#DIV/0!"),
    ({"A1": "=AVERAGE(B1:B2)"}, "A1", "#DIV/0!"),
    ({"A1": "=AVERAGE(B1)"}, "A1", "0"),
    ({"A1": "=MAX(B1:B3)", "B1": "x"}, "A1", "0"),
    ({"A1": '=COUNT(1,"3",1/0,B1:B2)', "B1": "5"}, "A1", "2"),
    ({"A1": "=AND(B1:B2)", "B1": "x"}, "A1", "#VALUE!"),
    ({"A1": "=OR(B1:B2,FALSE)", "B1": "2"}, "A1", "TRUE"),
    ({"A1": "=LEN(1/3)"}, "A1", "12"),
    ({"A1": "=CONCAT(B1:C1,1.50)", "B1": "TRUE"}, "A1", "TRUE1.5"),
    ({"A1": "=foo(1/0)"}, "A1", "#NAME?"),
    ({"A1": "=foo"}, "A1", "#NAME?"),
    ({"A1": "=NOT(1,2)"}, "A1", "#PARSE!"),
    ({"A1": "=IF(FALSE,NOT(1,2),1)"}, "A1", "#PARSE!"),
    ({"A1": "=SUM(1,)"}, "A1", "#PARSE!"),
    ({"A1": "="}, "A1", "#PARSE!"),
    ({"A1": "=A0"}, "A1", "#REF!"),
    ({"A1": "=A01+1"}, "A1", "#REF!"),
    ({"A1": "=SUM(A1:J1001)"}, "A1", "#REF!"),
    ({"A1": "=COUNT(A1:J1001)"}, "A1", "0"),
    ({"A1": "=IF(FALSE,A1,1)"}, "A1", "#CYCLE!"),
    ({"A1": "=SUM(A1:J1000)"}, "A1", "#CYCLE!"),
    ({"A1": "=B1", "B1": "=A1", "C1": "=IFERROR(B1,7)"}, "C1", "7"),
    ({"A1": "=B1", "B1": "=A1", "C1": "=B1+1"}, "C1", "#CYCLE!"),
    ({"A1": "'TRUE"}, "A1", "TRUE"),
    ({"A1": "1e1234"}, "A1", "1e1234"),
    ({"A1": "٣"}, "A1", "٣"),
    ({"A1": '="a""b"'}, "A1", 'a"b'),
    ({"A1": "=1 2"}, "A1", "#PARSE!"),
    ({"A1": "=1$"}, "A1", "#PARSE!"),
]


def main():
    hand = []
    for cells, target, want in HAND:
        ops = [["set", k, v] for k, v in cells.items()] + [["get", target]]
        got = run(ops)
        if got[-1][3] != want:
            sys.exit("reference disagrees with the contract on %r: %r" % (cells, got[-1][3]))
        hand.append(got)
    seqs = []
    while len(seqs) < 1500:
        got = run(sequence())
        if got is not None:
            seqs.append(got)
    json.dump({"hand": hand, "random": seqs}, sys.stdout)


main()

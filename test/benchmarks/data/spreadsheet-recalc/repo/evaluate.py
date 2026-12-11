"""Working out a formula tree."""

from errors import SheetError
from numfmt import display, literal_value


def number(v):
    if v is None:
        return 0.0
    if isinstance(v, bool):
        return float(v)
    if isinstance(v, float):
        return v
    n = literal_value(v)
    if n is None:
        raise ValueError(v)
    return n


def text(v):
    if v is None:
        return ""
    if isinstance(v, bool):
        return "TRUE" if v else "FALSE"
    if isinstance(v, float):
        return display(v)
    return v


def evaluate(node, sheet):
    kind = node[0]
    if kind == "val":
        return node[1]
    if kind == "ref":
        return sheet.value(node[1])
    if kind == "neg":
        return -number(evaluate(node[1], sheet))
    if kind == "range":
        return SheetError("#VALUE!")
    if kind == "call":
        return call(node[1], node[2], sheet)
    op, a, b = node[1], evaluate(node[2], sheet), evaluate(node[3], sheet)
    for v in (a, b):
        if isinstance(v, SheetError):
            return v
    try:
        if op == "&":
            return text(a) + text(b)
        if op in ("=", "<>", "<", "<=", ">", ">="):
            x, y = (number(a), number(b)) if not isinstance(a, str) else (a, b)
            return {"=": x == y, "<>": x != y, "<": x < y, "<=": x <= y,
                    ">": x > y, ">=": x >= y}[op]
        x, y = number(a), number(b)
        if op == "+":
            return x + y
        if op == "-":
            return x - y
        if op == "*":
            return x * y
        if op == "/":
            return x / y
        return x ** y
    except ZeroDivisionError:
        return SheetError("#DIV/0!")
    except (ValueError, TypeError):
        return SheetError("#VALUE!")


def cells(node, sheet):
    first, last = node[1], node[2]
    out = []
    for col in range(ord(first[0]), ord(last[0]) + 1):
        for row in range(int(first[1:]), int(last[1:]) + 1):
            out.append(sheet.value(chr(col) + str(row)))
    return out


def call(name, args, sheet):
    values = []
    for arg in args:
        values.extend(cells(arg, sheet) if arg[0] == "range" else [evaluate(arg, sheet)])
    for v in values:
        if isinstance(v, SheetError):
            return v
    if name == "SUM":
        return sum(number(v) for v in values if not isinstance(v, str))
    if name == "COUNT":
        return float(sum(1 for v in values if isinstance(v, float)))
    if name == "IF":
        return values[1] if values[0] else (values[2] if len(values) > 2 else False)
    if name == "CONCAT":
        return "".join(text(v) for v in values)
    if name == "LEN":
        return float(len(text(values[0])))
    return SheetError("#NAME?")

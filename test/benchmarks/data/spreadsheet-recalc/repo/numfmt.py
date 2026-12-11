"""Number literals and how numbers display."""

import re

_LITERAL = re.compile(r"[+-]?(\d+(\.\d*)?|\.\d+)([eE][+-]?\d+)?$")


def literal_value(text):
    """The value of a number literal, or None."""
    if not _LITERAL.match(text):
        return None
    return float(text)


def display(x):
    x = round(x, 10)
    if x == int(x):
        return str(int(x))
    return repr(x)

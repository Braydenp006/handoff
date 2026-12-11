"""Number literals and how numbers display."""

import re
from fractions import Fraction

_LITERAL = re.compile(r"[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]{1,3})?\Z")
_UNSIGNED = re.compile(r"(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]{1,3})?(?![0-9])")


def literal_value(text):
    """The exact value of a number literal (sign allowed), or None."""
    if not _LITERAL.match(text):
        return None
    sign = 1
    if text[0] in "+-":
        sign = -1 if text[0] == "-" else 1
        text = text[1:]
    mant, _, exp = text.replace("E", "e").partition("e")
    whole, _, frac = mant.partition(".")
    digits = (whole + frac) or "0"
    value = Fraction(int(digits), 10 ** len(frac))
    if exp:
        e = int(exp)
        value = value * 10 ** e if e >= 0 else value / 10 ** (-e)
    return sign * value


def scan_unsigned(text, pos):
    """The end of an unsigned number literal starting at pos, or None."""
    m = _UNSIGNED.match(text, pos)
    return m.end() if m else None


def strip_blanks(text):
    return text.strip(" \t")


def display(q):
    """A number's text: exact up to 10 places, else rounded half to even."""
    scaled = q * 10 ** 10
    if scaled.denominator == 1:
        n = scaled.numerator
    else:
        n = round(scaled)  # Fraction rounds ties to even
    if n == 0:
        return "0"
    sign = "-" if n < 0 else ""
    n = abs(n)
    whole, frac = divmod(n, 10 ** 10)
    frac_text = ("%010d" % frac).rstrip("0")
    return sign + str(whole) + ("." + frac_text if frac_text else "")

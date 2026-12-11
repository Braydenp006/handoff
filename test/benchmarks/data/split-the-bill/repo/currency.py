"""Currencies and their minor units."""

from decimal import Decimal

MINOR_UNITS = {"USD": 2, "EUR": 2, "CAD": 2, "JPY": 0, "CLP": 0, "KWD": 3, "BHD": 3}


def places(code):
    return MINOR_UNITS.get(code, 2)


def to_minor(amount, code):
    return int(round(float(amount) * 10 ** places(code)))


def from_minor(n, code):
    return Decimal(n) / (10 ** places(code))

"""Order arithmetic: line totals, discounts and the display helper.

Every amount in this package is an integer number of cents. Only the display
helper produces text, and both the report and the plugin path use it, so its
name is part of the package's contract.
"""

DISCOUNT_THRESHOLD_CENTS = 5000
DISCOUNT_DIVISOR = 20


def line_total(item):
    """Cents for one line: unit price times quantity."""
    return int(item["price_cents"]) * int(item["qty"])


def order_total(items):
    """Cents for every line, before discount."""
    return sum(line_total(item) for item in items)


def apply_discount(total_cents):
    """Take DISCOUNT_DIVISOR off orders at or above the threshold."""
    if total_cents >= DISCOUNT_THRESHOLD_CENTS:
        return total_cents - total_cents // DISCOUNT_DIVISOR
    return total_cents


def format_total(cents):
    """Render an integer number of cents as a currency string."""
    cents = int(cents)
    sign = "-" if cents < 0 else ""
    cents = abs(cents)
    return "%s$%d.%02d" % (sign, cents // 100, cents % 100)

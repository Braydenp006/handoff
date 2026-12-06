"""The plain-text order report."""

from shop import pricing
from shop.formatting import pad
from shop.pricing import format_total

NAME_WIDTH = 20
TOTAL_WIDTH = 24


def summarize(items):
    """The order total after discount, as one report line."""
    return pad("Total", TOTAL_WIDTH) + format_total(
        pricing.apply_discount(pricing.order_total(items))
    )


def build_report(items):
    """One line per item, then the discounted total."""
    lines = [
        pad(item["name"], NAME_WIDTH) + format_total(pricing.line_total(item))
        for item in items
    ]
    lines.append(summarize(items))
    return "\n".join(lines)

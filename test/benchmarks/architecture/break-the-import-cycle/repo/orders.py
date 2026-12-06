"""Open orders and their totals."""

from pricing import quote

# sku -> units claimed by orders that are still open
_OPEN = {}
_next_number = [1]


def pending_for(sku):
    """Units of ``sku`` claimed by open orders."""
    return _OPEN.get(sku, 0)


def total_for(lines):
    """The grand total in cents for ``lines``, a list of ``(sku, qty)``."""
    return quote(lines)["total_cents"]


def place_order(lines):
    """Open an order and record the units it claims."""
    priced = quote(lines)
    number = _next_number[0]
    _next_number[0] = number + 1
    for sku, qty in lines:
        _OPEN[sku] = _OPEN.get(sku, 0) + qty
    return {
        "id": "ORD-%04d" % number,
        "status": "open",
        "total_cents": priced["total_cents"],
        "items": priced["items"],
    }

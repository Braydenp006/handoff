"""Units on hand and reservations."""

from orders import pending_for

# sku -> units on hand
STOCK = {
    "A-100": 7,
    "B-200": 0,
    "C-300": 3,
}


def available(sku):
    """Units on hand for ``sku``, open orders included."""
    return STOCK[sku]


def committed(sku):
    """Units of ``sku`` that nothing has taken yet: on hand minus open orders."""
    return available(sku) - pending_for(sku)


def reserve(sku, qty):
    """Take ``qty`` units of ``sku`` off the shelf if enough are free."""
    if not isinstance(qty, int) or qty <= 0:
        raise ValueError("quantity must be a positive integer: %r" % (qty,))
    if committed(sku) < qty:
        return False
    STOCK[sku] -= qty
    return True

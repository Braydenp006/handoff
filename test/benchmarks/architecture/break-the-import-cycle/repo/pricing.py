"""List prices and order quotes."""

from inventory import available

# sku -> price in cents
PRICES = {
    "A-100": 1250,
    "B-200": 400,
    "C-300": 9900,
}

# Flat shipping charge, waived when the whole order can ship today.
SHIPPING_CENTS = 500


def unit_price(sku):
    """The list price of ``sku`` in cents."""
    return PRICES[sku]


def quote(lines):
    """Price ``lines``, a list of ``(sku, quantity)`` pairs.

    Returns ``subtotal_cents``, ``shipping_cents``, ``total_cents`` and one
    ``{"sku", "qty", "cents"}`` entry per line. Shipping is waived only when
    every line is covered by the units on hand.
    """
    items = []
    subtotal = 0
    shippable = True
    for sku, qty in lines:
        if not isinstance(qty, int) or qty <= 0:
            raise ValueError("quantity must be a positive integer: %r" % (qty,))
        line = unit_price(sku) * qty
        subtotal += line
        items.append({"sku": sku, "qty": qty, "cents": line})
        if available(sku) < qty:
            shippable = False
    shipping = 0 if shippable else SHIPPING_CENTS
    return {
        "subtotal_cents": subtotal,
        "shipping_cents": shipping,
        "total_cents": subtotal + shipping,
        "items": items,
    }

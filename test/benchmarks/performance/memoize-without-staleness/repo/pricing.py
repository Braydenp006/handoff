"""Invoice totals: the numbers a checkout asks for."""


def unit_price(catalog, sku):
    return catalog.price_of(sku)


def line_total(catalog, line):
    return line["qty"] * unit_price(catalog, line["sku"])


def invoice_total(catalog, lines):
    """The invoice total for `lines`, in integer cents."""
    total = 0
    for line in lines:
        total += line_total(catalog, line)
    return total

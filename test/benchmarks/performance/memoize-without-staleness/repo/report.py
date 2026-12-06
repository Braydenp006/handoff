"""The per-sku revenue report."""


def by_sku(catalog, lines):
    """Revenue per sku, in cents, ordered by first appearance in `lines`."""
    order = []
    totals = {}
    for line in lines:
        sku = line["sku"]
        if sku not in totals:
            order.append(sku)
            totals[sku] = 0
        totals[sku] += line["qty"] * catalog.price_of(sku)
    return [(sku, totals[sku]) for sku in order]

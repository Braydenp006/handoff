"""The price catalog.

Prices are integer cents. The catalog is mutated while it is being read:
promotions land and corrections come in, so `rows()` hands out a snapshot and
`set_price()` replaces an entry in place.
"""


class Catalog:
    """A sku -> price table that keeps insertion order."""

    def __init__(self, rows=()):
        self._rows = [(str(sku), int(price)) for sku, price in rows]

    def rows(self):
        """Every (sku, price) pair, in insertion order, as a snapshot."""
        return tuple(self._rows)

    def set_price(self, sku, price):
        """Set the price of `sku`, adding it at the end when it is new."""
        sku = str(sku)
        price = int(price)
        for index, (current, _) in enumerate(self._rows):
            if current == sku:
                self._rows[index] = (sku, price)
                return
        self._rows.append((sku, price))

    def price_of(self, sku):
        """The price of one sku, read through `self.rows()`."""
        sku = str(sku)
        for current, price in self.rows():
            if current == sku:
                return price
        raise KeyError(sku)

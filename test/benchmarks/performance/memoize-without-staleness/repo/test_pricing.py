"""Small cases for the checkout numbers; the size is what hurts, not the logic."""

import unittest

from catalog import Catalog
from pricing import invoice_total
from report import by_sku


class PricingTest(unittest.TestCase):
    def setUp(self):
        self.catalog = Catalog([("a", 250), ("b", 100)])
        self.lines = [{"sku": "a", "qty": 2}, {"sku": "b", "qty": 3}]

    def test_empty_invoice(self):
        self.assertEqual(invoice_total(self.catalog, []), 0)

    def test_lines(self):
        self.assertEqual(invoice_total(self.catalog, self.lines), 800)

    def test_price_change_is_seen(self):
        self.catalog.set_price("a", 300)
        self.assertEqual(invoice_total(self.catalog, self.lines), 900)

    def test_unknown_sku(self):
        with self.assertRaises(KeyError):
            invoice_total(self.catalog, [{"sku": "zz", "qty": 1}])

    def test_by_sku_order(self):
        lines = [{"sku": "b", "qty": 1}, {"sku": "a", "qty": 2}, {"sku": "b", "qty": 2}]
        self.assertEqual(by_sku(self.catalog, lines), [("b", 300), ("a", 500)])


if __name__ == "__main__":
    unittest.main()

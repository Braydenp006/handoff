"""The contract the storefront relies on."""

import unittest

import inventory
import orders
import pricing


class PricingTest(unittest.TestCase):
    def test_unit_price(self):
        self.assertEqual(pricing.unit_price("A-100"), 1250)
        self.assertEqual(pricing.unit_price("C-300"), 9900)
        with self.assertRaises(KeyError):
            pricing.unit_price("NOPE")

    def test_quote_waives_shipping(self):
        quoted = pricing.quote([("A-100", 2)])
        self.assertEqual(quoted["subtotal_cents"], 2500)
        self.assertEqual(quoted["shipping_cents"], 0)
        self.assertEqual(quoted["total_cents"], 2500)

    def test_quote_charges_shipping_for_backorders(self):
        quoted = pricing.quote([("A-100", 2), ("B-200", 1)])
        self.assertEqual(quoted["subtotal_cents"], 2900)
        self.assertEqual(quoted["shipping_cents"], 500)
        self.assertEqual(quoted["total_cents"], 3400)

    def test_quote_rejects_a_bad_quantity(self):
        with self.assertRaises(ValueError):
            pricing.quote([("A-100", 0)])


class InventoryTest(unittest.TestCase):
    def test_available(self):
        self.assertEqual(inventory.available("A-100"), 7)
        self.assertEqual(inventory.available("B-200"), 0)

    def test_reserve(self):
        self.assertTrue(inventory.reserve("C-300", 3))
        self.assertFalse(inventory.reserve("C-300", 1))
        with self.assertRaises(ValueError):
            inventory.reserve("C-300", -1)


class OrdersTest(unittest.TestCase):
    def test_total_for(self):
        self.assertEqual(orders.total_for([("C-300", 1)]), 9900)

    def test_place_order(self):
        placed = orders.place_order([("A-100", 2)])
        self.assertTrue(placed["id"].startswith("ORD-"))
        self.assertEqual(placed["status"], "open")
        self.assertEqual(placed["total_cents"], 2500)


if __name__ == "__main__":
    unittest.main()

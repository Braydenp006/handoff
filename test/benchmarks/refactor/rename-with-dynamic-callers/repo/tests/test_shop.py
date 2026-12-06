import unittest

from shop import plugins, pricing, report

ITEMS = [
    {"name": "Widget", "price_cents": 1299, "qty": 2},
    {"name": "Gizmo", "price_cents": 450, "qty": 4},
]

BIG_ORDER = [
    {"name": "Anvil", "price_cents": 259900, "qty": 1},
    {"name": "Rope", "price_cents": 1299, "qty": 3},
]


class PricingTests(unittest.TestCase):
    def test_order_total(self):
        self.assertEqual(pricing.order_total(ITEMS), 4398)

    def test_discount_below_threshold(self):
        self.assertEqual(pricing.apply_discount(4398), 4398)

    def test_discount_applies(self):
        self.assertEqual(
            pricing.apply_discount(pricing.order_total(BIG_ORDER)), 250608
        )


class ReportTests(unittest.TestCase):
    def test_build_report(self):
        self.assertEqual(
            report.build_report(ITEMS),
            "Widget              $25.98\n"
            "Gizmo               $18.00\n"
            "Total                   $43.98",
        )

    def test_discount_shows_in_the_total_line(self):
        lines = report.build_report(BIG_ORDER).splitlines()
        self.assertEqual(lines[-1], "Total                   $2506.08")


class HandlerTests(unittest.TestCase):
    def test_named_handler_renders_an_amount(self):
        self.assertEqual(plugins.run_handler("total", 4398), "$43.98")

    def test_handler_offset_is_applied(self):
        self.assertEqual(plugins.run_handler("discounted_total", 4398), "$42.78")


if __name__ == "__main__":
    unittest.main()

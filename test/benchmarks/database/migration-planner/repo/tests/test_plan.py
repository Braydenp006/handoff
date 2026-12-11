import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from migration import load  # noqa: E402
import plan  # noqa: E402

MANIFEST = """
0001_users:
0002_orders: 0001_users
0003_invoices: 0002_orders
"""


class PlanTest(unittest.TestCase):
    def test_upgrade_everything(self):
        self.assertEqual(plan.upgrade(load(MANIFEST), []),
                         ["0001_users", "0002_orders", "0003_invoices"])

    def test_downgrade_to_users(self):
        self.assertEqual(plan.downgrade(load(MANIFEST), ["0001_users", "0002_orders", "0003_invoices"],
                                        "0001_users"),
                         ["0003_invoices", "0002_orders"])


if __name__ == "__main__":
    unittest.main()

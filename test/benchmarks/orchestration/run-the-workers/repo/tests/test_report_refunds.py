import unittest

import report
import store


class ReportRefunds(unittest.TestCase):
    def test_the_day_has_what_was_given_back(self):
        store.reset()
        store.add_order({"id": 7, "tax": 1300, "lines": [{"sku": "tea", "price": 50, "quantity": 1}]})
        store.add_refund(7, 20)
        self.assertEqual(report.day(), {"orders": 1, "taken": 57, "refunded": 20, "kept": 37})


if __name__ == "__main__":
    unittest.main()

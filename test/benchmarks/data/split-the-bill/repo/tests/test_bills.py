import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from allocate import allocate  # noqa: E402
from currency import to_minor  # noqa: E402
from invoice import build  # noqa: E402


class BillTest(unittest.TestCase):
    def test_to_minor(self):
        self.assertEqual(to_minor("12.34", "USD"), 1234)

    def test_even_split(self):
        self.assertEqual(allocate(900, [1, 1, 1]), [300, 300, 300])

    def test_simple_invoice(self):
        bill = build([("tea", 2, "1.50")], "USD", tax_percent="10")
        self.assertEqual(bill["total"], 330)


if __name__ == "__main__":
    unittest.main()

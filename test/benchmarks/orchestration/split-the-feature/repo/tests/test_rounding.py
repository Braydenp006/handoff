import unittest

import orders


def order(price, tax):
    return {"id": 1, "tax": tax, "lines": [{"sku": "x", "price": price, "quantity": 1}]}


class Rounding(unittest.TestCase):
    def test_half_a_cent_of_tax_rounds_up(self):
        self.assertEqual(orders.total(order(50, 1300)), 57)   # 6.5 cents of tax
        self.assertEqual(orders.total(order(10, 500)), 11)    # 0.5

    def test_less_than_half_rounds_down(self):
        self.assertEqual(orders.total(order(33, 1300)), 37)   # 4.29


if __name__ == "__main__":
    unittest.main()

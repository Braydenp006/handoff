import unittest

import orders

ORDER = {"id": 7, "tax": 1300, "lines": [{"sku": "tea", "price": 50, "quantity": 3}, {"sku": "cup", "price": 900, "quantity": 1}]}


class Refund(unittest.TestCase):
    def test_a_refund_gives_back_the_tax_too(self):
        self.assertEqual(orders.refund(ORDER, {"tea": 1}), 57)
        self.assertEqual(orders.refund(ORDER, {"tea": 1, "cup": 1}), 1074)

    def test_more_than_was_bought_is_refused(self):
        with self.assertRaises(ValueError):
            orders.refund(ORDER, {"tea": 4})
        with self.assertRaises(ValueError):
            orders.refund(ORDER, {"milk": 1})


if __name__ == "__main__":
    unittest.main()

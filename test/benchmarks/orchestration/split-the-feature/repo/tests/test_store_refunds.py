import unittest

import store


class StoreRefunds(unittest.TestCase):
    def setUp(self):
        store.reset()

    def test_refunds_are_kept_per_order_in_the_order_they_came(self):
        store.add_refund(7, 57)
        store.add_refund(8, 10)
        store.add_refund(7, 20)
        self.assertEqual(store.refunds_for(7), [57, 20])
        self.assertEqual(store.refunds_for(9), [])

    def test_reset_forgets_them(self):
        store.add_refund(7, 57)
        store.reset()
        self.assertEqual(store.refunds_for(7), [])


if __name__ == "__main__":
    unittest.main()

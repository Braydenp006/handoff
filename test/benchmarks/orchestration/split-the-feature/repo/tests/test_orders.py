import unittest

import api
import report
import store

CLERK = {"role": "clerk"}


class Orders(unittest.TestCase):
    def setUp(self):
        store.reset()

    def test_an_order_is_kept_and_reported(self):
        body = {"id": 1, "tax": 1300, "lines": [{"sku": "tea", "price": 500, "quantity": 2}]}
        self.assertEqual(api.handle("POST", "/orders", CLERK, body), (201, {"id": 1, "total": 1130}))
        day = report.day()
        self.assertEqual((day["orders"], day["taken"]), (1, 1130))

    def test_strangers_may_not_order(self):
        self.assertEqual(api.handle("POST", "/orders", {}, {"id": 2})[0], 403)


if __name__ == "__main__":
    unittest.main()

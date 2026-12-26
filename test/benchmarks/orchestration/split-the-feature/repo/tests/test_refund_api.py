import unittest

import api
import store

ORDER = {"id": 7, "tax": 1300, "lines": [{"sku": "tea", "price": 50, "quantity": 3}]}
MANAGER, CLERK = {"role": "manager"}, {"role": "clerk"}


class RefundApi(unittest.TestCase):
    def setUp(self):
        store.reset()
        store.add_order(ORDER)

    def test_a_manager_refunds(self):
        self.assertEqual(api.handle("POST", "/refunds", MANAGER, {"order": 7, "items": {"tea": 1}}), (201, {"order": 7, "refund": 57}))
        self.assertEqual(store.refunds_for(7), [57])

    def test_a_clerk_may_not(self):
        self.assertEqual(api.handle("POST", "/refunds", CLERK, {"order": 7, "items": {"tea": 1}})[0], 403)
        self.assertEqual(store.refunds_for(7), [])

    def test_what_cannot_be_refunded(self):
        self.assertEqual(api.handle("POST", "/refunds", MANAGER, {"order": 99, "items": {}})[0], 404)
        self.assertEqual(api.handle("POST", "/refunds", MANAGER, {"order": 7, "items": {"tea": 9}})[0], 400)


if __name__ == "__main__":
    unittest.main()

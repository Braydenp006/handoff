import unittest

import loans

LOAN = {"member": 1, "book": 9, "due": 21, "renewed": 0}


class Renew(unittest.TestCase):
    def test_from_the_day_it_was_due(self):
        self.assertEqual(loans.renew(LOAN, 10)["due"], 42)

    def test_only_twice(self):
        with self.assertRaises(ValueError):
            loans.renew({**LOAN, "renewed": 2}, 10)

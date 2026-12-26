import unittest

import fees


class Fee(unittest.TestCase):
    def test_the_first_days_are_free(self):
        self.assertEqual([fees.fee(n) for n in (-1, 0, 1, 2)], [0, 0, 0, 0])

    def test_it_stops_at_the_most(self):
        self.assertEqual(fees.fee(400), 1000)

import unittest

import cache
import db
from service import display_name


class DisplayNameTest(unittest.TestCase):
    def setUp(self):
        cache.clear()
        self.alpha = db.connect("alpha")
        db.setup(self.alpha, "Alice")
        self.beta = db.connect("beta")
        db.setup(self.beta, "Bob")

    def test_alpha(self):
        self.assertEqual(display_name(self.alpha, 1), "Alice")

    def test_beta(self):
        self.assertEqual(display_name(self.beta, 1), "Bob")


if __name__ == "__main__":
    unittest.main()

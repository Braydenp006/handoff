import unittest

from paginate import page


class PageTest(unittest.TestCase):
    def test_first_page(self):
        self.assertEqual(page(list(range(1, 8)), 0, 3), [1, 2, 3])

    def test_last_partial_page(self):
        self.assertEqual(page(list(range(1, 8)), 2, 3), [7])


if __name__ == "__main__":
    unittest.main()

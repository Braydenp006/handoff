import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import regex  # noqa: E402


class RegexTest(unittest.TestCase):
    def test_literal(self):
        self.assertEqual(regex.search("bc", "abcd"), (1, 3))

    def test_star_is_greedy(self):
        self.assertEqual(regex.search("a*", "aaab"), (0, 3))

    def test_alternation(self):
        self.assertEqual(regex.search("cat|dog", "hotdog"), (3, 6))

    def test_no_match(self):
        self.assertIsNone(regex.search("x", "abc"))

    def test_fullmatch(self):
        self.assertTrue(regex.fullmatch("a+b", "aaab"))


if __name__ == "__main__":
    unittest.main()

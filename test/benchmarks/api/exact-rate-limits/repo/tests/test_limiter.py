import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from limiter import Limiter  # noqa: E402


class Clock:
    def __init__(self):
        self.t = 0

    def now(self):
        return self.t


class LimiterTest(unittest.TestCase):
    def test_burst_then_deny(self):
        limiter = Limiter(1, 2, Clock())
        self.assertTrue(limiter.acquire("a").allowed)
        self.assertTrue(limiter.acquire("a").allowed)
        self.assertFalse(limiter.acquire("a").allowed)

    def test_refill(self):
        clock = Clock()
        limiter = Limiter(1, 1, clock)
        limiter.acquire("a")
        clock.t = 1
        self.assertTrue(limiter.acquire("a").allowed)


if __name__ == "__main__":
    unittest.main()

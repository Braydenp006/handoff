import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from cache import Cache  # noqa: E402
from clock import FakeClock  # noqa: E402


class CacheTest(unittest.TestCase):
    def test_put_and_get(self):
        cache = Cache(10, FakeClock())
        cache.put("a", "xyz")
        self.assertEqual(cache.get("a"), "xyz")
        self.assertEqual(cache.total_weight(), 3)

    def test_capacity_evicts_oldest(self):
        cache = Cache(4, FakeClock())
        cache.put("a", "xx")
        cache.put("b", "xx")
        cache.put("c", "xx")
        self.assertNotIn("a", cache)
        self.assertEqual(len(cache), 2)


if __name__ == "__main__":
    unittest.main()

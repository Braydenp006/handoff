"""The cases the dashboard hit so far."""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from fetch import Response, fetch, is_allowed


class AllowlistTest(unittest.TestCase):
    def test_our_own_host(self):
        self.assertTrue(is_allowed("https://api.example.com/v1/status"))

    def test_somebody_elses_host(self):
        self.assertFalse(is_allowed("https://evil.test/v1/status"))


class FetchTest(unittest.TestCase):
    def test_returns_the_response(self):
        seen = []

        def opener(url):
            seen.append(url)
            return Response(200, {"Content-Type": "application/json"}, b"{}")

        response = fetch("https://api.example.com/v1/status", opener=opener)
        self.assertEqual(response.status, 200)
        self.assertEqual(seen, ["https://api.example.com/v1/status"])


if __name__ == "__main__":
    unittest.main()

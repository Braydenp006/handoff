"""Tests for metering. The suite is discovered with `python3 -m unittest`.

Extend this file; check.sh runs it against the module and against a handful of
deliberately broken copies of it.
"""

import unittest

from metering.usage import billable_units


class SmokeTest(unittest.TestCase):
    def test_one_reading_is_not_usage(self):
        self.assertEqual(billable_units([7]), 0)


if __name__ == "__main__":
    unittest.main()

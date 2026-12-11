import sys
import unittest
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from schedule import next_fire  # noqa: E402

TORONTO = ZoneInfo("America/Toronto")


class NextFireTest(unittest.TestCase):
    def test_daily(self):
        after = datetime(2026, 6, 1, 12, 0, tzinfo=TORONTO)
        self.assertEqual(next_fire("30 9 * * *", after, "America/Toronto"),
                         datetime(2026, 6, 2, 9, 30, tzinfo=TORONTO))

    def test_strictly_after(self):
        after = datetime(2026, 6, 1, 9, 30, tzinfo=TORONTO)
        self.assertEqual(next_fire("30 9 * * *", after, "America/Toronto"),
                         datetime(2026, 6, 2, 9, 30, tzinfo=TORONTO))


if __name__ == "__main__":
    unittest.main()

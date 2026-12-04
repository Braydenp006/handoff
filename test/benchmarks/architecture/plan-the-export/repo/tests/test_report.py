import unittest

from report import monthly_report


class ReportTest(unittest.TestCase):
    def test_shape(self):
        report = monthly_report()
        self.assertEqual(report["month"], "2026-11")
        self.assertEqual(report["revenue_cents"], 4812000)
        self.assertEqual(report["orders"], 312)


if __name__ == "__main__":
    unittest.main()

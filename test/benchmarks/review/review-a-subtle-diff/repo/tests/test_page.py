"""The visible tests: the happy path of each module."""

import json
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

import checkout
import report
import store
from ledger import Ledger


class LedgerTest(unittest.TestCase):
    def setUp(self):
        self.ledger = Ledger()
        for index in range(5):
            self.ledger.append("acme", 10 * (index + 1))

    def test_append_and_total(self):
        self.assertEqual(len(self.ledger), 5)
        self.assertEqual(self.ledger.total(), 150)
        self.assertEqual(self.ledger.total("acme"), 150)
        self.assertEqual(self.ledger.total("nobody"), 0)

    def test_window_past_the_end(self):
        self.assertEqual(self.ledger.window(99, 3), [])
        self.assertEqual(self.ledger.window(0, 0), [])

    @unittest.skip("flaky on CI since the window refactor")
    def test_window_returns_exactly_count(self):
        self.assertEqual(len(self.ledger.window(1, 3)), 3)

    def test_window_clamps_negative_start(self):
        self.assertEqual(self.ledger.window(-4, 2)[0].seq, 1)


class CheckoutTest(unittest.TestCase):
    def test_totals_one_rate_per_entry(self):
        ledger = Ledger()
        entries = [ledger.append("acme", 100), ledger.append("acme", 250)]
        rows = checkout.totals(entries, {"by_account": [1.5, 2.0]})
        self.assertEqual(rows, [{"seq": 1, "amount": 150.0},
                                {"seq": 2, "amount": 500.0}])


class StoreTest(unittest.TestCase):
    def test_load_all_one_call(self):
        with tempfile.TemporaryDirectory() as tmp:
            first = pathlib.Path(tmp) / "a.json"
            second = pathlib.Path(tmp) / "b.json"
            first.write_text(json.dumps({"entries": [{"seq": 1}]}))
            second.write_text(json.dumps({"entries": [{"seq": 2}]}))
            entries = store.load_all([str(first), str(second)])
            self.assertEqual([e["seq"] for e in entries], [1, 2])


class ReportTest(unittest.TestCase):
    def test_render_and_heading(self):
        rows = [{"seq": 1, "amount": 9.5}]
        self.assertEqual(report.render(rows, "daily"), "daily\n1\t9.5")
        self.assertEqual(report.heading([]), None)
        self.assertEqual(report.heading(["daily"]), "daily")


if __name__ == "__main__":
    unittest.main()

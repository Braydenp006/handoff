import unittest

from exporters import export, load_all


class ExporterTest(unittest.TestCase):
    def setUp(self):
        load_all()

    def test_json(self):
        rows = [{"b": 1, "a": 2}]
        self.assertEqual(export("json", rows), '[{"a":2,"b":1}]')

    def test_unknown(self):
        with self.assertRaises(ValueError):
            export("nope", [])


if __name__ == "__main__":
    unittest.main()

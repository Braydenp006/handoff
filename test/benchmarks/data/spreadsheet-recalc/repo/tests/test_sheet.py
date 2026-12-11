import sys
import unittest

sys.path.insert(0, ".")

from errors import BadName, SheetError  # noqa: E402
from sheet import Sheet  # noqa: E402


class SheetTest(unittest.TestCase):
    def test_arithmetic(self):
        s = Sheet()
        s.set("A1", "4")
        s.set("A2", "=A1*2+1")
        self.assertEqual(s.display("A2"), "9")

    def test_text_and_concat(self):
        s = Sheet()
        s.set("A1", "hello")
        s.set("A2", '=A1&" world"')
        self.assertEqual(s.value("A2"), "hello world")

    def test_sum_range(self):
        s = Sheet()
        for i, v in enumerate(["1", "2", "x"], 1):
            s.set("B%d" % i, v)
        s.set("C1", "=SUM(B1:B3)")
        self.assertEqual(s.display("C1"), "3")

    def test_division_by_zero(self):
        s = Sheet()
        s.set("A1", "=1/0")
        self.assertEqual(s.value("A1"), SheetError("#DIV/0!"))

    def test_bad_name(self):
        with self.assertRaises(BadName):
            Sheet().value("A-1")


if __name__ == "__main__":
    unittest.main()

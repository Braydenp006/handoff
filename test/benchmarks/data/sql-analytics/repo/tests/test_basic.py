"""A few smoke tests. They pass on the prototype; they are not the contract."""

import unittest

from minisql import Database, SqlError


def db():
    d = Database()
    d.create_table("t1", [("a", "INTEGER"), ("b", "TEXT")])
    d.insert("t1", [(1, "x"), (2, "y"), (3, None)])
    return d


class Basic(unittest.TestCase):
    def test_where_and_order(self):
        self.assertEqual(db().query("SELECT a, b FROM t1 WHERE a >= 2 ORDER BY a DESC"),
                         [(3, None), (2, "y")])

    def test_arithmetic(self):
        self.assertEqual(db().query("SELECT a * 2 + 1 FROM t1 ORDER BY 1"), [(3,), (5,), (7,)])

    def test_null(self):
        self.assertEqual(db().query("SELECT a FROM t1 WHERE b IS NULL"), [(3,)])

    def test_unknown_column(self):
        with self.assertRaises(SqlError):
            db().query("SELECT nosuch FROM t1")


if __name__ == "__main__":
    unittest.main()

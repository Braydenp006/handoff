import unittest

import export


class Csv(unittest.TestCase):
    def test_a_line_for_each_loan(self):
        self.assertEqual(export.to_csv([{"member": 1, "book": "a,b", "due": 30}]), 'member,book,due\n1,"a,b",30\n')

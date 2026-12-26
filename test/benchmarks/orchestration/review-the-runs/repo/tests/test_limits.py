import unittest

import limits


class Kinds(unittest.TestCase):
    def test_each_kind_has_its_own_number(self):
        for kind, most in (("adult", 5), ("child", 3), ("staff", 20)):
            member = {"id": 1, "kind": kind}
            self.assertTrue(limits.allowed(member, [{"member": 1}] * (most - 1)))
            self.assertFalse(limits.allowed(member, [{"member": 1}] * most))

    def test_without_a_kind_it_is_an_adult(self):
        self.assertFalse(limits.allowed({"id": 1}, [{"member": 1}] * 5))

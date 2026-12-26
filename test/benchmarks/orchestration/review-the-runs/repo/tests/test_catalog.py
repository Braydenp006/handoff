import unittest

import catalog


class Search(unittest.TestCase):
    def setUp(self):
        catalog.reset()
        catalog.add_book(1, "The Sea", "Ann Reed")
        catalog.add_book(2, "Birds", "Sea Holm")
        catalog.add_book(3, "Maps", "Jo Lind")

    def test_title_or_author_in_order_of_title(self):
        self.assertEqual([b["id"] for b in catalog.search("sea")], [2, 1])

    def test_nothing_finds_nothing(self):
        self.assertEqual(catalog.search("  "), [])

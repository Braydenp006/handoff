import unittest

from app.service import Greeter


class GreetTest(unittest.TestCase):
    def test_each_locale_keeps_its_own_greeting(self):
        greeter = Greeter()
        self.assertEqual(greeter.greet("Ana", "pt"), "Olá, Ana!")
        self.assertEqual(greeter.greet("Ana", "en"), "Hello, Ana!")

    def test_unknown_locale_is_rejected(self):
        with self.assertRaises(ValueError):
            Greeter().greet("Ana", "xx")


if __name__ == "__main__":
    unittest.main()

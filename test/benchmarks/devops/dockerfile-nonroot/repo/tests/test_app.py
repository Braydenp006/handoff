import unittest

import app


class HandlerTest(unittest.TestCase):
    def test_handler_is_a_class(self):
        self.assertTrue(hasattr(app, "Handler"))


if __name__ == "__main__":
    unittest.main()

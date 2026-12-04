"""Behaviour of app.settings and app.port."""

import os
import tempfile
import unittest

import app


class SettingsTest(unittest.TestCase):
    def setUp(self):
        handle, self.path = tempfile.mkstemp(suffix=".conf")
        os.close(handle)

    def tearDown(self):
        os.remove(self.path)

    def write(self, text):
        with open(self.path, "w") as handle:
            handle.write(text)

    def test_defaults_without_a_file(self):
        self.assertEqual(app.settings(), {"host": "localhost", "port": "8000"})

    def test_file_overrides_the_defaults(self):
        self.write("host=example.com\nport=9000\n")
        got = app.settings(self.path)
        self.assertEqual(got["host"], "example.com")
        self.assertEqual(got["port"], "9000")

    def test_blanks_and_comments_are_skipped(self):
        self.write("# comment\n\nhost=example.com\n")
        self.assertEqual(app.settings(self.path)["host"], "example.com")

    def test_port_is_an_int(self):
        self.write("port=9000\n")
        self.assertEqual(app.port(self.path), 9000)

    def test_unknown_keys_are_kept(self):
        self.write("extra=1\n")
        self.assertEqual(app.settings(self.path)["extra"], "1")


if __name__ == "__main__":
    unittest.main()

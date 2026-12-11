import hashlib
import hmac
import json
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import b64  # noqa: E402
from errors import InvalidToken  # noqa: E402
from keys import Key, Keyring  # noqa: E402
from verifier import verify  # noqa: E402

SECRET = b"s3cret"


def sign(header, payload, secret=SECRET):
    head = b64.encode(json.dumps(header).encode())
    body = b64.encode(json.dumps(payload).encode())
    sig = hmac.new(secret, (head + "." + body).encode(), hashlib.sha256).digest()
    return head + "." + body + "." + b64.encode(sig)


class VerifyTest(unittest.TestCase):
    def setUp(self):
        self.ring = Keyring([Key("k1", SECRET)], default="k1")

    def test_good_token(self):
        token = sign({"alg": "HS256", "kid": "k1"}, {"sub": "ann", "exp": 2000})
        self.assertEqual(verify(token, self.ring, now=1000)["sub"], "ann")

    def test_wrong_secret(self):
        token = sign({"alg": "HS256"}, {"exp": 2000}, secret=b"other")
        with self.assertRaises(InvalidToken) as caught:
            verify(token, self.ring, now=1000)
        self.assertEqual(caught.exception.reason, "bad_signature")


if __name__ == "__main__":
    unittest.main()

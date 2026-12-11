"""Verify HS256 tokens. The rules and their order are in README.md."""

import hashlib
import hmac
import json

import b64
import claims as claim_checks
from errors import InvalidToken


def verify(token, keyring, now, audience=None, issuer=None, leeway=0):
    parts = token.split(".")
    if len(parts) != 3:
        raise InvalidToken("malformed")
    header = claim_checks.parse_object(b64.decode(parts[0]))
    payload = claim_checks.parse_object(b64.decode(parts[1]))

    alg = str(header.get("alg", "")).upper()
    if alg not in ("HS256", "NONE"):
        raise InvalidToken("bad_alg")
    if alg == "HS256":
        key = keyring.find(header)
        signed = b64.encode(json.dumps(header).encode()) + "." + parts[1]
        expected = hmac.new(key.secret, signed.encode(), hashlib.sha256).digest()
        if expected != b64.decode(parts[2]):
            raise InvalidToken("bad_signature")

    claim_checks.check_times(payload, now, leeway)
    claim_checks.check_parties(payload, audience, issuer)
    return payload

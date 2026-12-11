"""Claim checks that run after the signature is known to be good."""

import json

from errors import InvalidToken


def parse_object(raw):
    """A JSON object from bytes."""
    try:
        value = json.loads(raw)
    except ValueError:
        raise InvalidToken("malformed") from None
    if not isinstance(value, dict):
        raise InvalidToken("malformed")
    return value


def check_times(claims, now, leeway):
    if "exp" in claims and now > claims["exp"] + leeway:
        raise InvalidToken("expired")
    if "nbf" in claims and now < claims["nbf"]:
        raise InvalidToken("not_yet_valid")


def check_parties(claims, audience, issuer):
    if issuer is not None and claims.get("iss") != issuer:
        raise InvalidToken("bad_issuer")
    if audience is not None and claims.get("aud") != audience:
        raise InvalidToken("bad_audience")

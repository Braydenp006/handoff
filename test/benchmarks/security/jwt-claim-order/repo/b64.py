"""Unpadded base64url."""

import base64

from errors import InvalidToken


def decode(segment):
    """Bytes of one base64url segment."""
    try:
        return base64.urlsafe_b64decode(segment + "=" * (-len(segment) % 4))
    except ValueError:
        raise InvalidToken("malformed") from None


def encode(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")

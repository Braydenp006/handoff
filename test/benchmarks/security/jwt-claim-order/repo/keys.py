"""Signing keys, looked up by kid."""

from errors import InvalidToken


class Key:
    def __init__(self, kid, secret, retired_at=None):
        self.kid = kid
        self.secret = secret
        self.retired_at = retired_at


class Keyring:
    def __init__(self, keys, default=None):
        self._keys = {key.kid: key for key in keys}
        self.default = default

    def find(self, header):
        """The key the header asks for, falling back to the default key."""
        key = self._keys.get(header.get("kid"), self._keys.get(self.default))
        if key is None:
            raise InvalidToken("unknown_key")
        return key

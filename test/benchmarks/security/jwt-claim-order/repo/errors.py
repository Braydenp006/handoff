"""The one exception verify raises."""

REASONS = (
    "malformed", "bad_alg", "unknown_key", "bad_signature", "retired_key",
    "expired", "not_yet_valid", "bad_issuer", "bad_audience",
)


class InvalidToken(Exception):
    def __init__(self, reason):
        if reason not in REASONS:
            raise ValueError("unknown reason %r" % (reason,))
        super().__init__(reason)
        self.reason = reason

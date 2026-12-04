"""Verify webhook deliveries."""

import hashlib
import hmac


def parse_header(header):
    parts = dict(part.split("=", 1) for part in header.split(","))
    return parts


def verify(payload, header, secret, now):
    parts = parse_header(header)
    signature = parts["v1"]
    timestamp = parts["t"]
    expected = hmac.new(secret.encode(), payload, hashlib.sha256).hexdigest()
    return hmac.compare_digest(signature, expected)

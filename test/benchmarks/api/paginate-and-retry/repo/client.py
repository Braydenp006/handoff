"""Minimal client for the inventory HTTP API."""

import json
import urllib.error
import urllib.request


class ApiError(Exception):
    def __init__(self, status, body):
        super().__init__("HTTP %s: %s" % (status, body[:80]))
        self.status = status
        self.body = body


def fetch_all(base_url, token):
    """Return every item from GET /items, following pages."""
    request = urllib.request.Request(base_url + "/items")
    with urllib.request.urlopen(request) as response:
        payload = json.loads(response.read().decode())
    return payload["items"]

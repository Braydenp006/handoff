"""Client for the listing API. The wire format is in README.md."""

import json
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import urlopen

from pagination import next_offset


class ApiError(Exception):
    """A response the client could not turn into items."""

    def __init__(self, status, body):
        super().__init__("HTTP %s: %s" % (status, body))
        self.status = status
        self.body = body


def fetch_page(base_url, query, timeout=2.0):
    """One page of items."""
    url = "%s/items?%s" % (base_url.rstrip("/"), urlencode(query))
    try:
        with urlopen(url, timeout=timeout) as response:
            body = response.read().decode("utf-8", "replace")
    except HTTPError as exc:
        raise ApiError(exc.code, exc.read().decode("utf-8", "replace"))
    try:
        return json.loads(body)
    except ValueError:
        raise ApiError(200, body)


def list_all(base_url, limit=2, timeout=2.0):
    """Every listed item, newest first."""
    offset = 0
    items = []
    while True:
        payload = fetch_page(base_url, {"offset": offset, "limit": limit}, timeout)
        items.extend(payload["items"])
        if payload["next"] is None:
            return items
        offset = next_offset(offset, limit)

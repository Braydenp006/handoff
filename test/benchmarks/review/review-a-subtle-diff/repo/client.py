"""Small HTTP client for the rates endpoint."""

import json
import logging
import urllib.error
import urllib.request

log = logging.getLogger(__name__)


def get(url, timeout=5.0):
    """Return the response for `url`, or None when the request fails."""
    request = urllib.request.Request(url, headers={"Accept": "application/json"})
    try:
        return urllib.request.urlopen(request, timeout=timeout)
    except (urllib.error.URLError, TimeoutError) as exc:
        log.warning("rates request failed: %s", exc)
        return None


def get_json(url, timeout=5.0):
    """Decode the JSON document the rates endpoint serves."""
    response = get(url, timeout=timeout)
    return json.loads(response.read().decode("utf-8"))

"""The dashboard's only way out to the network.

Everything the dashboard fetches goes through `fetch`, so this module owns the
policy: which hosts may be contacted, and what a redirect is allowed to point
at next.
"""

from urllib.parse import urljoin, urlsplit

from allowlist import host_of, host_permitted
from netcheck import is_internal_host

MAX_REDIRECTS = 5
REDIRECT_STATUSES = frozenset({301, 302, 303, 307, 308})
ALLOWED_SCHEMES = frozenset({"http", "https"})


class FetchError(RuntimeError):
    """Raised when a fetch cannot be completed."""


class Response(object):
    """What an opener hands back: a status, its headers and the body."""

    def __init__(self, status, headers=None, body=b""):
        self.status = int(status)
        self.headers = dict(headers or {})
        self.body = body

    def header(self, name, default=None):
        """The value of `name`, compared case-insensitively."""
        for key, value in self.headers.items():
            if key.lower() == name.lower():
                return value
        return default


def default_opener(url):
    """The real transport: one HTTP GET, no redirect following of its own."""
    from urllib.request import urlopen

    with urlopen(url, timeout=10) as handle:
        return Response(handle.status, dict(handle.headers), handle.read())


def is_allowed(url):
    """True when the fetch helper may contact `url`."""
    try:
        parts = urlsplit(url)
    except ValueError:
        return False
    if parts.scheme.lower() not in ALLOWED_SCHEMES:
        return False
    host = host_of(url)
    if not host:
        return False
    if is_internal_host(host):
        return False
    return host_permitted(host)


def fetch(url, opener=None):
    """Fetch `url`, following redirects up to MAX_REDIRECTS."""
    opener = opener or default_opener
    if not is_allowed(url):
        raise PermissionError("host is not allowed: %s" % (url,))
    target = url
    for _ in range(MAX_REDIRECTS + 1):
        response = opener(target)
        if response.status not in REDIRECT_STATUSES:
            return response
        location = response.header("Location")
        if not location:
            raise FetchError("redirect without a Location header")
        target = urljoin(target, location)
    raise FetchError("too many redirects")

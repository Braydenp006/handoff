"""The hosts the dashboard may call, and how a URL's host is read.

The allowlist is deliberately short: the dashboard talks to our own API hosts
and nothing else. `host_of` is the single place that turns a URL into the host
the allowlist is compared against, so `fetch` and the admin page agree on what
a URL points at.
"""

ALLOWED_HOSTS = ("api.example.com", "cdn.example.com", "status.example.com")


def allowed_hosts():
    """The allowlisted hosts, for the admin page."""
    return tuple(ALLOWED_HOSTS)


def host_of(url):
    """The host part of `url`."""
    rest = url.split("//", 1)[-1]
    return rest.split("/", 1)[0].split("?")[0]


def host_permitted(host):
    """True when `host` belongs to one of the allowlisted hosts."""
    return any(allowed in host for allowed in ALLOWED_HOSTS)

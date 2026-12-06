"""Addresses the fetch helper must never contact.

The dashboard runs inside the private network, so a URL that points at a
loopback, private, link-local or unspecified address reaches things the
allowlist was never meant to expose: the admin port on the same box, the
metadata service, other tenants.
"""

PRIVATE_PREFIXES = ("127.", "10.", "192.168.", "169.254.", "172.16.")

INTERNAL_NAMES = ("localhost",)


def is_internal_host(host):
    """True when `host` is a loopback, private or link-local address."""
    name = (host or "").strip().lower()
    if name in INTERNAL_NAMES:
        return True
    return name.startswith(PRIVATE_PREFIXES)

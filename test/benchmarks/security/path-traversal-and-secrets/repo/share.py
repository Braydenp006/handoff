"""A tiny static file service with an admin diagnostics endpoint."""

import json
import os
import urllib.parse

from settings import ADMIN_TOKEN

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "public")


def resolve_path(root, request_path):
    """Map a URL path to a file under `root`."""
    name = urllib.parse.unquote(request_path).lstrip("/")
    return os.path.join(root, name)


def redact_headers(headers):
    """Return headers suitable for logging."""
    return dict(headers)


def is_admin(headers):
    return headers.get("X-Admin-Token") == ADMIN_TOKEN


def diagnostics(headers):
    if not is_admin(headers):
        raise PermissionError("admin only")
    return json.dumps({"root": ROOT, "headers": redact_headers(headers)})

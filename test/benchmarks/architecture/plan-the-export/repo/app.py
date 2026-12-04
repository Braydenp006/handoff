"""Request router for the storefront API."""

from auth import require_admin
from report import monthly_report

ROUTES = {}


def route(method, path):
    def register(function):
        ROUTES[(method, path)] = function
        return function

    return register


@route("GET", "/report")
def get_report(headers):
    require_admin(headers)
    return {"status": 200, "body": monthly_report()}

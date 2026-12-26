"""Requests in, (status, body) out."""

import auth
import orders
import store


def post_order(user, body):
    if not auth.can(user, "order"):
        return 403, {"error": "not allowed"}
    store.add_order(body)
    return 201, {"id": body["id"], "total": orders.total(body)}


ROUTES = {("POST", "/orders"): post_order}


def handle(method, path, user, body=None):
    handler = ROUTES.get((method, path))
    if handler is None:
        return 404, {"error": "no such route"}
    return handler(user, body)

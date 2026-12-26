"""Requests in, (status, body) out."""

import auth
import orders
import store


def post_order(user, body):
    if not auth.can(user, "order"):
        return 403, {"error": "not allowed"}
    store.add_order(body)
    return 201, {"id": body["id"], "total": orders.total(body)}


def post_refund(user, body):
    if not auth.can(user, "refund"):
        return 403, {"error": "not allowed"}
    order = store.get_order(body["order"])
    if order is None:
        return 404, {"error": "no such order"}
    try:
        amount = orders.refund(order, body["items"])
    except ValueError as exc:
        return 400, {"error": str(exc)}
    store.add_refund(order["id"], amount)
    return 201, {"order": order["id"], "refund": amount}


ROUTES = {("POST", "/orders"): post_order, ("POST", "/refunds"): post_refund}


def handle(method, path, user, body=None):
    handler = ROUTES.get((method, path))
    if handler is None:
        return 404, {"error": "no such route"}
    return handler(user, body)

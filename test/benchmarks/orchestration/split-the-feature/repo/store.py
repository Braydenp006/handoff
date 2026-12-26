"""Where orders are kept while the shop is open."""

_orders = {}


def reset():
    _orders.clear()


def add_order(order):
    _orders[order["id"]] = order


def get_order(order_id):
    return _orders.get(order_id)


def all_orders():
    return [_orders[key] for key in sorted(_orders)]

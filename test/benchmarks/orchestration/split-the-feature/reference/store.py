"""Where orders are kept while the shop is open."""

_orders = {}
_refunds = {}


def reset():
    _orders.clear()
    _refunds.clear()


def add_order(order):
    _orders[order["id"]] = order


def get_order(order_id):
    return _orders.get(order_id)


def all_orders():
    return [_orders[key] for key in sorted(_orders)]


def add_refund(order_id, amount):
    _refunds.setdefault(order_id, []).append(amount)


def refunds_for(order_id):
    return list(_refunds.get(order_id, []))

"""Orders: what a customer owes, in whole cents."""


def line_total(line):
    return line["price"] * line["quantity"]


def total(order):
    """Lines plus tax. `tax` is a rate in basis points: 1300 is 13%."""
    net = sum(line_total(line) for line in order["lines"])
    return with_tax(net, order["tax"])


def with_tax(net, rate):
    return net + (net * rate + 5000) // 10000


def refund(order, items):
    """What {sku: quantity} gives back, tax included."""
    bought = {line["sku"]: line for line in order["lines"]}
    for sku, quantity in items.items():
        if sku not in bought or not 0 < quantity <= bought[sku]["quantity"]:
            raise ValueError("cannot refund %s of %s" % (quantity, sku))
    return with_tax(sum(bought[sku]["price"] * quantity for sku, quantity in items.items()), order["tax"])

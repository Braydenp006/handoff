"""Orders: what a customer owes, in whole cents."""


def line_total(line):
    return line["price"] * line["quantity"]


def total(order):
    """Lines plus tax. `tax` is a rate in basis points: 1300 is 13%."""
    net = sum(line_total(line) for line in order["lines"])
    return net + net * order["tax"] // 10000

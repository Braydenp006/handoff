"""Turn invoice lines into minor-unit totals and payer shares."""

from allocate import allocate
from currency import places


def build(lines, currency, discount_percent="0", tax_percent="0", payers=(1,)):
    scale = 10 ** places(currency)
    discount = float(discount_percent)
    tax_rate = float(tax_percent)
    nets = []
    tax = 0
    for _description, quantity, unit_price in lines:
        net = round(quantity * float(unit_price) * (1 - discount / 100) * scale)
        nets.append(net)
        tax += round(net * tax_rate / 100)
    subtotal = sum(nets)
    total = subtotal + tax
    return {"lines": nets, "subtotal": subtotal, "tax": tax, "total": total,
            "shares": allocate(total, list(payers))}

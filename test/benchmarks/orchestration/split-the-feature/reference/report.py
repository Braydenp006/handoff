"""The day, summed up."""

import orders
import store


def day():
    book = store.all_orders()
    taken = sum(orders.total(order) for order in book)
    refunded = sum(sum(store.refunds_for(order["id"])) for order in book)
    return {"orders": len(book), "taken": taken, "refunded": refunded, "kept": taken - refunded}

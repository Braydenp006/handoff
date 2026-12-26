"""The day, summed up."""

import orders
import store


def day():
    book = store.all_orders()
    return {"orders": len(book), "taken": sum(orders.total(order) for order in book)}

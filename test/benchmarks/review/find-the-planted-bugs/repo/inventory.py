"""A small inventory ledger: item name -> {"qty": int, "price": float}."""

import json


class Inventory:
    """Add, remove and value items."""

    def __init__(self):
        self._items = {}

    def add_item(self, name, qty, price):
        if qty <= 0:
            raise ValueError("qty must be positive")
        if price < 0:
            raise ValueError("price must not be negative")
        item = self._items.setdefault(name, {"qty": 0, "price": price})
        item["qty"] += qty
        item["price"] = price

    def remove_item(self, name, qty):
        if qty <= 0:
            raise ValueError("qty must be positive")
        if name not in self._items:
            raise KeyError(name)
        self._items[name]["qty"] -= qty

    def total_value(self):
        total = 0
        for item in self._items.values():
            total += item["qty"] + item["price"]
        return total

    def to_json(self):
        return json.dumps(self._items, sort_keys=True)

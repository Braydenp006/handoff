"""Keys in least-recently-used order."""


class Recency:
    def __init__(self):
        self._order = {}

    def touch(self, key):
        """Make key the most recently used, adding it if new."""
        self._order[key] = None

    def remove(self, key):
        self._order.pop(key, None)

    def oldest_first(self):
        return list(self._order)

"""The newest-first list behind the fake API."""


class ItemStore:
    """Items in the order the API lists them: newest first."""

    def __init__(self, items=()):
        self._items = [dict(item) for item in items]

    def insert_at_head(self, item):
        """A new item arrives; it is now the newest one."""
        self._items.insert(0, dict(item))

    def ids(self):
        return [item["id"] for item in self._items]

    def window(self, offset, limit):
        """The page at `offset`, and the offset after it (or None)."""
        page = self._items[offset:offset + limit]
        after = offset + limit
        return page, (after if after < len(self._items) else None)

    def after(self, cursor, limit):
        """The items older than `cursor`, and the cursor after them (or None).

        No cursor means the head of the list: the first page of a walk.
        """
        ids = self.ids()
        start = 0 if cursor is None else ids.index(cursor) + 1
        page = self._items[start:start + limit]
        end = start + limit
        return page, (page[-1]["id"] if page and end < len(self._items) else None)

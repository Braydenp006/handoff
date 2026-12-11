"""The one exception the engine raises. Do not change this file."""


class SqlError(Exception):
    """Raised for any statement SQLite would reject, at parse or run time."""

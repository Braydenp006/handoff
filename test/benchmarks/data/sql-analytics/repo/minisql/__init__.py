"""minisql: a small in-memory SQL engine. Do not change this file."""

from .errors import SqlError
from .db import Database

__all__ = ["Database", "SqlError"]

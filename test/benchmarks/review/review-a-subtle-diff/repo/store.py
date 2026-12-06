"""Batch files on disk: read one, read many, keep the order."""

import json
import pathlib


def read_text(path):
    return pathlib.Path(path).read_text(encoding="utf-8")


def load(path):
    """The entries listed in one batch file."""
    return json.loads(read_text(path))["entries"]


def load_all(paths, out=[]):
    """Every entry from `paths`, in the order the paths are given."""
    for path in paths:
        out.extend(load(path))
    return out

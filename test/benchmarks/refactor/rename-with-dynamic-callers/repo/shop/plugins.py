"""The pluggable formatting path.

A handler is chosen by name: `config/handlers.json` names the module and the
helper, and this module resolves them at call time. Nothing here mentions a
helper name directly, so adding a handler is a config change.
"""

import importlib
import json
import os

CONFIG_PATH = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "config",
    "handlers.json",
)


def load_handlers(path=None):
    """The handler table, keyed by handler name."""
    with open(path or CONFIG_PATH, encoding="utf-8") as handle:
        return json.load(handle)["handlers"]


def resolve(entry):
    """The callable a handler entry names, looked up by its string name."""
    module = importlib.import_module(entry["module"])
    return getattr(module, entry["helper"])


def run_handler(name, value, path=None):
    """Run handler `name` on `value`, after its configured offset."""
    entry = load_handlers(path)[name]
    value = int(value) + int(entry.get("offset", 0))
    return resolve(entry)(value)

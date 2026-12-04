"""Import every exporter module so its decorator runs."""

import importlib
import pkgutil

from . import __path__


def load_all():
    for info in pkgutil.iter_modules(__path__):
        if info.name.startswith("_"):
            continue
        importlib.import_module("%s.%s" % (__package__, info.name))

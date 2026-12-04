"""Settings for the service, defaults overlaid with an optional config file."""

from config import get_cfg

DEFAULTS = {"host": "localhost", "port": "8000"}


def settings(path=None):
    """Return the defaults, updated with the key=value pairs of `path`."""
    cfg = dict(DEFAULTS)
    if path is not None:
        cfg.update(get_cfg(path))
    return cfg


def port(path=None):
    """Return the configured port as an int."""
    return int(settings(path)["port"])

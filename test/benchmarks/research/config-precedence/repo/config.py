"""Layered configuration: defaults, an ini file, environment, command line."""

import configparser

DEFAULTS = {
    "port": 8000,
    "debug": False,
    "workers": 4,
    "cache_ttl": 60,
    "db_url": "sqlite:///default.db",
}


def _read_file(path):
    parser = configparser.ConfigParser()
    parser.read(path)
    values = {}
    if parser.has_section("server"):
        for key in DEFAULTS:
            if parser.has_option("server", key):
                values[key] = parser.get("server", key)
    return values


def load(settings_path=None, env=None, cli=None):
    cfg = dict(DEFAULTS)
    if settings_path:
        cfg.update(_read_file(settings_path))
    for key in cfg:
        raw = (env or {}).get("APP_" + key.upper())
        if raw:
            cfg[key] = raw
    for key, value in (cli or {}).items():
        if value:
            cfg[key] = value
    return cfg

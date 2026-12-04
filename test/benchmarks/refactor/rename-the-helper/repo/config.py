"""Read simple key=value configuration files."""


def get_cfg(path):
    """Return the key=value lines of `path` as a dict, skipping blanks and #."""
    cfg = {}
    with open(path) as handle:
        for line in handle:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            key, _, value = line.partition("=")
            cfg[key.strip()] = value.strip()
    return cfg

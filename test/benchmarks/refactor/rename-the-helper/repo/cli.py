"""Tiny command line front end that prints the resolved settings."""

import sys

import app
from config import get_cfg


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    path = argv[0] if argv else None
    if path is None:
        count = 0
    else:
        count = len(get_cfg(path))
    print("%d setting(s) read from the file" % count)
    for key, value in sorted(app.settings(path).items()):
        print("%s=%s" % (key, value))
    return 0


if __name__ == "__main__":
    sys.exit(main())

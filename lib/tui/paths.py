"""Where the entry point lives, so the core can be found next to it.

The TUI never runs a worker or reads git itself; it shells out to `handoff`,
which sits in the same bin/ directory as the entry point. An installed
`handoff-tui` is a symlink into that directory, so the real path of the entry
file — not the symlink — is what matters.
"""

import os
import sys

_ENTRY_DIR = ""


def set_entry(entry_file):
    """Record the entry point's directory, once, from bin/handoff-tui."""
    global _ENTRY_DIR
    _ENTRY_DIR = os.path.dirname(os.path.realpath(entry_file))


def bin_dir():
    """The directory holding `handoff`, for a caller that skipped set_entry."""
    if _ENTRY_DIR:
        return _ENTRY_DIR
    return os.path.dirname(os.path.realpath(sys.argv[0]))

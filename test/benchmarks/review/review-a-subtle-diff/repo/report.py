"""Renders the daily summary the page footer shows."""

import logging

log = logging.getLogger(__name__)


def heading(lines):
    """The first line of the summary, or None when there is nothing to say."""
    return lines[0] if lines else None


def render(rows, title):
    """The summary as one string, one row per line."""
    out = [title]
    try:
        for row in rows:
            out.append("%s\t%s" % (row["seq"], row["amount"]))
    except (KeyError, TypeError):
        log.exception("row shape drifted while rendering %r", title)
        raise
    return "\n".join(out)

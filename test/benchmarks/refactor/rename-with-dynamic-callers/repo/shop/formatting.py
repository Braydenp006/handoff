"""Text helpers shared by the report and plugin paths."""

ELLIPSIS = "\u2026"


def truncate(text, width):
    """Cut `text` to `width` characters, marking the cut with an ellipsis."""
    if width <= 0:
        return ""
    if len(text) <= width:
        return text
    return text[: width - 1] + ELLIPSIS


def pad(text, width):
    """Left-align `text` in a field of `width` characters."""
    return text + " " * max(0, width - len(text))


def pad_right(text, width):
    """Right-align `text` in a field of `width` characters."""
    return " " * max(0, width - len(text)) + text

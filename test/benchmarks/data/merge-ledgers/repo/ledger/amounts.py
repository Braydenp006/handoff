"""Money: the ledger amounts arrive as text, with symbols and separators."""


def parse_amount(text):
    """Turn "$1,240.505" into 1240.505."""
    cleaned = text.strip().replace("$", "").replace(",", "")
    return float(cleaned)


def to_cents(text):
    """The amount in whole cents."""
    return round(parse_amount(text) * 100)


def format_cents(cents):
    """Cents as a plain two-decimal amount."""
    return "%.2f" % (cents / 100.0)

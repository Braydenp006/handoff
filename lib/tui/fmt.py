"""the small renderers: numbers, money, time, bars and tables."""

import datetime
import time

from .style import MARKS, PACE_MARKS, S_BAD, S_DIM, S_HEAD, S_OK, S_WARN, clip, glyphs


def human(n):
    try:
        n = float(n)
    except (TypeError, ValueError):
        return "-"
    for unit in ("", "K", "M", "G"):
        if abs(n) < 1000 or unit == "G":
            return f"{n:,.0f}{unit}" if unit == "" else f"{n:.1f}{unit}"
        n /= 1000
    return "-"


def money(value, known=True):
    """Never invent a number: unknown cost is '-', a free model is $0.00."""
    if not known:
        return "-"
    try:
        return f"${float(value):.2f}"
    except (TypeError, ValueError):
        return "-"


def delta_money(value):
    """A saving keeps its sign: cheaper is +, dearer is -, unknown is -.

    Deliberately not `money()`: a figure nobody published must not become $0.00,
    and a negative saving is information, not an error.
    """
    try:
        value = float(value)
    except (TypeError, ValueError):
        return "-"
    if value > 0:
        return f"+${value:.2f}"
    if value < 0:
        return f"-${abs(value):.2f}"
    return "$0.00"


def seconds(value):
    try:
        value = float(value)
    except (TypeError, ValueError):
        return "-"
    if value >= 3600:
        return f"{value / 3600:.1f}h"
    if value >= 60:
        return f"{value / 60:.0f}m"
    return f"{value:.0f}s"


def when(stamp):
    """A timestamp as its date and time, without inventing a timezone."""
    text = (stamp or "").replace("T", " ")
    return text[:16] if text else "-"


def iso_epoch(stamp):
    """Epoch seconds for an ISO-8601 stamp, or None.

    A timezone is never invented: an offset in the stamp is honoured, and a stamp
    that cannot be parsed yields None so the caller prints nothing rather than a
    guess. Both the fraction and the offset are optional in what providers send.
    """
    text = (stamp or "").strip()
    if not text:
        return None
    text = text.replace("Z", "+00:00")
    try:
        return datetime.datetime.fromisoformat(text).timestamp()
    except ValueError:
        pass
    head, _sep, tail = text.partition(".")
    offset = ""
    for i, ch in enumerate(tail):
        if ch in "+-":
            offset = tail[i:]
            break
    if not tail:
        return None
    try:
        return datetime.datetime.fromisoformat(head + offset).timestamp()
    except ValueError:
        return None


def countdown(seconds_left):
    """A countdown, or why there is not one."""
    if seconds_left is None:
        return ""
    if seconds_left < 0:
        return "rolled over"
    total = int(seconds_left)
    if total >= 86400:
        return f"{total // 86400}d {total % 86400 // 3600}h"
    if total >= 3600:
        return f"{total // 3600}h {total % 3600 // 60}m"
    if total >= 60:
        return f"{total // 60}m"
    return f"{total}s"


def bar(left, width=20):
    """A bar filled to a percentage (used, as providers show it). Unknown is not zero: it gets no fill."""
    if left is None:
        return "-" * width
    share = max(0.0, min(100.0, float(left))) / 100.0
    filled = int(round(share * width))
    g = glyphs()
    return g["full"] * filled + g["empty"] * (width - filled)


def window_left(window):
    """Percent left in one window, or None when the source gave no percentage."""
    value = window.get("remaining_percentage")
    if value is None:
        used = window.get("used_percentage")
        value = None if used is None else 100.0 - float(used)
    try:
        return max(0.0, min(100.0, float(value)))
    except (TypeError, ValueError):
        return None


def window_used(window):
    """Percent used in one window: the number every provider shows its users."""
    left = window_left(window)
    return None if left is None else 100.0 - left


def window_reset(window):
    """How long until this window resets, from its own timestamp.

    Recomputed on every frame, so the countdown moves while the reading does not
    have to be fetched again.
    """
    stamp = iso_epoch(window.get("resets_at"))
    if stamp is not None:
        return stamp - time.time()
    value = window.get("resets_in_s")
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def age_label(worker):
    """How old this reading is, from its own stamp, in words."""
    stamp = worker.get("observed_epoch")
    try:
        age = time.time() - float(stamp)
    except (TypeError, ValueError):
        return "age unknown"
    if age < 90:
        return "live"
    if age < 5400:
        return f"{int(age // 60)}m ago"
    if age < 172800:
        return f"{int(age // 3600)}h ago"
    return f"{int(age // 86400)}d ago"


def quota_severity(left):
    """Colour by what is left, and never colour an unknown as if it were fine."""
    if left is None:
        return S_DIM
    if left >= 50:
        return S_OK
    if left >= 10:
        return S_WARN
    return S_BAD


def pace_of(window):
    """The core's pace object for one window, or {} when there is none."""
    return (window or {}).get("pace") or {}


def quota_mark(window, left):
    """Colour a window by its pace when the core could project one.

    The percentage left is a fact about now; the pace is what that fact means by
    the end of the window. 80% left three quarters of the way through a fixed
    window is comfortable; the same 80% two hours into a weekly one is not. When
    no honest projection exists the old rule stands - and a window with no
    percentage to show is dim, never green.
    """
    pace = pace_of(window)
    if pace.get("available"):
        return PACE_MARKS.get(pace.get("status")) or quota_severity(left)
    return quota_severity(left)


def pace_cell(window):
    """What this window is heading for at its reset, as a short column value."""
    pace = pace_of(window)
    if not pace.get("available"):
        return "-"
    try:
        return f"{float(pace.get('projected_used_pct')):.0f}%"
    except (TypeError, ValueError):
        return "-"


def pace_sentence(window):
    """The pace in words, for the detail panel: the rate, the band, the number."""
    pace = pace_of(window)
    if not pace.get("available"):
        return ""
    parts = []
    try:
        parts.append(f"{float(pace.get('elapsed_pct')):.0f}% of the window elapsed")
    except (TypeError, ValueError):
        pass
    try:
        parts.append(f"at this pace {float(pace.get('projected_used_pct')):.0f}% used"
                     f" by the reset ({pace.get('status')})")
    except (TypeError, ValueError):
        return ""
    return (" " + glyphs()["dot"] + " ").join(parts)


def section(title, width=100):
    """A section rule that fills the row, so the eye lands on the section."""
    rule = glyphs()["rule"]
    room = max(3, width - len(title) - 4)
    return S_HEAD + f"  {title.upper()} {rule * room}"


def section_exact(title, width=100):
    """A section rule whose title keeps its case.

    `section()` upper-cases for emphasis, which is right for a label and wrong
    for an identifier: a benchmark id is typed back into
    `handoff benchmark show <id>`, and the CLI matches it exactly.
    """
    rule = glyphs()["rule"]
    room = max(3, width - len(title) - 4)
    return S_HEAD + f"  {title} {rule * room}"


def facts(pairs, width=100, label=13):
    """Label/value facts, two per row once there is room for them."""
    per_row = 2 if width >= 96 else 1
    column = (width - 2) // per_row
    out = []
    row = []
    for name, value in pairs:
        text = f"{'  ' + name:<{label + 2}} {value}" if name else f"{'':<{label + 2}} {value}"
        row.append(clip(text, column - 1))
        if len(row) == per_row:
            out.append("  " + "".join(cell.ljust(column) for cell in row).rstrip())
            row = []
    if row:
        out.append("  " + "".join(cell.ljust(column) for cell in row).rstrip())
    return out


def table(headers, rows, aligns=None, indent=4, gap=2, width=None):
    """Header, a rule, then rows. A numeric column can right-align.

    A row may be (mark, cells) to carry its own style, which is how a failed run
    or a worker that is on the wrong footing stands out without colour codes
    leaking into --dump.

    When the terminal is narrower than the table, whole columns go from the right
    rather than being cut mid-number: a clipped pass rate reads as a made-up one.
    """
    if not rows:
        return [S_DIM + " " * indent + "(nothing here yet)"]
    headers = list(headers)
    aligns = aligns or ""

    def split(row):
        # A styled row is (mark, cells); an unstyled one may still be a tuple
        # whose mark is "" — so test the shape, not the mark.
        if isinstance(row, tuple) and len(row) == 2 and isinstance(row[1], (list, tuple)):
            return (row[0] if row[0] in MARKS else ""), list(row[1])
        return "", list(row)

    styled = [split(row) for row in rows]

    def measure():
        widths = []
        for i, head in enumerate(headers):
            cells = [str(head)] + [str(cells[i]) for _mark, cells in styled]
            widths.append(max(len(c) for c in cells))
        return widths

    while True:
        widths = measure()
        total = indent + sum(widths) + gap * (len(widths) - 1)
        if not width or total <= width:
            break
        widest = max(range(len(widths)), key=lambda i: widths[i])
        if widths[widest] > 18:
            # A long branch name gives way before a whole column does: clipping
            # one cell keeps every number on screen.
            cap = max(18, widths[widest] - (total - width))
            styled = [(mark, [clip(cell, cap) if i == widest else cell
                              for i, cell in enumerate(cells)])
                      for mark, cells in styled]
            continue
        if len(headers) > 2:
            headers = headers[:-1]
            styled = [(mark, cells[:-1]) for mark, cells in styled]
            continue
        break

    gutter = " " * gap

    def line(cells, mark=""):
        out = []
        for i, cell in enumerate(cells):
            cell = str(cell)
            right = i < len(aligns) and aligns[i] == "r"
            out.append(cell.rjust(widths[i]) if right else cell.ljust(widths[i]))
        return mark + " " * indent + gutter.join(out).rstrip()

    rule = glyphs()["rule"]
    out = [line(headers, S_HEAD),
           S_DIM + " " * indent + gutter.join(rule * w for w in widths)]
    for mark, cells in styled:
        out.append(line(cells, mark))
    return out


def branch_short(branch, limit=28):
    """The branch without its prefix; the caller clips, so no ellipsis here."""
    name = branch or "-"
    if name.startswith("handoff/"):
        name = name[len("handoff/"):]
    return name[:limit]

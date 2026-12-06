"""marks, box glyphs and their plain-text fallbacks."""

import locale
import os



# Style markers. A view prefixes a line with one, so a single text renderer
# serves both the screen (marker -> attribute) and --dump (marker stripped).
S_HEAD, S_OK, S_BAD, S_WARN, S_DIM, S_STRONG = "\x01\x02\x03\x04\x05\x06"


# Four more, for the pace bands. Where a terminal reports 256 colours these are
# green-yellow, yellow, orange and red; the eight-colour palette has no such
# shades, so they fold onto yellow/yellow/red/red there. That fold is the only
# place this file spends more than one colour on one idea, and it is deliberate:
# "80% left but three times the rate" has to read as a warning.
S_TIGHT, S_ON, S_OVER, S_WORSE = "\x07\x08\x09\x0a"


# Not a colour: the row the cursor is on. The setup screen is a form, and a
# triangle at the start of a line is not a highlight — this draws the row in
# reverse, in a table and inside a submenu alike.
S_PICK = "\x0b"


MARKS = (S_HEAD, S_OK, S_BAD, S_WARN, S_DIM, S_STRONG,
         S_TIGHT, S_ON, S_OVER, S_WORSE, S_PICK)


# The colour themes, as the setup screen offers them: name, then the one line
# that says what choosing it does to the screen.
THEMES = (
    ("default", "the terminal's own colours: cyan headings, green ok, red bad"),
    ("high-contrast", "brighter colours, for a dim screen or a projector"),
    ("colour-blind", "blue for ok and orange for bad, never red against green"),
    ("mono", "no colour at all; the layout carries the meaning"),
)


# Colour by pace band, not by what is left: which of the two matters depends on
# how far into the window the reading was taken.
PACE_MARKS = {"comfortable": S_OK, "tight": S_TIGHT, "on-time": S_ON,
              "over": S_OVER, "well-over": S_WORSE}


UNICODE = {"rule": "─", "sep": "│", "dot": "·", "ell": "…", "tri": "▸",
           "full": "█", "empty": "░", "times": "×", "caret": "▏"}


ASCII = {"rule": "-", "sep": "|", "dot": "-", "ell": "...", "tri": ">",
         "full": "#", "empty": ".", "times": "x", "caret": "|"}


_ASCII_ONLY = None


def glyphs():
    """Box characters only if the terminal can encode them.

    A drawing character the encoding cannot represent raises inside addnstr, so
    every helper asks this first. Python coerces a C locale to UTF-8, which is
    usually right — but the terminal's own charset is not something a program can
    detect, so HANDOFF_ASCII=1 forces the plain version for a console that cannot
    show the box.
    """
    global _ASCII_ONLY
    if _ASCII_ONLY is None:
        forced = os.environ.get("HANDOFF_ASCII", "").strip().lower()
        if forced in ("1", "true", "yes", "on"):
            _ASCII_ONLY = True
        else:
            try:
                enc = locale.getpreferredencoding(False) or "ascii"
                UNICODE["rule"].encode(enc)
                _ASCII_ONLY = False
            except (UnicodeEncodeError, LookupError, TypeError):
                _ASCII_ONLY = True
    return ASCII if _ASCII_ONLY else UNICODE


def plain(line):
    """Drop a style marker: what --dump prints and what widths are measured on."""
    return line[1:] if line[:1] in MARKS else line


def strip_marks(lines):
    return [plain(line) for line in lines]


def clip(text, n):
    if n <= 0:
        return ""
    text = str(text)
    if len(text) <= n:
        return text
    ell = glyphs()["ell"]
    return text[: max(0, n - len(ell))] + ell

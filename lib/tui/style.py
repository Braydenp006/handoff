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
    # Named palettes: a background, a foreground and the semantic colours, from
    # editors people already look at all day. See PALETTES for the numbers.
    ("tokyo-night", "cool blue night; soft cyan headings on a dark ground"),
    ("gruvbox-dark", "warm retro dark; aqua headings, amber warnings on dark brown"),
    ("gruvbox-light", "warm retro light; deep blue headings on cream"),
    ("dracula", "purple night; cyan headings, pink highlights on dark grey"),
    ("nord", "arctic blue-grey; frost-blue headings on a slate ground"),
    ("solarized-dark", "low-glare dark; blue headings on a near-black ground"),
    ("solarized-light", "low-glare light; blue headings on cream"),
    ("catppuccin-mocha", "soft pastel dark; blue headings, mauve highlights"),
    ("catppuccin-latte", "soft pastel light; blue headings on near-white"),
    ("monokai", "saturated dark; cyan headings, lime ok, hot pink bad on charcoal"),
    ("one-dark", "Atom's dark; muted blue headings on a grey ground"),
    ("fruit-salad", "the terminal's own background; pink, lime, orange, banana, grape"),
)


# The named themes, as xterm-256 indexes: background, foreground, heading, ok,
# bad, warn, strong. bg and fg are None where the terminal's own colour is the
# answer — "fruit-salad" is the one that keeps whatever ground the terminal has.
PALETTES = {
    "tokyo-night": {"bg": 234, "fg": 189, "head": 111, "ok": 149,
                    "bad": 204, "warn": 179, "strong": 141},
    "gruvbox-dark": {"bg": 235, "fg": 223, "head": 109, "ok": 142,
                     "bad": 167, "warn": 214, "strong": 175},
    "gruvbox-light": {"bg": 229, "fg": 237, "head": 24, "ok": 100,
                      "bad": 88, "warn": 136, "strong": 96},
    "dracula": {"bg": 236, "fg": 255, "head": 117, "ok": 84,
                "bad": 203, "warn": 228, "strong": 212},
    "nord": {"bg": 236, "fg": 253, "head": 110, "ok": 144,
             "bad": 131, "warn": 222, "strong": 139},
    "solarized-dark": {"bg": 234, "fg": 244, "head": 33, "ok": 64,
                       "bad": 160, "warn": 136, "strong": 125},
    "solarized-light": {"bg": 230, "fg": 240, "head": 33, "ok": 64,
                        "bad": 160, "warn": 136, "strong": 125},
    "catppuccin-mocha": {"bg": 234, "fg": 189, "head": 111, "ok": 151,
                         "bad": 211, "warn": 223, "strong": 183},
    "catppuccin-latte": {"bg": 255, "fg": 240, "head": 27, "ok": 70,
                         "bad": 161, "warn": 172, "strong": 98},
    "monokai": {"bg": 235, "fg": 231, "head": 81, "ok": 148,
                "bad": 197, "warn": 186, "strong": 141},
    "one-dark": {"bg": 235, "fg": 249, "head": 75, "ok": 114,
                 "bad": 204, "warn": 180, "strong": 176},
    "fruit-salad": {"bg": None, "fg": None, "head": 213, "ok": 118,
                    "bad": 202, "warn": 226, "strong": 135},
}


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

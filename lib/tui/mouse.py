"""the mouse: the wheel scrolls, a click picks a row or a tab.

Nothing here imports curses: the button constants come from the module the
screen already has, read through getattr, so a test can pass a stand-in and the
same code runs on a terminal that reports no mouse at all.
"""

# A wheel notch moves this many lines: one line reads as a jump, a page as a
# lost place, and three is the step every other terminal list uses.
WHEEL_STEP = 3


def body_line(y, offset):
    """The body line drawn at row y: row 0 is the title, row 2 the first body."""
    return y - 2 + offset


def pick(state, kind, value):
    """Make the thing under the cursor the selected one, as the keys would."""
    if kind == "worker":
        state["worker"] = value
    elif kind == "history":
        state["review"]["index"] = value
    elif kind == "tab":
        state["view"] = value
        state["offset"] = 0


def tab_at(x, names):
    """The tab under column x, laid out exactly as draw() lays it out."""
    x0 = 1
    for i, name in enumerate(names):
        label = f" {i + 1} {name} "
        if x0 <= x < x0 + len(label):
            return i
        x0 += len(label) + 1
    return None


def clicked(bstate, c):
    """A press, a release, or a completed click: all three mean "this one"."""
    mask = (getattr(c, "BUTTON1_CLICKED", 4) | getattr(c, "BUTTON1_PRESSED", 2)
            | getattr(c, "BUTTON1_RELEASED", 1))
    return bool(bstate & mask)


def on_mouse(state, x, y, bstate, height, names, c):
    """One mouse event, as the screen read it.

    The wheel scrolls whichever view is up; a click on the tab row switches
    view, a click on a row's line selects that row; a motion in the body says
    which line the pointer is over, so the frame can highlight it.
    """
    if bstate & c.BUTTON4_PRESSED:
        state["offset"] = max(0, (state.get("offset") or 0) - WHEEL_STEP)
    if bstate & getattr(c, "BUTTON5_PRESSED", 0x200000):
        state["offset"] = (state.get("offset") or 0) + WHEEL_STEP

    if y == height - 2 and clicked(bstate, c):
        tab = tab_at(x, names)
        if tab is not None:
            pick(state, "tab", tab)
    elif 2 <= y < height - 2:
        if clicked(bstate, c):
            line = body_line(y, state.get("offset") or 0)
            for hit in state.get("hits") or []:
                if hit.get("line") == line:
                    pick(state, hit.get("kind"), hit.get("value"))
                    break

    state["hover"] = (body_line(y, state.get("offset") or 0)
                      if 2 <= y < height - 2 else None)

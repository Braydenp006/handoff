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
    elif kind == "models":
        state.setdefault("models", {})["row"] = value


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

    Returns the hit the click landed on, or None. A hit that carries x0/x1 is
    only under the pointer inside that range, so two columns on one line each
    pick their own row. A "run" row is left to the caller: moving its cursor
    is the screen's business, not this module's.
    """
    hit = None
    if bstate & c.BUTTON4_PRESSED:
        state["offset"] = max(0, (state.get("offset") or 0) - WHEEL_STEP)
    if bstate & getattr(c, "BUTTON5_PRESSED", 0x200000):
        state["offset"] = (state.get("offset") or 0) + WHEEL_STEP

    # Run draws its body unscrolled (its offset scrolls the log), so a row there
    # is where it is drawn; every other view is drawn from the offset.
    run_view = 0 <= (state.get("view") or 0) < len(names) and names[state.get("view") or 0] == "Run"
    offset = 0 if run_view else (state.get("offset") or 0)

    if y == height - 2 and clicked(bstate, c):
        tab = tab_at(x, names)
        if tab is not None:
            pick(state, "tab", tab)
    elif 2 <= y < height - 2:
        if clicked(bstate, c):
            line = body_line(y, offset)
            for found in state.get("hits") or []:
                if found.get("line") != line:
                    continue
                x0, x1 = found.get("x0"), found.get("x1")
                if x0 is not None and x1 is not None and not x0 <= x < x1:
                    continue
                hit = found
                if hit.get("kind") != "run":
                    pick(state, hit.get("kind"), hit.get("value"))
                break

    state["hover"] = (body_line(y, offset)
                      if 2 <= y < height - 2 else None)
    return hit

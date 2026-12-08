"""the terminal: the Screen class, the frame, and the keys."""

import curses
import json
import os
import threading
import time

from .style import MARKS, PALETTES, S_BAD, S_DIM, S_HEAD, S_OK, S_ON, S_OVER, S_PICK, S_STRONG, S_TIGHT, S_WARN, S_WORSE, clip, plain
from .core import brief_candidates, handoff, handoff_live, plan, status, stop_sweeps
from .quota import QUOTA_REFRESH_S
from .run import (bench_runs, busy_label, default_command, load_defaults,
                  new_defaults, new_run, run_brief, run_is_busy, run_rows, start_core)
from .bench import BENCH_REFRESH_S, bench_fetch, cycle, group_rows, model_rows, models_doc, new_bench, next_difficulty, pair_key, suite_argv, suite_plan, sweep_argv, sweep_plan, sweep_workers
from .setup import Setup
from . import mouse
from .views import (VIEWS, model_time_limit, models_rows, render, review_default,
                    session_banner, usage_scope)

# The setup form is drawn as one centred column of this width at most: wide
# enough for a model id and its instructions, narrow enough to read as a form.
SETUP_WIDTH = 92


class Screen:
    """One terminal session: the state, the frame, and the keys.

    Nothing here decides anything: every fact comes from the core through
    tui.core, and every action is a core subcommand. The class exists so the
    loop, the drawing and the per-view keys can be read one at a time.
    """

    def __init__(self, initial_brief="", setup=False, setup_only=False):
        self.stdscr = None
        self.open_setup_on_start = setup
        # --setup is the wizard and nothing else; a first run opens on it and
        # then keeps going into the interface, all in this one session.
        self.setup_only = setup_only
        self.state = {"doc": None, "error": None, "view": 0, "offset": 0, "message": "",
                     "rows": 20, "worker": 0, "run": new_run(initial_brief), "style": None,
                     "worker_pick": None,
                     "confirm_remove": "", "quota": None, "quota_at": 0.0,
                     "quota_thread": None, "loading": False, "pending": None,
                     "bench": new_bench(initial_brief), "setup": None,
                     "defaults": new_defaults(),
                     "setup_reloaded": False,
                     # What the mouse needs: the rows a click can pick (recorded
                     # by the view as it draws), the line the pointer is over,
                     # and the row the keys have selected.
                     "hits": [], "hover": None, "selected_line": None,
                     "selected_seen": None,
                     "review": {"stage": "browse", "index": 0, "branch": "",
                                "dry": None, "run": None}}

    # --- data ----------------------------------------------------------------

    def first_load(self):
        """Boot: draw at once and let status arrive in the background.

        status takes long enough to feel like a hang when the screen waits on it.
        """
        self.state["boot"] = True
        self.request_load()
        load_defaults(self.state)

    def load_now(self):
        """A blocking load, for a start that opens straight into setup."""
        self.state["pending"] = None
        self.state["loading"] = False
        self.state["doc"], self.state["error"] = status()
        self.state["quota"] = (self.state["doc"] or {}).get("quota") or self.state.get("quota")
        # Boot shows the cached readings, then refreshes on the first tick
        # rather than 30s later.
        self.state["quota_at"] = 0.0
        # The shipped briefs are read once, here, for the same reason: the Run
        # tab must not open on an empty `default briefs` for two frames.
        load_defaults(self.state)

    def request_load(self):
        """Ask for a fresh status in the background.

        Never blocks the loop. `handoff status` is three child processes and a
        handful of jq runs, and a keystroke must not wait for it: the frame is
        drawn from whatever is already known, and the new document is adopted on
        the next tick (which shortens to 50ms while a load is in flight).
        """
        if self.state.get("loading"):
            return
        self.state["loading"] = True
        self.state["load_started"] = time.time()

        def work():
            self.state["pending"] = status()

        threading.Thread(target=work, daemon=True).start()

    def adopt(self):
        screen = self.stdscr
        """Take the document a background load produced, if there is one."""
        pending = self.state.get("pending")
        if pending is None:
            return
        self.state["pending"] = None
        self.state["loading"] = False
        self.state["doc"], self.state["error"] = pending
        # status carries the same quota object; adopting it keeps the timer and
        # the screen from disagreeing after a manual refresh.
        self.state["quota"] = (self.state["doc"] or {}).get("quota") or self.state.get("quota")
        # Boot shows the cached readings, then refreshes on the next tick.
        self.state["quota_at"] = 0.0 if self.state.pop("boot", False) else time.time()
        if VIEWS[self.state["view"]] not in ("Run", "Workers"):
            self.state["offset"] = 0

    def refresh_quota(self):
        screen = self.stdscr
        """Fetch the quota object alone, on a timer.

        A percentage and a countdown move while the screen is open. Reloading the
        whole status object for that would re-run doctor and git every thirty
        seconds, so this asks the one command that has the numbers and leaves the
        rest of the frame alone. Nothing is computed here: the core decides what
        counts as a reading and how old it is.
        """
        if VIEWS[self.state["view"]] not in ("Overview", "Workers"):
            return
        if time.time() - self.state.get("quota_at", 0) < QUOTA_REFRESH_S:
            return
        thread = self.state.get("quota_thread")
        if thread is not None and thread.is_alive():
            return

        def work():
            code, out, _err = handoff("quota", "--json", timeout=120)
            if code == 0 and out.strip():
                try:
                    self.state["quota"] = json.loads(out)
                except json.JSONDecodeError:
                    pass
            self.state["quota_at"] = time.time()

        self.state["quota_thread"] = threading.Thread(target=work, daemon=True)
        self.state["quota_thread"].start()

    def refresh_benchmarks(self):
        screen = self.stdscr
        """Load the sweep list and the selected sweep, beside the screen.

        Only on Run, whose right column lists the sweeps, and Models, which
        shows the selected one; and only when something asked for it: a
        selection change, r, or a finished sweep. Two child processes per load,
        so it never runs on the frame that draws the cursor.
        """
        if VIEWS[self.state["view"]] not in ("Run", "Models"):
            return
        bench = self.state["bench"]
        stale = time.time() - bench.get("at", 0) >= BENCH_REFRESH_S
        if bench.get("doc") is not None and not stale:
            return
        thread = bench.get("thread")
        if thread is not None and thread.is_alive():
            return

        def work():
            loaded = bench_fetch(bench.get("selected") or "")
            loaded["at"] = time.time()
            bench.update(**loaded)

        bench["thread"] = threading.Thread(target=work, daemon=True)
        bench["thread"].start()

    # --- drawing -------------------------------------------------------------

    def init_style(self, theme="default", background="theme"):
        """The terminal's own colours, on its own background.

        Nothing here sets a background colour, so the terminal's theme shows
        through; NO_COLOR turns the whole thing off and the layout still stands.
        `theme` is the saved ui.theme: mono is the same as NO_COLOR, and the other
        two replace a few slots — the layout is identical in all four.
        """
        style = {}
        try:
            if not curses.has_colors():
                return style
            curses.start_color()
            try:
                curses.use_default_colors()
            except curses.error:
                pass
            # A named palette owns the whole screen: a background too, which no
            # other theme sets. Without 256 colours the numbers mean nothing, so
            # it falls back to the terminal's own colours like the rest.
            palette = None
            if getattr(curses, "COLORS", 0) >= 256:
                palette = PALETTES.get(theme)
            if palette is None:
                try:
                    self.stdscr.bkgd(" ", 0)
                except curses.error:
                    pass
            if os.environ.get("NO_COLOR") or theme == "mono":
                return style
            slots = {"head": (1, curses.COLOR_CYAN), "ok": (2, curses.COLOR_GREEN),
                     "bad": (3, curses.COLOR_RED), "warn": (4, curses.COLOR_YELLOW),
                     "strong": (5, curses.COLOR_MAGENTA),
                     # The pace bands. Eight colours have no green-yellow and no
                     # orange, so there they fold onto yellow and red; a terminal
                     # that reports 256 gets the shades the bands are named after.
                     "tight": (6, curses.COLOR_YELLOW), "on": (7, curses.COLOR_YELLOW),
                     "over": (8, curses.COLOR_RED), "worse": (9, curses.COLOR_RED),
                     # The session banner: a solid bar, so it is a background.
                     "banner_on": (10, curses.COLOR_BLACK, curses.COLOR_GREEN),
                     "banner_off": (11, curses.COLOR_WHITE, curses.COLOR_RED)}
            if theme == "colour-blind":
                # Blue against orange, so the pair survives every common form of
                # colour blindness; eight colours have no orange, so yellow.
                slots["ok"] = (2, curses.COLOR_BLUE)
                slots["bad"] = (3, curses.COLOR_YELLOW)
                slots["banner_on"] = (10, curses.COLOR_BLACK, curses.COLOR_BLUE)
                slots["banner_off"] = (11, curses.COLOR_BLACK, curses.COLOR_YELLOW)
            if getattr(curses, "COLORS", 0) >= 256:
                slots["tight"] = (6, 118)     # green-yellow
                slots["on"] = (7, 226)        # yellow
                slots["over"] = (8, 214)      # orange
                slots["worse"] = (9, 196)     # red
                slots["banner_on"] = (10, 16, 46)     # black on bright green
                slots["banner_off"] = (11, 231, 196)  # white on bright red
                if theme == "colour-blind":
                    slots["head"] = (1, 117)
                    slots["ok"] = (2, 33)         # blue
                    slots["bad"] = (3, 208)       # orange
                    slots["warn"] = (4, 220)
                    slots["banner_on"] = (10, 16, 33)
                    slots["banner_off"] = (11, 16, 208)
                elif theme == "high-contrast":
                    slots["head"] = (1, 51)
                    slots["ok"] = (2, 46)
                    slots["bad"] = (3, 196)
                    slots["warn"] = (4, 226)
                    slots["strong"] = (5, 201)
            if palette is not None:
                # ui.background terminal: the terminal's own ground and text,
                # since a palette's text colour is only readable on its own ground.
                own = background != "terminal"
                ground = palette["bg"] if own and palette["bg"] is not None else -1
                ink = palette["fg"] if own and palette["fg"] is not None else -1
                # The banner is background = bg or 16, on the palette's ok/bad.
                bar = ground if ground != -1 else 16
                slots = {
                    "head": (1, palette["head"], ground),
                    "ok": (2, palette["ok"], ground),
                    "bad": (3, palette["bad"], ground),
                    "warn": (4, palette["warn"], ground),
                    "strong": (5, palette["strong"], ground),
                    # The pace bands are 256-colour anyway: keep their shades.
                    "tight": (6, 118, ground), "on": (7, 226, ground),
                    "over": (8, 214, ground), "worse": (9, 196, ground),
                    "banner_on": (10, bar, palette["ok"]),
                    "banner_off": (11, bar, palette["bad"]),
                    # Not a mark: the ground the whole screen is painted on.
                    "text": (12, ink, ground)}
            for name, (slot, color, *bg) in slots.items():
                try:
                    curses.init_pair(slot, color, bg[0] if bg else -1)
                    style[name] = curses.color_pair(slot)
                except curses.error:
                    pass
            if palette is not None:
                try:
                    self.stdscr.bkgd(" ", curses.color_pair(12))
                except curses.error:
                    pass
        except curses.error:
            return {}
        return style

    def put(self, y, x, text, width, attr=0):
        screen = self.stdscr
        """Write inside the window; the last cell raises ERR by design."""
        height, cols = screen.getmaxyx()
        if y < 0 or y >= height:
            return
        room = cols - 1 - x
        if room <= 0:
            return
        try:
            screen.addnstr(y, x, text.ljust(min(room, width)), min(room, width), attr)
        except curses.error:
            pass

    def put_raw(self, y, x, text, attr=0):
        screen = self.stdscr
        """Write exactly these characters, no padding: for piecewise rows."""
        height, cols = screen.getmaxyx()
        if y < 0 or y >= height or not text:
            return
        room = cols - 1 - x
        if room <= 0:
            return
        try:
            screen.addnstr(y, x, text, min(room, len(text)), attr)
        except curses.error:
            pass

    def prompt(self, label):
        screen = self.stdscr
        """A one-line editor. The cursor is off, so the text is the cursor."""
        height, cols = screen.getmaxyx()
        text = ""
        screen.timeout(-1)
        while True:
            self.put(height - 1, 0, f"  {label}{text}", cols, curses.A_REVERSE)
            screen.refresh()
            key = screen.getch()
            if key in (10, 13, curses.KEY_ENTER):
                return text.strip()
            if key == 27:
                return ""
            if key in (curses.KEY_BACKSPACE, 127, 8):
                text = text[:-1]
            elif 32 <= key < 127:
                text += chr(key)

    def frame(self):
        screen = self.stdscr
        height, cols = screen.getmaxyx()
        screen.erase()
        doc = self.state["doc"]
        run = self.state["run"]
        setup = self.state.get("setup")
        if setup is not None:
            # On Settings the row under the cursor is a live preview: moving down
            # the list repaints the screen before space picks anything.
            theme = setup.preview_theme()
            ground = setup.facts.get("background") or "theme"
        else:
            theme = (doc or {}).get("theme") or "default"
            ground = (doc or {}).get("background") or "theme"
        if self.state.get("style") is None or (theme, ground) != self.state.get("theme_applied"):
            # A theme changed in the setup screen or by `handoff config` lands on
            # the next frame, without restarting the screen.
            self.state["style"] = self.init_style(theme, ground)
            self.state["theme_applied"] = (theme, ground)
        style = self.state["style"]

        def attr_for(mark):
            if mark == S_HEAD:
                return style.get("head", curses.A_BOLD)
            if mark == S_OK:
                return style.get("ok", 0)
            if mark == S_BAD:
                return style.get("bad", 0)
            if mark == S_WARN:
                return style.get("warn", 0)
            if mark == S_DIM:
                return curses.A_DIM
            if mark == S_STRONG:
                return style.get("strong", curses.A_BOLD)
            if mark == S_TIGHT:
                return style.get("tight", style.get("warn", 0))
            if mark == S_ON:
                return style.get("on", style.get("warn", 0))
            if mark == S_OVER:
                return style.get("over", style.get("bad", 0))
            if mark == S_PICK:
                # The row the cursor is on: the whole row, so a table and a
                # submenu highlight the same way.
                return curses.A_REVERSE | curses.A_BOLD
            if mark == S_WORSE:
                # The last band is not just red: it is red and insistent, which
                # is the one shade the eight-colour fold cannot give.
                return style.get("worse", style.get("bad", 0)) | curses.A_BOLD
            return 0

        # Title row: what this is on the left, where it is on the right.
        title = f" handoff {(doc or {}).get('version', '?')} "
        self.put_raw(0, 0, title, curses.A_BOLD)
        where = (doc or {}).get("repo") or "(not a git repository)"
        self.put_raw(0, max(len(title) + 2, cols - len(where) - 2), clip(where, cols // 2),
                curses.A_DIM)
        running = busy_label(self.state)
        if running:
            busy = f" running {clip(running, 48)} "
            self.put_raw(0, len(title) + 1, busy, curses.A_REVERSE)

        view = VIEWS[self.state["view"]].lower()
        self.state["rows"] = max(4, height - 10)
        setup = self.state.get("setup")
        if setup is not None:
            # The setup screen draws its own stages, list and hints; it is not a
            # view over status, it is a form. A form reads as one column, so the
            # body is a fixed-width block centred in the terminal — not stretched
            # across a wide one, where the eye has to cross the whole screen to
            # find a value.
            block = min(cols, SETUP_WIDTH)
            left = max(0, (cols - block) // 2)
            # The stage body scrolls inside this: a page of model ids is longer
            # than a terminal, and a form that silently drops the rest is worse
            # than one that says how much is left.
            body = setup.lines(block, room=max(6, height - 3))[: max(1, height - 3)]
            top = max(1, (height - len(body)) // 2)
            # Where the form was put, so a click on the screen finds the line and
            # the column the form itself drew there.
            self.state["setup_origin"] = (top, left)
            hover = self.state.get("setup_hover")
            for i, line in enumerate(body):
                mark = line[0] if line[:1] in MARKS else ""
                attr = attr_for(mark)
                # Hovering has to look like what clicking does: only a row a
                # click would pick is underlined.
                if i in setup.hits and i == hover:
                    attr |= curses.A_UNDERLINE
                self.put(top + i, left, plain(line), block, attr)
        elif doc is None:
            if self.state.get("loading"):
                self.put(2, 2, "reading status…", cols, curses.A_DIM)
            else:
                self.put(2, 2, f"handoff status failed: {self.state['error']}", cols,
                    attr_for(S_BAD))
        else:
            body = render(doc, view, cols, self.state)
            # Run scrolls its own log; every other view scrolls the whole body.
            offset = 0 if view == "run" else self.state["offset"]
            visible = height - 4
            # A selection that moved — by a key or by a click — must be on
            # screen, and moving offset by the least that shows it keeps the
            # rest of the list where the reader left it.
            selected = self.state.get("selected_line")
            if selected is not None and selected != self.state.get("selected_seen"):
                if selected < offset:
                    offset = selected
                elif selected >= offset + visible:
                    offset = selected - visible + 1
                self.state["offset"] = offset
                self.state["selected_seen"] = selected
            if view != "run":
                # Nothing past the end of the body: the wheel may ask for more,
                # the frame cannot give it.
                offset = max(0, min(offset, max(0, len(body) - visible)))
                self.state["offset"] = offset
            # Hovering has to look like what clicking does: only a row a click
            # would pick is underlined, not every line under the pointer.
            hover = self.state.get("hover")
            pickable = {hit["line"] for hit in self.state.get("hits") or []}
            # Row 1 is the session banner, on every view: whether Claude is
            # told to plan and delegate must never be a thing to go and find.
            on, text = session_banner(doc, cols - 1)
            banner = style.get("banner_on" if on else "banner_off",
                               curses.A_REVERSE)
            self.put(1, 0, text, cols, banner | curses.A_BOLD)
            for i, line in enumerate(body[offset: offset + max(1, height - 4)]):
                mark = line[0] if line[:1] in MARKS else ""
                attr = attr_for(mark)
                if offset + i == hover and offset + i in pickable:
                    attr |= curses.A_BOLD | curses.A_UNDERLINE
                self.put(2 + i, 0, plain(line), cols, attr)

        # Navigation: the active view inverted, the rest dim.
        x = 1
        for i, name in enumerate(VIEWS):
            label = f" {i + 1} {name} "
            if i == self.state["view"]:
                self.put_raw(height - 2, x, label, curses.A_REVERSE | curses.A_BOLD)
            else:
                self.put_raw(height - 2, x, label)
            x += len(label) + 1
            if x > cols - 14:
                break
        keys = self.state["message"] or ("←/→ views · ↑/↓ scroll · r refresh · "
                                    "w setup · d doctor · p prune · q quit")
        self.put(height - 1, 0, keys, cols, curses.A_DIM)
        screen.refresh()

    # --- keys ----------------------------------------------------------------

    def config_action(self, *args):
        code, out, err = handoff("config", *args)
        self.request_load()
        tail = [l for l in (out or err).strip().splitlines() if l.strip()]
        text = tail[-1] if tail else f"handoff config exited {code}"
        if text.startswith("/") and ": " in text:
            text = text.split(": ", 1)[1]
        self.state["message"] = text[:110]
        return code

    def open_setup(self):
        """Open the setup wizard as a screen of its own.

        The line-based `handoff init --wizard` is still there for a pipe and for
        CI; this is the same interview with lists instead of typed answers.
        """
        if run_is_busy(self.state):
            self.state["message"] = "a run is in flight; finish it before setup"
            return True
        doc = self.state["doc"] or {}
        # A repo with no config has nothing to ask about: the starter file is
        # written first, exactly as the line wizard does before its first
        # question. Without it doctor cannot pass and setup could never finish.
        if not (doc.get("config") or {}).get("exists"):
            code, out, err = handoff("init", "--yes")
            if code == 0:
                self.state["message"] = "starter .handoff.json written"
                self.state["doc"], _ = status()
                doc = self.state["doc"] or {}
            else:
                self.state["message"] = (f"handoff init --yes exited {code}: "
                                         + (err or out).strip()[:70])
        self.state["setup"] = Setup(doc, handoff, self.prompt)
        self.state["setup_reloaded"] = False
        self.state["message"] = ""
        return True

    def setup_keys(self, key):
        setup = self.state.get("setup")
        if setup is None:
            return False
        setup.key(key)
        if setup.closed:
            self.state["setup"] = None
            self.request_load()
            if self.state.get("setup_only"):
                # `handoff-tui --setup`: the wizard was the whole job, so closing
                # it ends the program. A first run does not set this, and the
                # interface simply carries on in the same session.
                self.state["quit"] = True
            else:
                self.state["message"] = "setup closed"
            return True
        if setup.finished is not None and not self.state.get("setup_reloaded"):
            # The writes landed: re-read status so the rest of the interface
            # agrees with what was just written.
            self.state["setup_reloaded"] = True
            self.request_load()
        if setup.message:
            self.state["message"] = setup.message
        return True

    def setup_wizard(self):
        """Run `handoff init --wizard` here, in this terminal.

        The wizard asks its own questions on stdin and writes its own stdout, so
        curses steps out of the way for the whole of it: leaving the screen up
        would swallow the answers. Nothing in the interface decides what to ask
        or what to write — this hands over the terminal and takes it back.
        """
        if run_is_busy(self.state):
            self.state["message"] = "a run is in flight; finish it before setup"
            return True
        curses.def_prog_mode()
        curses.endwin()
        try:
            code = handoff_live("init", "--wizard")
        finally:
            curses.reset_prog_mode()
            self.stdscr.keypad(True)
            try:
                curses.curs_set(0)
            except curses.error:
                pass
            # Re-init the palette: the pairs were lost with the screen.
            self.state["style"] = None
            self.stdscr.erase()
            self.stdscr.refresh()
            self.request_load()
        self.state["message"] = ("setup finished — status reloaded" if code == 0
                                 else f"setup exited {code}")
        return True

    def other_keys(self, key):
        screen = self.stdscr
        """Keys that mean the same thing in every view."""
        if ord("1") <= key <= ord(str(len(VIEWS))):
            self.state["view"] = key - ord("1")
            self.state["offset"] = 0
            return True
        if key in (curses.KEY_RIGHT, ord("\t")):
            self.state["view"] = (self.state["view"] + 1) % len(VIEWS)
            self.state["offset"] = 0
            return True
        if key == curses.KEY_LEFT:
            self.state["view"] = (self.state["view"] - 1) % len(VIEWS)
            self.state["offset"] = 0
            return True
        if key == ord("r"):
            self.request_load()
            self.state["message"] = "refreshed"
            return True
        if key == ord("d"):
            # The same command the user would type: the TUI owns no checks.
            # doctor is a second of work: run it beside the screen, not in it.
            self.state["message"] = "running doctor…"

            def check():
                code, _out, _err = handoff("doctor")
                self.state["pending"] = status()
                self.state["message"] = f"doctor exited {code}"

            threading.Thread(target=check, daemon=True).start()
            return True
        if key == ord("w"):
            return self.open_setup()
        if key == ord("W"):
            # The line-based interview, in this same terminal: anyone who prefers
            # typing answers to moving a cursor can still have it.
            return self.setup_wizard()
        if key == ord("p"):
            code, out, _err = handoff("prune")
            self.request_load()
            tail = [l for l in out.strip().splitlines() if l.strip()]
            self.state["message"] = (tail[-1] if tail else f"prune exited {code}")[:110]
            return True
        if key == ord("?"):
            self.state["view"] = VIEWS.index("Planned")
            self.state["offset"] = 0
            return True
        return False

    def open_worker_pick(self, kind, worker=""):
        """A list to choose from, instead of a name typed out from memory.

        `default` offers the workers a run could actually use; `model` offers
        the ids this worker is configured with, its presets, and whatever the
        last `handoff models` read, because typing `mistral/deepseek-v4-1-flash-
        1017` from memory is how a typo becomes a mystery. `t` still types.
        """
        doc = self.state["doc"] or {}
        workers = doc.get("workers") or []
        items = []
        if kind == "default":
            items = [w.get("name") or "" for w in workers
                     if w.get("installed") and w.get("ready", True)]
        else:
            chosen = next((w for w in workers if (w.get("name") or "") == worker), {})
            listed = {}
            for entry in ((self.state.get("bench") or {}).get("models")
                          or {}).get("workers") or []:
                listed[entry.get("name") or ""] = [
                    (m or {}).get("id") or "" for m in entry.get("models") or []]
            presets = ((self.state.get("bench") or {}).get("models")
                       or {}).get("presets") or []
            items = [chosen.get("default_model") or ""]
            items += list(chosen.get("models") or [])
            items += [p.get("model") or "" for p in presets
                      if (p.get("worker") or "") == worker]
            items += listed.get(worker) or []
            seen, ordered = set(), []
            for item in items:
                item = (item or "").strip()
                if item and item not in seen:
                    seen.add(item)
                    ordered.append(item)
            items = ordered
        items = [item for item in items if item]
        if not items:
            if kind == "model":
                self.state["message"] = ("no list for this worker yet · t types an id")
                self.prompt_model(worker)
            else:
                self.state["message"] = "no worker is installed and ready to be the default"
            return True
        current = doc.get("config", {}).get("default_worker") or ""
        index = items.index(current) if kind == "default" and current in items else 0
        self.state["worker_pick"] = {"kind": kind, "worker": worker,
                                     "items": items, "index": index}
        self.state["message"] = ""
        return True

    def prompt_model(self, worker):
        model = self.prompt(f"model for {worker} (empty clears): ")
        if model is not None and model != "":
            self.config_action("set", f"workers.{worker}.default", model)
        return True

    def worker_pick_keys(self, key):
        """The open chooser's keys, before the view's own."""
        pick = self.state.get("worker_pick") or {}
        items = pick.get("items") or []
        index = max(0, min(pick.get("index") or 0, max(0, len(items) - 1)))
        if key in (curses.KEY_DOWN, ord("j")) and items:
            pick["index"] = min(len(items) - 1, index + 1)
            return True
        if key in (curses.KEY_UP, ord("k")) and items:
            pick["index"] = max(0, index - 1)
            return True
        if key in (27, ord("q")):
            self.state["worker_pick"] = None
            self.state["message"] = "cancelled — nothing written"
            return True
        if key == ord("t") and pick.get("kind") == "model":
            self.state["worker_pick"] = None
            return self.prompt_model(pick.get("worker") or "")
        if key in (10, 13, curses.KEY_ENTER) and items:
            chosen = items[index]
            if pick.get("kind") == "default":
                self.config_action("set", "default_worker", chosen)
            else:
                self.config_action("set", f"workers.{pick.get('worker')}.default", chosen)
            self.state["worker_pick"] = None
            return True
        return True

    def models_keys(self, key):
        """The Models tab's one cursor: the categories, then the models.

        `s` routes a category to the model its numbers point to and `x` clears
        that route: both are machine settings, written by the core.
        """
        rows = models_rows(self.state.get("doc") or {})
        if not rows:
            return False
        models = self.state.setdefault("models", {})
        index = max(0, min(int(models.get("row") or 0), len(rows) - 1))
        if key in (curses.KEY_DOWN, ord("j")):
            models["row"] = min(len(rows) - 1, index + 1)
            return True
        if key in (curses.KEY_UP, ord("k")):
            models["row"] = max(0, index - 1)
            return True
        row = rows[index]
        if row.get("kind") == "model" and key == ord("m"):
            # Plan only the samples this one model still lacks: the core's own
            # dry run says whether there is anything left to run at all.
            worker, _, model = (row.get("model") or "").partition(":")
            if not worker or not model or model == "default":
                self.state["message"] = "no explicit model id to run missing samples for"
                return True
            jobs = self.state["bench"].get("jobs") or 3
            difficulty = self.state["bench"].get("difficulty") or ""
            dry, err = suite_plan("all", [worker], [model], jobs, missing=True,
                                  difficulty=difficulty)
            if dry is None:
                self.state["message"] = f"plan failed: {err}"[:110]
                return True
            if dry and dry[0].startswith("nothing missing"):
                self.state["message"] = dry[0]
                return True
            entry = {"label": row["model"], "worker": worker, "model": model,
                     "argv": suite_argv("all", [worker], [model], jobs,
                                        missing=True, difficulty=difficulty),
                     "dry": dry, "run": None, "missing": True}
            self.state["bench"].update(suite="all", workers=[worker],
                                       suite_models=[model], suite_dry=None,
                                       suite_error="", multi=[entry], marks=[])
            self.state["bench"]["stage"] = "suite_confirm"
            self.state["offset"] = 0
            self.state["view"] = VIEWS.index("Run")
            return True
        if row.get("kind") != "category":
            return False
        category = row.get("category") or ""
        if key == ord("s") and row.get("pick"):
            self.config_action("set", f"routing.{category}", row["pick"])
            return True
        if key == ord("x"):
            self.config_action("set", f"routing.{category}", "")
            return True
        return False

    def worker_keys(self, key):
        if self.state.get("worker_pick"):
            return self.worker_pick_keys(key)
        workers = (self.state["doc"] or {}).get("workers") or []
        if not workers:
            return False
        index = max(0, min(self.state["worker"], len(workers) - 1))
        worker = workers[index]
        name = worker.get("name", "")

        if key in (curses.KEY_DOWN, ord("j")):
            self.state["worker"] = min(len(workers) - 1, index + 1)
            return True
        if key in (curses.KEY_UP, ord("k")):
            self.state["worker"] = max(0, index - 1)
            return True
        if key == ord("d"):
            return self.open_worker_pick("default")
        if key == ord("e"):
            if worker.get("enabled", True):
                self.config_action("disable", name)
            else:
                self.config_action("enable", name)
            return True
        if key == ord("m"):
            return self.open_worker_pick("model", name)
        if key == ord("M"):
            # Step through the models configured for this worker: a worker often
            # has several useful ones, and switching should not mean retyping an
            # id from memory.
            options = worker.get("models") or []
            if not options:
                self.state["message"] = (
                    f"{name} has no model list yet: set one with "
                    f"handoff config set workers.{name}.models a,b")
                return True
            current = worker.get("default_model") or ""
            at = options.index(current) if current in options else -1
            self.config_action("set", f"workers.{name}.default",
                               options[(at + 1) % len(options)])
            return True
        if key == ord("l"):
            # A model that can wait all night and one that must not: the limit
            # belongs to the model, so the key reads the worker's default one.
            model = worker.get("default_model") or ""
            if not model:
                self.state["message"] = "pick a model first: m"
                return True
            self.config_action("--user", "set", f"timeouts.models.{model}",
                               "default" if model_time_limit(self.state["doc"] or {}, model) == "none"
                               else "0")
            return True
        if key == ord("a"):
            if worker.get("configured"):
                self.state["message"] = f"{name} is already in the config"
            else:
                self.config_action("add-worker", name)
            return True
        if key == ord("x"):
            if self.state.get("confirm_remove") == name:
                self.config_action("remove-worker", name)
                self.state["confirm_remove"] = ""
            else:
                self.state["confirm_remove"] = name
                self.state["message"] = (f"press x again to remove {name} from the config "
                                    "(the adapter file stays)")
            return True
        return False

    def run_land(self, col, index):
        """Put the Run tab's cursor on `index` in `col`, and show its detail."""
        run = self.state["run"]
        run["col"] = col
        rows = run_rows(self.state, col)
        run["cursor"][col] = index
        run.update({"plan": None, "plan_error": ""})
        landed = rows[index] if rows else {}
        item = landed.get("item") or {}
        if landed.get("kind") == "past" and item.get("branch"):
            run["review_branch"] = item["branch"]
        if landed.get("kind") == "sweep":
            # The detail under the columns follows the cursor.
            self.state["bench"].update(selected=item.get("id") or "", at=0.0)
        return True

    def run_keys(self, key):
        run = self.state["run"]
        stage = run["stage"]

        # A preset, a sweep or a review started from this tab owns the keys
        # until it is dismissed, exactly as it did in its own tab.
        if (self.state["bench"].get("stage") or "browse") != "browse":
            return self.bench_keys(key)
        if (self.state["review"].get("stage") or "browse") != "browse":
            return self.history_keys(key)

        if stage == "select":
            col = run.get("col", 0)
            rows = run_rows(self.state, col)
            here = max(0, min(run["cursor"][col], max(0, len(rows) - 1)))
            row = rows[here] if rows else {}
            kind = row.get("kind")
            enter = key in (10, 13, curses.KEY_ENTER)

            if key in (curses.KEY_DOWN, ord("j")) and rows:
                return self.run_land(col, min(len(rows) - 1, here + 1))
            if key in (curses.KEY_UP, ord("k")) and rows:
                return self.run_land(col, max(0, here - 1))
            if key in (ord("h"), ord("l")):
                run["col"] = 0 if key == ord("h") else 1
                return True
            if enter and kind == "suite":
                # A category runs as a preset; space is what unfolds it.
                self.open_picker(self.state["bench"], row["name"])
                return True
            if (enter or key == ord(" ")) and row.get("key"):
                opened = run["opened"]
                run["opened"] = ([k for k in opened if k != row["key"]]
                                 if row["key"] in opened else opened + [row["key"]])
                return True
            if enter and kind == "brief":
                run["index"] = run["briefs"].index(row["path"])
                resolved, err = plan(row["path"])
                run.update({"plan": resolved, "plan_error": err or ""})
                if resolved is not None:
                    run["stage"] = "confirm"
                    self.state["offset"] = 0
                else:
                    self.state["message"] = f"plan failed: {err}"[:110]
                return True
            if key == ord("b") and kind == "brief":
                bench = self.state["bench"]
                bench.update(stage="choose", briefs=list(run["briefs"]),
                             index=run["briefs"].index(row["path"]),
                             workers=sweep_workers(self.state["doc"]), plan=None,
                             plan_error="", brief="")
                self.state["offset"] = 0
                return True
            if (enter or key == ord("v")) and kind == "bench":
                run.update({"stage": "confirm_default",
                            "default_action": {"kind": "validate" if key == ord("v")
                                               else "try", "row": row["row"]}})
                self.state["offset"] = 0
                return True
            if (enter or key == ord("v")) and kind in ("tool", "past"):
                branch = ((row.get("item") or {}).get("branch") if kind == "past"
                          else run.get("review_branch") or review_default(self.state["doc"]))
                if not branch:
                    self.state["message"] = "no branch to review: no run in usage.csv has one"
                    return True
                return self.start_review(branch)
            if key == ord("r"):
                current = run["briefs"][run["index"]] if run["briefs"] else ""
                found = brief_candidates()
                run["briefs"] = found
                run["index"] = found.index(current) if current in found else 0
                run.update({"plan": None, "plan_error": ""})
                load_defaults(self.state)  # the shipped list can change too
                self.state["bench"]["at"] = 0.0  # and the sweeps
                return False  # let the global r reload status too
            if key == ord("f"):
                path = self.prompt("brief path: ")
                if path:
                    if path not in run["briefs"]:
                        run["briefs"].insert(0, path)
                    run["index"] = run["briefs"].index(path)
                    if "briefs" not in run["opened"]:
                        run["opened"].append("briefs")
                    run.update({"plan": None, "plan_error": "", "col": 0})
                    run["cursor"][0] = 1 + run["index"]
                self.state["message"] = ""
                return True
            return False

        if stage == "confirm_default":
            action = run.get("default_action") or {}
            row = action.get("row") or {}
            if key == ord("y"):
                argv = default_command(row, action.get("kind"))
                start_core(self.state, run, argv, "handoff " + " ".join(argv))
                self.state["offset"] = 0
                self.state["message"] = ("validating a fixture spends nothing"
                                        if action.get("kind") == "validate"
                                        else "run started")
                return True
            if key in (ord("n"), ord("q"), 27):
                run.update({"stage": "select", "default_action": None})
                self.state["message"] = "cancelled — nothing ran"
                return True
            return False

        if stage == "confirm":
            if key == ord("y"):
                run_brief(self.state)
                self.state["offset"] = 0
                self.state["message"] = "run started"
                return True
            if key in (ord("n"), ord("q"), 27):
                run.update({"stage": "select", "plan": None, "plan_error": ""})
                self.state["message"] = "cancelled — nothing ran"
                return True
            return False

        if stage == "running":
            if key in (curses.KEY_DOWN, ord("j")):
                self.state["offset"] = min(max(0, len(run["log"]) - 1), self.state["offset"] + 1)
                return True
            if key in (curses.KEY_UP, ord("k")):
                self.state["offset"] = max(0, self.state["offset"] - 1)
                return True
            if key == ord("x"):
                if run["abort_armed"]:
                    try:
                        run["proc"].terminate()
                        self.state["message"] = "sent SIGTERM to the worker"
                    except (AttributeError, OSError) as exc:
                        self.state["message"] = f"could not terminate: {exc}"
                    run["abort_armed"] = False
                else:
                    run["abort_armed"] = True
                    self.state["message"] = "press x again to terminate the worker"
                return True
            return False

        # done
        if key in (10, 13, curses.KEY_ENTER):
            run.update({"stage": "select", "plan": None, "plan_error": "",
                        "log": [], "code": None, "default_action": None})
            self.state["offset"] = 0
            return True
        if key in (curses.KEY_DOWN, ord("j")):
            self.state["offset"] = min(max(0, len(run["log"]) - 1), self.state["offset"] + 1)
            return True
        if key in (curses.KEY_UP, ord("k")):
            self.state["offset"] = max(0, self.state["offset"] - 1)
            return True
        return False

    def history_keys(self, key):
        """The History view: pick a past run, then send it for review.

        A review is several real runs (one per worker), so v only asks the core
        for a dry run: nothing spends until y on the screen that follows.
        """
        review = self.state["review"]
        stage = review.get("stage") or "browse"
        recent = usage_scope(self.state.get("doc") or {}, self.state)[1].get("recent") or []
        run = review.get("run") or {}

        if stage == "confirm":
            if key == ord("y"):
                branch = review.get("branch") or ""
                review["run"] = new_run()
                start_core(self.state, review["run"], ["review", branch],
                           "review " + branch)
                review["stage"] = "running"
                self.state["offset"] = 0
                self.state["message"] = "review started"
                return True
            if key in (ord("n"), 27):
                review.update(stage="browse", dry=None)
                self.state["message"] = "cancelled — nothing ran"
                return True
            return False

        if stage == "running":
            if (key in (10, 13, curses.KEY_ENTER)
                    and run.get("stage") != "running"
                    and not run_is_busy(self.state)):
                review.update(stage="browse", run=None, dry=None)
                self.state["offset"] = 0
                return True
            return False

        # browse: the cursor is the run v would send for review
        index = max(0, min(review.get("index") or 0, max(0, len(recent) - 1)))
        if key in (curses.KEY_DOWN, ord("j")) and recent:
            review["index"] = min(len(recent) - 1, index + 1)
            return True
        if key in (curses.KEY_UP, ord("k")) and recent:
            review["index"] = max(0, index - 1)
            return True
        if key == ord("v") and recent:
            if self.state.get("scope") == "global":
                self.state["message"] = "v reviews a run of this repo: press g first"
                return True
            return self.start_review(recent[index].get("branch") or "")
        return False

    def start_review(self, branch):
        """Ask the core for the review's dry run; y on the next screen spends."""
        code, out, err = handoff("review", branch, "--dry-run")
        if code == 0:
            self.state["review"].update(branch=branch, dry=out.splitlines(),
                                        stage="confirm")
            self.state["offset"] = 0
        else:
            first = (err.strip().splitlines() or [f"exited {code}"])[0]
            self.state["message"] = f"review refused: {first}"[:110]
        return True

    def open_picker(self, bench, preset):
        """The model picker for one preset: who runs it, and with which model.

        The status object supplies every worker row (fast, always current); the
        model listing only adds ids, so a slow listing delays nothing but the
        extras and its failure is not worth an error line.
        """
        models = bench.get("models") or {}
        models_error = ""
        if not models:
            # Short timeout: the listing asks every installed CLI at once, and a
            # picker that waits on a slow one is worse than one with fewer ids.
            # One CLI that hangs costs every worker its ids, so the failure is
            # said out loud (`u` retries) instead of looking like a machine
            # with one model per worker.
            models, err = models_doc(timeout=15)
            bench["models"] = models
            models_error = "" if models else (err or "no ids listed")
        free_only = bool((models or {}).get("free_only"))
        bench.update(stage="picker", preset=preset, pair_index=0, opened=[],
                     models_error=models_error, free_only=free_only,
                     pairs=model_rows(self.state["doc"] or {}, models,
                                      sweep_workers(self.state["doc"]),
                                      free_only),
                     suite=preset, suite_models=[], suite_dry=None,
                     suite_error="", marks=[], multi=[])
        self.state["offset"] = 0

    def rebuild_suite_entries(self, bench):
        """Rebuild every planned entry's argv and dry run from the bench values.

        `j`, `r` and `d` each change one value on the confirmation and nothing
        else, so one loop serves all three: what the screen shows is exactly
        what `y` would run.
        """
        jobs = bench.get("jobs") or 3
        repeat = bench.get("repeat") or 3
        difficulty = bench.get("difficulty") or ""
        failed = ""
        for entry in bench.get("multi") or []:
            missing = entry.get("missing", False)
            argv = suite_argv(bench.get("suite") or "all",
                              [entry["worker"]], [entry["model"]], jobs,
                              missing=missing, repeat=repeat,
                              difficulty=difficulty)
            dry, err = suite_plan(bench.get("suite") or "all",
                                  [entry["worker"]], [entry["model"]],
                                  jobs, missing=missing, repeat=repeat,
                                  difficulty=difficulty)
            entry["argv"] = argv
            entry["dry"] = dry or []
            failed = err or failed
        bench["suite_error"] = failed or ""
        return jobs, repeat, difficulty

    def bench_keys(self, key):
        """A preset or a sweep started from the Run tab: pick, confirm, run."""
        bench = self.state["bench"]
        stage = bench.get("stage") or "browse"
        run = bench.get("run") or {}

        if stage == "choose":
            briefs = bench.get("briefs") or []
            index = max(0, min(bench.get("index") or 0, max(0, len(briefs) - 1)))
            if key in (curses.KEY_DOWN, ord("j")) and briefs:
                bench["index"] = min(len(briefs) - 1, index + 1)
                return True
            if key in (curses.KEY_UP, ord("k")) and briefs:
                bench["index"] = max(0, index - 1)
                return True
            if key in (10, 13, curses.KEY_ENTER) and briefs:
                brief = briefs[index]
                workers = bench.get("workers") or []
                resolved, err = sweep_plan(brief, workers)
                bench.update(brief=brief, plan=resolved, plan_error=err or "")
                if resolved is not None:
                    bench["stage"] = "confirm"
                    self.state["offset"] = 0
                else:
                    self.state["message"] = f"plan failed: {err}"[:110]
                return True
            if key in (27, ord("b")):
                bench["stage"] = "browse"
                self.state["message"] = "cancelled — nothing ran"
                return True
            return False

        if stage == "confirm":
            if key == ord("y"):
                argv = sweep_argv(bench.get("brief") or "", bench.get("workers") or [])
                bench["run"] = new_run()
                start_core(self.state, bench["run"], argv, " ".join(argv))
                bench["stage"] = "running"
                self.state["offset"] = 0
                self.state["message"] = "sweep started"
                return True
            if key in (ord("n"), ord("q"), 27):
                bench.update(stage="browse", plan=None)
                self.state["message"] = "cancelled — nothing ran"
                return True
            return False

        if stage == "picker":
            pairs = bench.get("pairs") or []
            rows = group_rows(pairs, bench.get("opened"))
            index = max(0, min(bench.get("pair_index") or 0, max(0, len(rows) - 1)))
            opened = list(bench.get("opened") or [])
            if key in (curses.KEY_DOWN, ord("j")) and rows:
                bench["pair_index"] = min(len(rows) - 1, index + 1)
                return True
            if key in (curses.KEY_UP, ord("k")) and rows:
                bench["pair_index"] = max(0, index - 1)
                return True
            if key in (curses.KEY_RIGHT, ord("l")) and rows:
                worker = rows[index].get("worker") or ""
                if rows[index].get("more") and worker not in opened:
                    bench["opened"] = opened + [worker]
                return True
            if key in (curses.KEY_LEFT, ord("h")) and rows:
                worker = rows[index].get("worker") or ""
                if worker in opened:
                    folded = [name for name in opened if name != worker]
                    bench["opened"] = folded
                    after = group_rows(pairs, folded)
                    bench["pair_index"] = next(
                        (i for i, row in enumerate(after)
                         if row.get("head") and row.get("worker") == worker), index)
                return True
            if key == ord("f"):
                # The flag is a config fact, so it is written by `handoff config`
                # and the rows come back from `handoff models`: this screen never
                # decides which plan a model is on.
                want = "false" if bench.get("free_only") else "true"
                self.config_action("--user", "set", "models.free_only", want)
                bench["models"] = {}
                bench["models_error"] = ""
                self.open_picker(bench, bench.get("preset") or "all")
                self.state["message"] = ("free only: on" if want == "true"
                                         else "free only: off")
                return True
            if key == ord("u"):
                # Ask the CLIs again: a listing that timed out once is worth a
                # second try, and nothing else in this screen can produce ids.
                bench["models"] = {}
                bench["models_error"] = ""
                self.open_picker(bench, bench.get("preset") or "all")
                return True
            if key == ord(" ") and rows:
                # A mark names the pair, not the row: the rows fold and unfold
                # under the cursor while the choice stays put.
                marked = list(bench.get("marks") or [])
                wanted = pair_key(rows[index].get("pair"))
                if wanted in marked:
                    bench["marks"] = [mark for mark in marked if mark != wanted]
                    self.state["message"] = ""
                elif len(marked) >= 3:
                    self.state["message"] = "3 pairs at a time: unmark one first"
                else:
                    bench["marks"] = marked + [wanted]
                    self.state["message"] = ""
                return True
            if key in (10, 13, curses.KEY_ENTER) and rows:
                # Marked rows run, one core process each, in the order they were
                # marked; with none marked the cursor row runs alone. One pair
                # per process is the point: one worker, one model, one sweep,
                # never a cross product of them.
                suite = bench.get("preset") or "all"
                known = {pair_key(pair): pair for pair in pairs}
                chosen = [known[mark] for mark in bench.get("marks") or []
                          if mark in known]
                if not chosen:
                    chosen = [rows[index].get("pair") or {}]
                jobs = bench.get("jobs") or 3
                repeat = bench.get("repeat") or 3
                difficulty = bench.get("difficulty") or ""
                multi = []
                for pair in chosen:
                    worker = pair.get("worker") or ""
                    model = pair.get("model") or ""
                    dry, err = suite_plan(suite, [worker], [model], jobs,
                                          repeat=repeat,
                                          difficulty=difficulty)
                    if dry is None:
                        self.state["message"] = f"plan failed: {err}"[:110]
                        bench["multi"] = []
                        return True
                    multi.append({"label": pair.get("label") or pair_key(pair),
                                  "worker": worker, "model": model,
                                  "argv": suite_argv(suite, [worker], [model],
                                                     jobs, repeat=repeat,
                                                     difficulty=difficulty),
                                  "dry": dry, "run": None})
                bench.update(suite=suite, workers=[e["worker"] for e in multi],
                             suite_models=[e["model"] for e in multi],
                             suite_dry=None, suite_error="", multi=multi)
                bench["stage"] = "suite_confirm"
                self.state["offset"] = 0
                return True
            if key in (27, ord("n")):
                bench["stage"] = "browse"
                self.state["message"] = "cancelled — nothing ran"
                return True
            return False

        if stage == "suite_confirm":
            if key in (ord("j"), ord("r"), ord("d")):
                if key == ord("j"):
                    bench["jobs"] = cycle(bench.get("jobs") or 3, 8)
                elif key == ord("r"):
                    bench["repeat"] = cycle(bench.get("repeat") or 3, 10)
                else:
                    bench["difficulty"] = next_difficulty(
                        bench.get("difficulty") or "")
                jobs, repeat, difficulty = self.rebuild_suite_entries(bench)
                self.state["message"] = (f"jobs {jobs} · repeat {repeat} · "
                                         f"difficulty {difficulty or 'all'}")
                return True
            if key == ord("y"):
                entries = bench.get("multi") or []
                if not entries:
                    # Nothing marked and nothing planned: keep the old shape, one
                    # process, so this screen is never a dead end.
                    argv = suite_argv(bench.get("suite") or "all",
                                      bench.get("workers") or [],
                                      bench.get("suite_models") or [],
                                      bench.get("jobs") or 3,
                                      repeat=bench.get("repeat") or 3,
                                      difficulty=bench.get("difficulty") or "")
                    entries = [{"label": " ".join(argv), "argv": argv, "run": None,
                                "dry": [], "worker": "", "model": ""}]
                    bench["multi"] = entries
                for entry in entries:
                    entry["run"] = new_run()
                    start_core(self.state, entry["run"], entry["argv"],
                               " ".join(entry["argv"]))
                # One process per pair: the tab's `run` slot is not the thing
                # in flight any more, `bench_runs` reads the entries.
                bench["run"] = None
                bench["stage"] = "running"
                self.state["offset"] = 0
                self.state["message"] = ("started " + f"{len(entries)} pair(s)"
                                         if len(entries) > 1 else "suite started")
                return True
            if key in (ord("n"), 27):
                bench.update(stage="browse", suite_dry=None, multi=[], marks=[])
                self.state["message"] = "cancelled — nothing ran"
                return True
            return False

        if stage in ("running", "done"):
            runs = bench_runs(self.state)
            if not runs:
                return False
            current = run or runs[0]
            if key in (curses.KEY_DOWN, ord("j")):
                self.state["offset"] = min(max(0, len(current.get("log") or []) - 1),
                                      self.state["offset"] + 1)
                return True
            if key in (curses.KEY_UP, ord("k")):
                self.state["offset"] = max(0, self.state["offset"] - 1)
                return True
            if stage == "running" and key == ord("x"):
                # One press arms every pair; the next one signals each core
                # process that is still running.
                if any(slot.get("abort_armed") for slot in runs):
                    failed = ""
                    last = ""
                    for slot in runs:
                        slot["abort_armed"] = False
                        if slot.get("stage") != "running":
                            continue
                        # The core stops the sweep and every worker under it; the
                        # marker is what it knows, so the pid is only the key.
                        try:
                            ok, msg = stop_sweeps(slot["proc"].pid)
                        except (AttributeError, OSError):
                            ok, msg = False, ""
                        if ok:
                            last = msg
                            continue
                        failed = msg
                        try:
                            slot["proc"].terminate()
                        except (AttributeError, OSError) as exc:
                            failed = f"could not terminate: {exc}"
                    self.state["message"] = failed or last or "sent SIGTERM to the sweep"
                else:
                    for slot in runs:
                        slot["abort_armed"] = True
                    self.state["message"] = "press x again to terminate the sweep"
                return True
            if stage == "done":
                if key in (10, 13, curses.KEY_ENTER, 27):
                    bench.update(stage="browse", run=None, plan=None, at=0.0,
                                 multi=[], marks=[])
                    self.state["offset"] = 0
                    return True
                if key == ord("b"):
                    bench.update(stage="choose", briefs=brief_candidates(), index=0,
                                 workers=sweep_workers(self.state["doc"]),
                                 multi=[], marks=[])
                    self.state["offset"] = 0
                    return True
            return False

        # browse: the Run tab's columns own the keys
        return False

    # --- the loop ------------------------------------------------------------

    def loop(self, screen):
        self.stdscr = screen
        try:
            curses.curs_set(0)
        except curses.error:
            # A terminal that cannot hide the cursor (TERM=dumb, some minimal
            # emulators) is ugly here, not broken: draw on and leave it visible.
            pass
        screen.keypad(True)
        # The mouse, all of it: the wheel scrolls, a click picks, a motion
        # hovers. A terminal that reports none of it makes these no-ops rather
        # than errors, which is why they are wrapped.
        try:
            curses.mousemask(curses.ALL_MOUSE_EVENTS | curses.REPORT_MOUSE_POSITION)
            curses.mouseinterval(0)
        except curses.error:
            pass
        # Everything, motion included, said in the terminal's own words: curses
        # masks report presses only, and hovering is a motion.
        print("\033[?1003h", end="", flush=True)
        if self.open_setup_on_start:
            self.load_now()  # the wizard needs the document before it opens
        else:
            self.first_load()
        if self.open_setup_on_start and self.state.get("setup") is None:
            # Opened with --setup or --first-run (a first run): the wizard is the
            # first thing on screen. open_setup writes the starter file first
            # when the repo has none, which a first run always needs.
            self.open_setup_on_start = False
            self.state["setup_only"] = self.setup_only
            self.open_setup()
        try:
            self.key_loop(screen)
        finally:
            print("\033[?1003l", end="", flush=True)

    def key_loop(self, screen):
        """The keys, until q: the frame, one getch, then whoever owns that key."""
        typed = []  # keys pressed before the first document, replayed after it
        while True:
            # While a worker runs, wake up every 200ms so the log keeps moving;
            # while a load is in flight, 50ms so the first frame fills in almost
            # immediately. Idle, once a second: the reset countdowns are drawn
            # from their own timestamps, so a still screen would be a stale one.
            screen.timeout(50 if self.state.get("loading")
                           else 200 if run_is_busy(self.state) else 1000)
            self.adopt()
            # A load that never lands must not turn the 50ms tick into a spin.
            if (self.state.get("loading") and self.state.get("pending") is None
                    and time.time() - self.state.get("load_started", 0) > 15):
                self.state["loading"] = False
                self.state["error"] = "status is taking too long; press r to retry"
            booting = self.state.get("boot") and self.state.get("loading")
            while typed and not booting:
                curses.ungetch(typed.pop())  # last first: the queue is a stack
            run = self.state["run"]
            if run["stage"] == "done" and not run["reloaded"]:
                run["reloaded"] = True
                self.request_load()
                self.state["message"] = f"run exited {run['code']} — status reloaded"
            # The Benchmarks tab can have several core processes in flight at
            # once, and it is finished when the last of them is: this is also
            # what makes a preset's results draw, since the stage only reaches
            # `done` here.
            runs = bench_runs(self.state)
            if runs and all(slot.get("stage") == "done" and not slot.get("reloaded")
                            for slot in runs):
                for slot in runs:
                    slot["reloaded"] = True
                self.state["bench"].update(stage="done", at=0.0, selected="")
                self.state["message"] = (f"{len(runs)} pair(s) finished — "
                                         "the results are under the list")
            self.frame()
            key = screen.getch()
            # A q with nothing typed before it quits at once; otherwise it waits
            # its turn behind the keys that came first.
            if booting and key != -1 and (typed or key != ord("q")):
                typed.append(key)
                continue
            if key == -1:
                # A tick, not a keystroke: nothing to handle but the clock.
                self.refresh_quota()
                self.refresh_benchmarks()
                # The Overview is the one screen whose rows move on their own:
                # a run's steps and tokens climb while it works, so reload it
                # while any run is going — and less often when none is.
                if VIEWS[self.state["view"]] == "Overview" and not self.state.get("loading"):
                    fresh = 5 if (self.state.get("doc") or {}).get("running") else 15
                    if time.time() - self.state.get("load_started", 0) >= fresh:
                        self.request_load()
                continue
            if self.state.get("quit"):
                return
            if self.state.get("setup") is not None:
                if key == curses.KEY_MOUSE:
                    # The wheel moves the form's cursor, a click picks a stage
                    # or a row, and a motion says which line the pointer is
                    # over, so that line is underlined on the next frame.
                    try:
                        _id, x, y, _z, bstate = curses.getmouse()
                    except curses.error:
                        continue
                    setup = self.state["setup"]
                    top, left = self.state.get("setup_origin") or (0, 0)
                    line, col = y - top, x - left
                    if bstate & curses.BUTTON4_PRESSED:
                        setup.wheel(-1)
                    elif bstate & getattr(curses, "BUTTON5_PRESSED", 0x200000):
                        setup.wheel(1)
                    elif mouse.clicked(bstate, curses):
                        setup.click(line, col)
                    self.state["setup_hover"] = line
                    continue
                self.setup_keys(key)
                if self.state.get("quit"):
                    # The wizard was the whole job (--setup): leave now, rather
                    # than drawing an interface frame and waiting for a second
                    # keystroke to dismiss it.
                    return
                continue
            if key == curses.KEY_MOUSE:
                # The wheel scrolls this view, a click picks the row or the tab
                # under it. A terminal whose report disagrees with this frame is
                # not an error: drop the event and wait for the next one.
                try:
                    _id, x, y, _z, bstate = curses.getmouse()
                except curses.error:
                    continue
                hit = mouse.on_mouse(self.state, x, y, bstate,
                                     screen.getmaxyx()[0], VIEWS, curses)
                # A row of the Run tab moves that tab's cursor, which this
                # module owns: mouse.py only says which row was clicked.
                if hit and hit.get("kind") == "run":
                    self.run_land(*hit["value"])
                continue
            view = VIEWS[self.state["view"]]
            if view in ("Overview", "Workers", "History") and key == ord("g"):
                if not (self.state.get("doc") or {}).get("repo"):
                    self.state["message"] = "not in a repo: these are already every repo's runs"
                    continue
                wide = self.state.get("scope") != "global"
                self.state["scope"] = "global" if wide else "repo"
                self.state["review"]["index"] = 0
                self.state["message"] = ("showing every repo's runs" if wide
                                         else "showing this repo's runs")
                continue
            if view == "Overview" and key != ord("x"):
                self.state["stop_armed"] = False
            if view == "Overview" and key == ord("h"):
                # A machine setting, written by the core like every other one.
                on = (self.state.get("doc") or {}).get("session_hint", True)
                self.config_action("--user", "set", "session.hint",
                                   "false" if on else "true")
                self.state["message"] = ("handoff off: new Claude sessions are "
                                         "not told to delegate" if on else
                                         "handoff on: new Claude sessions plan "
                                         "and delegate")
                continue
            if view == "Overview" and key == ord("x"):
                # A sweep this session did not start is still a sweep: the core
                # knows every marker, so x stops them all from here.
                sweeps = (self.state.get("doc") or {}).get("sweeps") or []
                if not any(sweep.get("state") == "running" for sweep in sweeps):
                    self.state["message"] = "no sweep is running"
                    continue
                if self.state.get("stop_armed"):
                    self.state["stop_armed"] = False
                    _ok, msg = stop_sweeps()
                    self.state["message"] = msg
                    self.request_load()
                else:
                    self.state["stop_armed"] = True
                    self.state["message"] = "press x again to stop every running sweep"
                continue
            if view == "Workers" and self.worker_keys(key):
                continue
            if view == "Run" and self.run_keys(key):
                continue
            if view == "History" and self.history_keys(key):
                continue
            if view == "Models" and self.models_keys(key):
                continue
            if self.other_keys(key):
                continue
            # A page at a time, in every view: where j/k move a cursor, this
            # is what still reaches the bottom of a long body.
            if key == curses.KEY_NPAGE:
                self.state["offset"] += 10
            elif key == curses.KEY_PPAGE:
                self.state["offset"] = max(0, self.state["offset"] - 10)
            elif key in (curses.KEY_DOWN, ord("j")):
                self.state["offset"] += 1
            elif key in (curses.KEY_UP, ord("k")):
                self.state["offset"] = max(0, self.state["offset"] - 1)
            elif key in (ord("q"), 27):
                return


def interactive(initial_brief="", setup=False, setup_only=False):
    """Open the terminal and run until q. The only entry into curses."""
    curses.wrapper(Screen(initial_brief, setup=setup, setup_only=setup_only).loop)

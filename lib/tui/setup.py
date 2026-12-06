"""the setup screen: the same wizard, answered with a selection instead of a line.

The line-based `handoff init --wizard` stays, because a pipe, a script and CI
have no screen. This is the same interview for a person at a terminal: the worker
list is a list, the models are the ids the CLI itself publishes, and nothing is
written until the review stage is confirmed.

Six stages: environment, workers, models, execution, settings, review. What a run
may write and how it behaves are one question — the Execution stage holds both,
one row per setting and one line saying what the selected setting does. Settings
is the screen's own look: a theme, written to the user config like any other
setting and read back by the screen on the next frame.

Two rules carry over unchanged from the line version:

  * every write is a `handoff config ...` call, so the core stays the only
    writer of either config file (design principle 2);
  * whether this machine is set up is `handoff init --finish`'s answer, which
    runs `doctor`. A required check that fails leaves the configuration written
    and the machine unmarked.

The model catalogues are asked for in the background: `handoff models` is a
subprocess that may spend its whole timeout, and a form that opens only when the
slowest CLI has answered is a form that reads as a hang.

This module holds the state machine and its rendering. `screen.py` owns the
terminal: keys arrive here, and every fact leaves through the `run` callable.
"""

import json
import threading

from .fmt import table
from .style import (S_BAD, S_DIM, S_HEAD, S_OK, S_PICK, S_STRONG, S_WARN, THEMES,
                    clip, glyphs)

STAGES = ("Environment", "Workers", "Models", "Execution", "Settings", "Review")

# Run behaviour and guardrails, in the order a person thinks about them: who
# runs, how long, how often, then what no run may touch.
EXECUTION = (
    ("default_worker", "default worker",
     "the worker a run uses when the brief does not name one"),
    ("timeout", "worker timeout (s)",
     "how long one round may take before the run calls it a failure"),
    ("rounds", "resume rounds (0-9)",
     "how many times a capped worker may be resumed, in the same session"),
    ("budget", "resume budget (s)",
     "total worker seconds across those rounds; empty means the worker timeout"),
    ("forbidden", "a run may never write",
     "repo-relative prefixes a worker must not change; a diff that touches one fails the run"),
    ("refuse", "must not exist before a run",
     "leftovers such as .env: a run refuses to start while one is present"),
    ("prefix", "branch prefix",
     "the branch a run creates is this prefix plus the brief's name"),
    ("vibe_slim", "vibe: slim session",
     "four tools and a short prompt on every step, about 30% fewer tokens (docs/workers.md: Vibe, a slimmer session)"),
)


def _facts(doc):
    """The config facts the screen edits, read from the core's own status."""
    cfg = (doc or {}).get("config") or {}
    timeouts = cfg.get("timeouts") or {}

    def text(value):
        return "" if value is None else str(value)

    return {
        "default_worker": text(cfg.get("default_worker")),
        "timeout": text(timeouts.get("worker")),
        "rounds": text(cfg.get("continue_rounds", 0)),
        "budget": text(cfg.get("continue_budget")),
        "forbidden": " ".join(cfg.get("forbidden") or []),
        "refuse": " ".join(cfg.get("refuse_if_exists") or []),
        "prefix": text(cfg.get("branch_prefix")) or "handoff/",
        "vibe_slim": "on" if cfg.get("vibe_slim") else "off",
    }


class Setup:
    """One run through the setup stages.

    `run` is the only door to the core: `(code, out, err) = run("config", "set",
    key, value)`. Nothing here reads a config file or computes a fact of its own.
    """

    def __init__(self, doc, run, ask):
        self.doc = doc or {}
        self.run = run
        self.ask = ask            # (label) -> text; "" when cancelled
        self.stage = 0
        self.index = 0
        self.message = ""
        self.closed = False       # the screen should go back to where it was
        self.finished = None      # what `init --finish --json` said
        self.applying = False

        self.facts = _facts(self.doc)
        # The theme the screen is drawn with: a saved name, never empty.
        self.facts["theme"] = self.doc.get("theme") or "default"
        # Whose background a palette paints on: its own, or the terminal's.
        self.facts["background"] = self.doc.get("background") or "theme"
        self.workers = {w.get("name", ""): w for w in (self.doc.get("workers") or [])}
        self.order = [w.get("name", "") for w in (self.doc.get("workers") or [])]
        # What the screen shows, not what is written: a toggle is a wish until
        # the review stage confirms it.
        self.enabled = {name: bool(w.get("enabled", True)) for name, w in self.workers.items()}
        self.added = []
        self.changes = {}         # config key -> value, applied on confirm
        self.models = {}          # name -> `handoff models` object, once it answers
        self.asking = set()       # workers a thread is asking the CLI about now
        self.shape = None         # what the cursor rows were built from
        self.typing = None        # {"worker": name, "text": "..."} while a box is open
        self.rows = []            # the flattened list the cursor moves over
        # What the mouse needs: the stage line the cursor row is drawn on, the
        # stage line each row is drawn on, the output line a click picks, and
        # where each tab sits on the tab line.
        self.cursor_line = 0
        self.row_line = {}
        self.hits = {}
        self.tab_spans = []
        self.retry()

    # --- the model catalogues ------------------------------------------------

    def _ask_models(self, name, refresh=False):
        """The one place that runs `handoff models`; returns its document or None."""
        args = ["models", "--worker", name, "--json"]
        if refresh:
            args.append("--refresh")
        code, out, err = self.run(*args)
        doc = None
        if code == 0 and out.strip():
            try:
                doc = json.loads(out)
            except json.JSONDecodeError:
                doc = None
        if doc is None and (err or out).strip():
            self.message = f"handoff models {name}: {clip((err or out).strip(), 70)}"
        self.models[name] = doc
        return doc

    def load_models(self, name, refresh=False):
        """Ask and wait. A dump has no loop to fall back into; the screen does not
        use this — `start_models` asks without blocking."""
        if name in self.models and not refresh:
            return self.models[name]
        self.asking.discard(name)
        return self._ask_models(name, refresh)

    def start_models(self, refresh=False):
        """Ask every enabled CLI in the background, so the stage opens at once.

        Each answer lands in `models` when it arrives; the loop redraws on its
        tick, so the list fills in under the cursor instead of holding the whole
        screen hostage to the slowest subprocess.
        """
        for name in self.order:
            if not self.enabled.get(name) or name in self.asking:
                continue
            if name in self.models and not refresh:
                continue
            if refresh:
                self.models.pop(name, None)
            self.asking.add(name)
            threading.Thread(target=self._ask_models_quietly, args=(name, refresh),
                             daemon=True).start()

    def _ask_models_quietly(self, name, refresh):
        """The thread body: never raises into a background thread's void."""
        try:
            self._ask_models(name, refresh)
        except Exception as exc:                                   # noqa: BLE001
            self.models[name] = None
            self.message = f"handoff models {name}: {clip(str(exc), 70)}"
        finally:
            self.asking.discard(name)

    def catalogue(self, name):
        doc = self.models.get(name) or {}
        return (doc.get("workers") or [{}])[0] or {}

    def picked(self, name):
        """The ids selected for a worker: the pending change, or what the config has."""
        key = f"workers.{name}.models"
        if key in self.changes:
            return [x for x in self.changes[key].split(",") if x]
        return list((self.workers.get(name) or {}).get("models") or [])

    def default_of(self, name):
        key = f"workers.{name}.default"
        if key in self.changes:
            return self.changes[key]
        return (self.workers.get(name) or {}).get("default_model") or ""

    def toggle(self, name, model_id):
        picked = self.picked(name)
        if model_id in picked:
            picked = [x for x in picked if x != model_id]
        else:
            picked.append(model_id)
        self.changes[f"workers.{name}.models"] = ",".join(picked)
        # A default that is no longer in the set cannot stay: a run would ask for
        # a model this worker is not configured to use.
        current = self.default_of(name)
        if current and current not in picked:
            self.changes[f"workers.{name}.default"] = picked[0] if picked else ""

    def make_default(self, name, model_id):
        self.changes[f"workers.{name}.default"] = model_id
        if model_id not in self.picked(name):
            self.changes[f"workers.{name}.models"] = ",".join(self.picked(name) + [model_id])

    # --- moving around -------------------------------------------------------

    def rows_for_stage(self):
        """The lines the cursor moves over, as (kind, name, value) triples."""
        stage = STAGES[self.stage]
        if stage == "Workers":
            return [("worker", name, "") for name in self.order]
        if stage == "Models":
            rows = []
            for name in self.order:
                if not self.enabled.get(name):
                    continue
                rows.append(("worker", name, ""))
                if name in self.asking:
                    rows.append(("waiting", name, ""))
                    continue
                entry = self.catalogue(name)
                if entry.get("source") == "listed":
                    for model in entry.get("models") or []:
                        rows.append(("model", name, model.get("id", "")))
                elif entry.get("source") == "known":
                    # A built-in list for a CLI that cannot be asked: the ids its
                    # author knows it takes, then whatever is already picked and
                    # missing from it, so a configured id is never unreachable.
                    rows.append(("instructions", name, ""))
                    known = [model.get("id", "") for model in entry.get("models") or []]
                    for model_id in known:
                        rows.append(("model", name, model_id))
                    for model_id in self.picked(name):
                        if model_id and model_id not in known:
                            rows.append(("model", name, model_id))
                    rows.append(("ids", name, ""))
                else:
                    # The instructions say how to find an id; the box under them is
                    # where it goes, so the answer is entered where it is asked for.
                    rows.append(("instructions", name, ""))
                    rows.append(("ids", name, ""))
            return rows
        if stage == "Execution":
            return [("field", field, "") for field, _label, _what in self.execution()]
        if stage == "Settings":
            return ([("theme", name, "") for name, _what in THEMES]
                    + [("background", "background", "")])
        return []

    def preview_theme(self):
        """The theme the screen should paint with right now.

        On Settings the cursor row is a preview, so the palette changes as the
        cursor moves and space is what keeps it; any other stage shows the theme
        the plan has already chosen.
        """
        if (STAGES[self.stage] == "Settings" and 0 <= self.index < len(self.rows)
                and self.rows[self.index][0] == "theme"):
            return self.rows[self.index][1]
        return self.facts.get("theme") or "default"

    def retry(self, keep=False):
        """Rebuild the cursor rows, staying on the same line when it survived."""
        before = None
        if keep and self.rows and 0 <= self.index < len(self.rows):
            before = self.rows[self.index]
        self.rows = self.rows_for_stage()
        if before is not None and before in self.rows:
            self.index = self.rows.index(before)
        elif self.rows:
            self.index = max(0, min(self.index, len(self.rows) - 1))
        else:
            self.index = 0

    def sync(self):
        """Called before every draw: keep the open stage's rows in step.

        A background answer changes how many rows the Models stage has, and the
        cursor must not jump when it does.
        """
        if STAGES[self.stage] != "Models":
            return
        self.start_models()
        shape = (frozenset(self.asking), tuple(sorted(self.models)))
        if shape != self.shape:
            self.shape = shape
            self.retry(keep=True)

    def go(self, stage, wait=False):
        """Move to a stage. `wait` asks the CLIs and blocks — a dump needs the
        answers in the frame it is about to print."""
        self.stage = max(0, min(stage, len(STAGES) - 1))
        self.index = 0
        self.typing = None
        if STAGES[self.stage] == "Models":
            if wait:
                for name in self.order:
                    if self.enabled.get(name):
                        self.load_models(name)
            else:
                self.start_models()
        self.retry()

    # --- the mouse -----------------------------------------------------------

    def click(self, line, col):
        """A click at a screen line and column of the last frame.

        Line 1 is the tab row, and the tab under the column is the stage; any
        other line a row was drawn on puts the cursor on that row. Returns True
        when the frame has something new to draw.
        """
        if line == 1:
            for x0, x1, stage in self.tab_spans:
                if x0 <= col < x1:
                    self.go(stage)
                    return True
            return False
        if line in self.hits:
            self.index = self.hits[line]
            self.message = ""
            return True
        return False

    def wheel(self, step):
        """The wheel moves the cursor, one notch at a time, inside the rows."""
        if not self.rows:
            return False
        self.index = max(0, min(self.index + step, len(self.rows) - 1))
        return True

    # --- keys ----------------------------------------------------------------

    def key(self, code):
        """One keystroke. Returns True when the screen should redraw."""
        stage = STAGES[self.stage]
        self.message = ""

        if self.typing is not None:
            return self.type_key(code)

        if code in (ord("q"),):
            self.closed = True
            return True
        if code == 27:                     # esc: back a stage, or leave
            if self.stage == 0:
                self.closed = True
            else:
                self.go(self.stage - 1)
            return True
        if code in (curses_left, curses_right, curses_tab):
            self.go(self.stage + (-1 if code == curses_left else 1))
            return True
        if ord("1") <= code <= ord("9"):
            # The tabs are numbered, so the numbers work; inside a box they are
            # characters, which is why the typing branch comes first.
            self.go(min(code - ord("1"), len(STAGES) - 1))
            return True
        if code in (curses_up, ord("k")) and self.rows:
            self.index = max(0, self.index - 1)
            return True
        if code in (curses_down, ord("j")) and self.rows:
            self.index = min(len(self.rows) - 1, self.index + 1)
            return True

        if stage == "Environment":
            if code in (10, 13, curses_enter, ord(" "), ord("n")):
                self.go(1)
            return True

        if stage == "Review":
            if code in (10, 13, curses_enter):
                self.apply()
            return True

        if not self.rows:
            return True
        kind, name, value = self.rows[self.index]

        if stage == "Workers":
            if code in (ord(" "), 10, 13, curses_enter, ord("e")):
                self.enabled[name] = not self.enabled.get(name, True)
                if self.enabled[name] and not (self.workers.get(name) or {}).get("configured"):
                    if name not in self.added:
                        self.added.append(name)
            return True

        if stage == "Models":
            if kind in ("worker", "waiting"):
                if code in (10, 13, curses_enter):
                    self.go(3)
                elif code == ord("r") and kind == "worker":
                    # Re-ask this one CLI, still without blocking the screen.
                    self.models.pop(name, None)
                    self.start_models()
                return True
            if kind in ("instructions", "ids"):
                # The box is the answer: typing at it opens it, seeded with what is
                # already chosen, so a person can edit rather than retype.
                if code in (10, 13, curses_enter, ord("t")):
                    self.open_box(name)
                elif 32 <= code < 127:
                    self.open_box(name, chr(code))
                elif code == ord("r") and kind == "instructions":
                    self.models.pop(name, None)
                    self.start_models()
                return True
            # a model row
            if code in (ord(" "), 10, 13, curses_enter):
                self.toggle(name, value)
            elif code == ord("d"):
                self.make_default(name, value)
            return True

        if stage == "Settings":
            if kind == "theme" and code in (ord(" "), 10, 13, curses_enter):
                self.facts["theme"] = name
            if kind == "background" and code in (ord(" "), 10, 13, curses_enter):
                self.facts["background"] = ("terminal" if self.facts["background"] == "theme"
                                            else "theme")
            return True

        if stage == "Execution":
            if name == "default_worker":
                if code in (ord(" "), 10, 13, curses_enter):
                    self.cycle_default()
                    return True
            if name == "vibe_slim":
                if code in (ord(" "), 10, 13, curses_enter):
                    self.facts["vibe_slim"] = "off" if self.facts["vibe_slim"] == "on" else "on"
                return True
            if code in (10, 13, curses_enter, ord("e")):
                self.edit(name)
            return True

        return True

    def open_box(self, name, seed=""):
        """Open the ids box under a CLI's instructions, holding what is chosen."""
        self.typing = {"worker": name, "text": ", ".join(self.picked(name)) + seed}
        self.retry(keep=True)

    def type_key(self, code):
        text = self.typing["text"]
        if code in (10, 13, curses_enter):
            self.commit_ids()
        elif code == 27:
            self.typing = None
        elif code in (curses_backspace, 127, 8):
            self.typing["text"] = text[:-1]
        elif 32 <= code < 127:
            self.typing["text"] = text + chr(code)
        return True

    def commit_ids(self):
        """Take the box's answer: ids separated by commas or spaces."""
        box = self.typing or {}
        self.typing = None
        name = box.get("worker") or ""
        raw = box.get("text") or ""
        ids = [x for x in raw.replace(",", " ").split() if x]
        if name not in self.workers:
            return
        self.changes[f"workers.{name}.models"] = ",".join(ids)
        self.changes[f"workers.{name}.default"] = ids[0] if ids else ""
        self.retry(keep=True)

    def cycle_default(self):
        """Step the default worker through the ones that would actually run."""
        usable = [n for n in self.order
                  if self.enabled.get(n) and (self.workers.get(n) or {}).get("installed")]
        if not usable:
            self.message = "no worker is enabled and installed"
            return
        current = self.facts["default_worker"]
        at = usable.index(current) if current in usable else -1
        self.facts["default_worker"] = usable[(at + 1) % len(usable)]

    def edit(self, field):
        """Ask for one value on the bottom line and keep it if it fits."""
        label = {"timeout": "worker timeout in seconds: ",
                 "rounds": "resume rounds (0-9): ",
                 "budget": "resume budget in worker seconds (empty = the timeout): ",
                 "forbidden": "paths a worker must never write: ",
                 "refuse": "paths that must not exist before a run: ",
                 "prefix": "branch prefix: "}.get(field, f"{field}: ")
        answer = self.ask(label)
        if not answer:
            return
        self.facts[field] = answer
        if field == "timeout" and not answer.isdigit():
            self.message = "a timeout is a whole number of seconds; not saved"
            self.facts[field] = _facts(self.doc)["timeout"]
        elif field == "rounds" and not (answer.isdigit() and int(answer) <= 9):
            self.message = "resume rounds are 0 to 9; not saved"
            self.facts[field] = _facts(self.doc)["rounds"]
        elif field == "budget" and not answer.isdigit():
            self.message = "a budget is a whole number of seconds; not saved"
            self.facts[field] = _facts(self.doc)["budget"]

    # --- the plan ------------------------------------------------------------

    def planned(self):
        """Every change the review stage will write, in the order it is applied."""
        out = []
        for name in self.order:
            want = self.enabled.get(name, True)
            had = bool((self.workers.get(name) or {}).get("enabled", True))
            if want != had:
                out.append((["config", "enable" if want else "disable", name],
                            f"workers.{name}.{'on' if want else 'off'}"))
        for name in self.added:
            if self.enabled.get(name):
                out.append((["config", "add-worker", name], f"workers.{name} added"))
        for field, key in (("default_worker", "default_worker"), ("timeout", "timeouts.worker"),
                           ("rounds", "continue.rounds"), ("budget", "continue.budget"),
                           ("forbidden", "forbidden"), ("refuse", "refuse_if_exists"),
                           ("prefix", "branch_prefix")):
            value = self.facts.get(field, "")
            if value != _facts(self.doc).get(field, ""):
                out.append((["config", "set", key, value], f"{key} = {value or '(cleared)'}"))
        slim = self.facts.get("vibe_slim", "off")
        if "vibe" in self.workers and slim != _facts(self.doc).get("vibe_slim", "off"):
            out.append((["config", "set", "workers.vibe.slim", "true" if slim == "on" else "false"],
                        f"workers.vibe.slim = {'true' if slim == 'on' else 'false'}"))
        theme = self.facts.get("theme") or "default"
        if theme != (self.doc.get("theme") or "default"):
            out.append((["config", "--user", "set", "ui.theme", theme],
                        f"ui.theme = {theme}"))
        ground = self.facts.get("background") or "theme"
        if ground != (self.doc.get("background") or "theme"):
            out.append((["config", "--user", "set", "ui.background", ground],
                        f"ui.background = {ground}"))
        for key in sorted(self.changes):
            value = self.changes[key]
            out.append((["config", "set", key, value], f"{key} = {value or '(cleared)'}"))
        return out

    def apply(self):
        """Write the plan, then let the core say whether this machine is set up."""
        plan = self.planned()
        failures = []
        for args, label in plan:
            code, out, err = self.run(*args)
            if code != 0:
                tail = [l for l in (err or out).strip().splitlines() if l.strip()]
                failures.append(f"{label}: {tail[-1] if tail else f'exit {code}'}")
        code, out, err = self.run("init", "--finish", "--json")
        self.finished = None
        if out.strip():
            try:
                self.finished = json.loads(out)
            except json.JSONDecodeError:
                self.finished = None
        if self.finished is None:
            failures.append(f"init --finish: {clip((err or out).strip() or code, 70)}")
        self.applying = False
        self.wrote = len(plan) - len(failures)
        self.failures = failures
        self.stage = len(STAGES) - 1
        self.retry()
        if not failures and self.finished and self.finished.get("setup", {}).get("state") in (
                "done", "done-with-warnings"):
            self.message = "set up — this machine is marked as configured"

    def state(self):
        return ((self.finished or {}).get("setup") or {}).get("state") or ""

    # --- rendering -----------------------------------------------------------

    def lines(self, width=100, room=None):
        """The screen as lines. `room` is how many lines the terminal gives it.

        A stage can be longer than the terminal — opencode alone publishes a
        couple of dozen ids — so the body is a window around the cursor, with the
        count of what is above and below. The header, the plan count and the key
        hints stay put: they are what tells a person where they are.
        """
        self.sync()
        out = [""]
        tabs = []
        for i, name in enumerate(STAGES):
            tabs.append(f" {i + 1} {name} " if i == self.stage else f"  {name}  ")
        out.append(S_HEAD + "  SETUP " + " ".join(tabs))
        # The tabs a click can pick: "  SETUP " is eight columns, then each tab
        # text and the one space that separates it from the next.
        self.tab_spans = []
        x = 8
        for i, tab in enumerate(tabs):
            self.tab_spans.append((x, x + len(tab), i))
            x += len(tab) + 1

        stage = STAGES[self.stage]
        self.row_line = {}
        body = getattr(self, f"stage_{stage.lower()}", None)
        stage_lines = body(width) if body else []
        cursor = self.cursor_line
        start = 0
        if room:
            # head(2) + the blank under it + the blank above the count + the
            # count + the hint
            stage_lines, start = self.window(stage_lines, cursor, room - 6)
        # Which output line a click picks which row on: out is the blank, the
        # tab line and one blank, so the first stage line is line 3.
        self.hits = {}
        for at, row in self.row_line.items():
            rel = at - start
            if not 0 <= rel < len(stage_lines):
                continue
            if "line(s) above" in stage_lines[rel] or "line(s) below" in stage_lines[rel]:
                # The window's own count of what is off screen: no row is there.
                continue
            self.hits[3 + rel] = row
        out += [""] + stage_lines
        out.append("")

        if stage == "Review":
            out += self.review(width)
        else:
            out += self.plan_line(width)

        out.append(S_DIM + "  " + self.hint())
        return out

    @staticmethod
    def window(body, cursor, room):
        """The slice of `body` that holds the cursor, and where it starts."""
        if room <= 0 or len(body) <= room:
            return body, 0
        cursor = max(0, min(cursor, len(body) - 1))
        above = cursor >= room - 1
        below = len(body) - cursor > room
        room = max(1, room - (1 if above else 0) - (1 if below else 0))
        start = max(0, min(cursor - room // 2, len(body) - room))
        out = list(body[start:start + room])
        if start:
            out[0] = S_DIM + f"    … {start} line(s) above"
        if start + room < len(body):
            out[-1] = S_DIM + f"    … {len(body) - start - room} line(s) below"
        return out, start

    def hint(self):
        stage = STAGES[self.stage]
        if self.typing is not None:
            return "ids, comma separated · enter saves · esc cancels"
        return {
            "Environment": "enter next · q cancel",
            "Workers": "space on/off · ↑/↓ move · enter next · esc back · q cancel",
            "Models": "space pick · d default · type over a box to name an id · "
                      "r re-ask the CLI · enter next",
            "Execution": "↑/↓ move · space cycles the default worker · e edit · enter next",
            "Settings": "↑/↓ move · space picks a theme or switches the background · → next · esc back",
            "Review": "enter apply · esc back · q close",
        }[stage]

    def stage_environment(self, width):
        """What this machine and this repo are — the facts the rest is built on.

        This is where the read-only page lives now: the config file, its state,
        the display currency, what is priced and what setup still wants. The
        values a person changes are in Execution, next to what they do; there is
        no separate settings screen to go and find.
        """
        doc = self.doc
        checks = (doc.get("diagnostics") or {}).get("checks") or []
        failed = [c for c in checks if c.get("status") == "fail"]
        cfg = doc.get("config") or {}
        setup = doc.get("setup") or {}
        cur = doc.get("currency") or {}
        code = cur.get("code") or "USD"
        if cur.get("per_usd"):
            currency = f"{code} at {cur.get('per_usd')} per USD ({cur.get('source') or 'typed'})"
        elif code == "USD":
            currency = "USD (as vendors report it)"
        else:
            currency = f"{code}, no rate: amounts stay in USD · handoff currency"
        needs = [] if setup.get("completed") else (setup.get("needs") or [])
        lines = [
            f"    repo          {doc.get('repo') or '(not a git repository)'}",
            f"    config        {cfg.get('path') or '(none yet)'}"
            + ("" if cfg.get("valid") else "  (no valid config yet)"),
            f"    setup         {(setup.get('completed_at') or 'never marked')}",
            f"    currency      {currency}",
            f"    prices        {(doc.get('prices') or {}).get('priced', 0)} model(s) priced"
            " · handoff prices",
        ]
        if checks:
            lines.append(f"    doctor        {len(checks) - len([c for c in checks if c.get('status') != 'ok'])} ok"
                         f" · {len(failed)} failed")
            for check in failed[:6]:
                lines.append(S_BAD + f"    ✗ {check.get('name')}: {clip(check.get('detail', ''), width - 24)}")
        else:
            lines.append("    doctor        not run yet (enter to go on, or d on the main screen)")
        if needs:
            lines.append("")
            lines.append(S_WARN + "    still to do:")
            for need in needs[:6]:
                lines.append(S_DIM + "      - " + clip(need, width - 10))
        lines += ["", S_DIM + "    nothing is written until the review stage"]
        self.cursor_line = 0
        return lines

    def stage_workers(self, width):
        rows = []
        for i, name in enumerate(self.order):
            worker = self.workers.get(name) or {}
            here = i == self.index
            on = self.enabled.get(name, True)
            cells = [
                (mark_tri() if here else "  ") + f" {name}",
                "on " if on else "off",
                "yes" if worker.get("installed") else "no",
                (worker.get("default_model") or "default") + (
                    f" +{len(worker.get('models') or []) - 1}"
                    if len(worker.get("models") or []) > 1 else ""),
                ", ".join(filter(None, [
                    worker.get("provider") or "",
                    "resumes" if worker.get("resume") else "no resume",
                    "ready" if worker.get("ready", True) else "template"])),
            ]
            # The cursor is the highlight: reverse video, not only a triangle, so
            # it reads at a glance in a table and inside a submenu alike.
            rows.append((S_PICK if here else ("" if on else S_DIM), cells))
        self.cursor_line = 0
        if not self.order:
            return [S_WARN + "    no adapter files found in share/workers/"]
        # header and rule come first, so the selected row is that much lower.
        self.cursor_line = 2 + self.index
        self.row_line = {2 + i: i for i in range(len(self.order))}
        return table(["worker", "use", "on PATH", "model", "what it says about itself"],
                     rows, aligns="lllll", width=width)

    def stage_models(self, width):
        self.cursor_line = 0
        if not self.rows:
            return [S_WARN + "    no worker is enabled, so there is nothing to choose"]
        mark = glyphs()
        out = []
        for i, (row_kind, row_name, row_value) in enumerate(self.rows):
            here = i == self.index
            pick = S_PICK if here else ""
            if here:
                # The window follows this line, so it must be the line the
                # cursor actually lands on — including the first line of a block
                # of instructions, which is several lines tall.
                self.cursor_line = len(out)
            if row_kind != "waiting":
                # A waiting row draws nothing: its first line is the next row's.
                self.row_line[len(out)] = i
            if row_kind == "worker":
                entry = self.catalogue(row_name) if row_name in self.models else {}
                source = entry.get("source") or ("asking" if row_name in self.asking else "")
                label = {
                    "listed": f"{len(entry.get('models') or [])} model(s) from the CLI",
                    "known": f"{len(entry.get('models') or [])} known model(s) · built in, may be out of date",
                    "instructions": "no listing command",
                    "unavailable": f"not asked: {clip(entry.get('reason') or '', 40)}",
                    "unknown": "the adapter says nothing",
                    "asking": "asking the CLI…",
                }.get(source, "…")
                picked = self.picked(row_name)
                out.append((pick or S_STRONG) +
                           (f" {mark['tri']} " if here else "   ") +
                           f"{row_name} · {label} · {len(picked)} chosen")
                continue
            if row_kind == "waiting":
                continue
            if row_kind == "instructions":
                for line in (self.catalogue(row_name).get("instructions") or "").splitlines():
                    out.append(S_DIM + "        " + clip(line, width - 12))
                continue
            if row_kind == "ids":
                box = self.typing if (self.typing or {}).get("worker") == row_name else None
                text = box["text"] if box else ", ".join(self.picked(row_name))
                caret = mark["caret"] if box else ""
                shown = text or "(the CLI's own default)"
                line = f"      ids [ {shown}{caret} ]"
                if box:
                    out.append(pick + clip(line, width - 6))
                else:
                    out.append((pick or S_DIM) + clip(line, width - 6))
                continue
            picked = self.picked(row_name)
            is_default = row_value == self.default_of(row_name)
            box = f"[{mark['times']}]" if row_value in picked else "[ ]"
            line = f"        {box} {clip(row_value, width - 26)}"
            if is_default:
                line += "   ← default"
            out.append((pick or (S_OK if is_default else "")) + line)
        return out

    def execution(self):
        """The Execution rows: vibe's own setting only when vibe is configured,
        since writing it would otherwise add vibe to the config."""
        return [row for row in EXECUTION if row[0] != "vibe_slim" or "vibe" in self.workers]

    def stage_execution(self, width):
        facts = self.facts
        rows = []
        for i, (field, label, _what) in enumerate(self.execution()):
            here = i == self.index
            value = facts.get(field) or ("(the CLI's own)" if field == "default_worker" else "(none)")
            rows.append((S_PICK if here else S_DIM,
                         [(f"{mark_tri()} {label}" if here else f"   {label}"),
                          clip(str(value), 40)]))
        self.cursor_line = 2 + self.index
        self.row_line = {2 + i: i for i in range(len(rows))}
        out = table(["setting", "value"], rows, aligns="ll", width=width)
        # What the highlighted setting does, in one line: a table of key names is
        # not a question a person can answer.
        field = self._field_at_cursor()
        what = next((w for f, _l, w in self.execution() if f == field), "")
        if what:
            out.append(S_DIM + "    " + clip(what, width - 6))
        out.append(S_DIM + "    resume rounds only work for a worker that can resume a session")
        return out

    def stage_settings(self, width):
        """The colour themes, one row each, the chosen one marked.

        The screen reads the theme back from `handoff status`, so this stage only
        moves the choice into the plan; nothing is written until review.
        """
        chosen = self.facts.get("theme") or "default"
        rows = []
        for i, (name, what) in enumerate(THEMES):
            here = i == self.index
            label = f"{mark_tri()} {name}" if here else f"   {name}"
            if name == chosen:
                label += " (chosen)"
            rows.append((S_PICK if here else S_DIM, [label, clip(what, 60)]))
        # The last row: any palette on the terminal's own background and text
        # colour, keeping only its accents.
        here = self.index == len(THEMES)
        own = (self.facts.get("background") or "theme") == "terminal"
        rows.append((S_PICK if here else S_DIM, [
            f"{mark_tri()} background" if here else "   background",
            "the terminal's own: the theme keeps only its accent colours" if own
            else "the theme's own (space: use the terminal's instead)"]))
        self.cursor_line = 2 + self.index
        self.row_line = {2 + i: i for i in range(len(rows))}
        return table(["theme", "what it looks like"], rows, aligns="ll", width=width)

    def _field_at_cursor(self):
        if not self.rows:
            return ""
        kind, name, _value = self.rows[self.index]
        return name if kind == "field" else ""

    def plan_line(self, width):
        plan = self.planned()
        if not plan:
            return [S_DIM + "    no changes yet"]
        return [S_DIM + f"    {len(plan)} change(s) planned — review shows them"]

    def review(self, width):
        state = self.state()
        out = []
        if getattr(self, "failures", None) is not None:
            if self.failures:
                out.append(S_BAD + f"    {len(self.failures)} change(s) failed:")
                for line in self.failures[:6]:
                    out.append(S_BAD + "      " + clip(line, width - 8))
            elif state in ("done", "done-with-warnings"):
                out.append(S_OK + f"    setup: {state} · {getattr(self, 'wrote', 0)} change(s) written")
            if state == "incomplete":
                failed = ((self.finished or {}).get("doctor") or {}).get("failed")
                out.append(S_WARN + f"    setup: incomplete · {failed} required check(s) failed")
                out.append(S_DIM + "    the configuration is written; this machine is not marked")
                for check in (self.doc.get("diagnostics") or {}).get("checks") or []:
                    if check.get("status") == "fail":
                        out.append(S_BAD + "      ✗ " + check.get("name", "") + ": "
                                   + clip(check.get("detail", ""), width - 16))
            out.append(S_DIM + "    q closes · r on the main screen reloads status")
            return out
        plan = self.planned()
        if not plan:
            return [S_DIM + "    nothing to change: press enter to mark this machine set up"]
        rows = [[clip(label, width - 14)] for _args, label in plan]
        out += table(["a change"], rows, aligns="l", width=width)
        return out


# curses constants, spelled out so this module needs no terminal to be imported
# (the tests import it without one).
curses_up = 259
curses_down = 258
curses_left = 260
curses_right = 261
curses_enter = 343
curses_tab = 9
curses_backspace = 263


def mark_tri():
    return glyphs()["tri"]

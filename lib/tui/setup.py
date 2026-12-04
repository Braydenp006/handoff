"""the setup screen: the same wizard, answered with a selection instead of a line.

The line-based `handoff init --wizard` stays, because a pipe, a script and CI
have no screen. This is the same interview for a person at a terminal: the worker
list is a list, the models are the ids the CLI itself publishes, and nothing is
written until the review stage is confirmed.

Two rules carry over unchanged from the line version:

  * every write is a `handoff config ...` call, so the core stays the only
    writer of either config file (design principle 2);
  * whether this machine is set up is `handoff init --finish`'s answer, which
    runs `doctor`. A required check that fails leaves the configuration written
    and the machine unmarked.

This module holds the state machine and its rendering. `screen.py` owns the
terminal: keys arrive here, and every fact leaves through the `run` callable.
"""

import json

from .fmt import table
from .style import S_BAD, S_DIM, S_HEAD, S_OK, S_STRONG, S_WARN, clip, glyphs

STAGES = ("Environment", "Workers", "Models", "Execution", "Safety", "Review")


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
        "forbidden": " ".join(cfg.get("forbidden") or []),
        "refuse": " ".join(cfg.get("refuse_if_exists") or []),
        "prefix": text(cfg.get("branch_prefix")) or "handoff/",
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
        self.workers = {w.get("name", ""): w for w in (self.doc.get("workers") or [])}
        self.order = [w.get("name", "") for w in (self.doc.get("workers") or [])]
        # What the screen shows, not what is written: a toggle is a wish until
        # the review stage confirms it.
        self.enabled = {name: bool(w.get("enabled", True)) for name, w in self.workers.items()}
        self.added = []
        self.changes = {}         # config key -> value, applied on confirm
        self.models = {}          # name -> `handoff models` object (loaded lazily)
        self.rows = []            # the flattened list the cursor moves over
        self.retry()

    # --- the model catalogues ------------------------------------------------

    def load_models(self, name, refresh=False):
        """Ask the core what this CLI offers, once per worker."""
        if name in self.models and not refresh:
            return self.models[name]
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
        if doc is None:
            self.message = f"handoff models {name} failed: {clip((err or out).strip(), 70)}"
        self.models[name] = doc
        return doc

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
                entry = self.catalogue(name)
                if entry.get("source") == "listed":
                    for model in entry.get("models") or []:
                        rows.append(("model", name, model.get("id", "")))
                else:
                    rows.append(("hint", name, ""))
            return rows
        if stage == "Execution":
            return [("field", "default_worker", ""), ("field", "timeout", ""),
                    ("field", "rounds", "")]
        if stage == "Safety":
            return [("field", "forbidden", ""), ("field", "refuse", ""),
                    ("field", "prefix", "")]
        return []

    def retry(self):
        self.rows = self.rows_for_stage()
        self.index = max(0, min(self.index, len(self.rows) - 1)) if self.rows else 0

    def go(self, stage):
        self.stage = max(0, min(stage, len(STAGES) - 1))
        self.index = 0
        if STAGES[self.stage] == "Models":
            for name in self.order:
                if self.enabled.get(name):
                    self.load_models(name)
        self.retry()

    # --- keys ----------------------------------------------------------------

    def key(self, code):
        """One keystroke. Returns True when the screen should redraw."""
        stage = STAGES[self.stage]
        self.message = ""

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
            if kind == "worker":
                if code in (10, 13, curses_enter):
                    self.go(3)
                return True
            if kind == "hint":
                if code in (ord("t"), 10, 13, curses_enter):
                    self.type_ids(name)
                elif code == ord("r"):
                    self.load_models(name, refresh=True)
                    self.retry()
                return True
            # a model row
            if code in (ord(" "), 10, 13, curses_enter):
                self.toggle(name, value)
            elif code == ord("d"):
                self.make_default(name, value)
            return True

        if stage in ("Execution", "Safety"):
            field = name
            if stage == "Execution" and field == "default_worker":
                if code in (ord(" "), 10, 13, curses_enter):
                    self.cycle_default()
                return True
            if code in (10, 13, curses_enter, ord("e")):
                self.edit(field)
            return True

        return True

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

    def type_ids(self, name):
        """A CLI with no listing command: take the ids the person learned there."""
        answer = self.ask(f"model ids for {name}, comma separated: ")
        if not answer:
            return
        ids = [x.strip() for x in answer.replace(" ", ",").split(",") if x.strip()]
        if not ids:
            return
        self.changes[f"workers.{name}.models"] = ",".join(ids)
        self.changes[f"workers.{name}.default"] = ids[0]
        self.retry()

    def edit(self, field):
        label = {"timeout": "worker timeout in seconds: ",
                 "rounds": "resume rounds (0-9): ",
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
                           ("rounds", "continue.rounds"), ("forbidden", "forbidden"),
                           ("refuse", "refuse_if_exists"), ("prefix", "branch_prefix")):
            value = self.facts.get(field, "")
            if value != _facts(self.doc).get(field, ""):
                out.append((["config", "set", key, value], f"{key} = {value or '(cleared)'}"))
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

    def lines(self, width=100):
        mark = glyphs()
        out = [""]
        tabs = []
        for i, name in enumerate(STAGES):
            tabs.append(f" {i + 1} {name} " if i == self.stage else f"  {name}  ")
        out.append(S_HEAD + "  SETUP " + " ".join(tabs))

        stage = STAGES[self.stage]
        body = getattr(self, f"stage_{stage.lower()}", None)
        out += [""] + (body(width) if body else [])
        out.append("")

        if stage == "Review":
            out += self.review(width)
        else:
            out += self.plan_line(width)

        hint = {
            "Environment": "enter next · q cancel",
            "Workers": "space on/off · ↑/↓ move · enter next · esc back · q cancel",
            "Models": "space pick · d make default · t type ids · r re-ask the CLI · enter next",
            "Execution": "space cycles the default worker · e edit · enter next",
            "Safety": "e edit · enter next · esc back",
            "Review": "enter apply · esc back · q close",
        }[stage]
        out.append(S_DIM + "  " + hint)
        return out

    def stage_environment(self, width):
        doc = self.doc
        checks = (doc.get("diagnostics") or {}).get("checks") or []
        failed = [c for c in checks if c.get("status") == "fail"]
        lines = [
            f"    repo          {doc.get('repo') or '(not a git repository)'}",
            f"    config        {(doc.get('config') or {}).get('path') or '(none yet)'}",
            f"    setup         {((doc.get('setup') or {}).get('completed_at') or 'never marked')}",
            "",
        ]
        if checks:
            lines.append(f"    doctor        {len(checks) - len([c for c in checks if c.get('status') != 'ok'])} ok"
                         f" · {len(failed)} failed")
            for check in failed[:6]:
                lines.append(S_BAD + f"    ✗ {check.get('name')}: {clip(check.get('detail', ''), width - 24)}")
        else:
            lines.append("    doctor        not run yet (enter to go on, or d on the main screen)")
        lines += ["", S_DIM + "    nothing is written until the review stage"]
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
            rows.append(("" if on else S_DIM, cells))
        if not self.order:
            return [S_WARN + "    no adapter files found in share/workers/"]
        return table(["worker", "use", "on PATH", "model", "what it says about itself"],
                     rows, aligns="lllll", width=width)

    def stage_models(self, width):
        if not self.rows:
            return [S_WARN + "    no worker is enabled, so there is nothing to choose"]
        kind, name, value = self.rows[self.index]
        out = []
        for i, (row_kind, row_name, row_value) in enumerate(self.rows):
            here = i == self.index
            if row_kind == "worker":
                entry = self.catalogue(row_name) if row_name in self.models else {}
                source = entry.get("source") or ""
                label = {
                    "listed": f"{len(entry.get('models') or [])} model(s) from the CLI",
                    "instructions": "no listing command",
                    "unavailable": f"not asked: {clip(entry.get('reason') or '', 40)}",
                    "unknown": "the adapter says nothing",
                }.get(source, "…")
                picked = self.picked(row_name)
                out.append((S_STRONG if here else "") +
                           (f" {mark_tri()} " if here else "   ") +
                           f"{row_name} · {label} · {len(picked)} chosen")
                continue
            if row_kind == "hint":
                for line in (self.catalogue(row_name).get("instructions") or "").splitlines():
                    out.append(S_DIM + "        " + clip(line, width - 12))
                continue
            picked = self.picked(row_name)
            is_default = row_value == self.default_of(row_name)
            box = "[×]" if row_value in picked else "[ ]"
            line = f"        {box} {clip(row_value, width - 26)}"
            if is_default:
                line += "   ← default"
            out.append((S_OK if is_default else "") + line)
        return out

    def stage_execution(self, width):
        facts = self.facts
        rows = []
        for i, (field, label) in enumerate((("default_worker", "default worker"),
                                            ("timeout", "worker timeout (s)"),
                                            ("rounds", "resume rounds (0-9)"))):
            here = i == self.index
            value = facts.get(field) or ("(the CLI's own)" if field == "default_worker" else "-")
            rows.append(("" if here else S_DIM,
                         [(f"{mark_tri()} {label}" if here else f"   {label}"), str(value)]))
        out = table(["setting", "value"], rows, aligns="ll", width=width)
        out.append(S_DIM + "    resume rounds only work for a worker that can resume a session")
        return out

    def stage_safety(self, width):
        facts = self.facts
        rows = []
        for i, (field, label) in enumerate((("forbidden", "a run may never write"),
                                            ("refuse", "must not exist before a run"),
                                            ("prefix", "branch prefix"))):
            here = i == self.index
            rows.append(("" if here else S_DIM,
                         [(f"{mark_tri()} {label}" if here else f"   {label}"),
                          clip(facts.get(field) or "(none)", 44)]))
        out = table(["setting", "value"], rows, aligns="ll", width=width)
        if not (self.doc.get("repo") or ""):
            out.append(S_WARN + "    not in a repository: these only mean something per repo")
        return out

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


def mark_tri():
    return glyphs()["tri"]

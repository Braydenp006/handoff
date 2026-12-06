"""the seven views, each a rendering of the core's JSON."""

import os
import time

from .style import MARKS, S_BAD, S_DIM, S_HEAD, S_OK, S_STRONG, S_WARN, clip, glyphs, plain
from .core import handoff, plan, plan_lines
from .fmt import branch_short, delta_money, facts, human, money, seconds, section, section_exact, table, when
from .quota import doctor_summary, quota_of, quota_section, worker_quota, worker_state, worker_stats
from .run import default_command, new_run, run_log_lines, run_rows
from .bench import MIN_RUNS, baseline_fact, group_rows, pair_key, recommend, sweep_argv
from .setup import STAGES, Setup


# Six views: what this machine reads (Execution, the settings that change
# things, lives in the setup screen beside the wizard that writes them).
VIEWS = ["Overview", "Workers", "History", "Run", "Models", "Planned"]


def model_cell(worker):
    """The worker's default model, and how many others are configured beside it.

    A worker often has several useful models (opencode carries its provider in
    the id, vibe takes an alias), so the cell says +N instead of hiding them.
    """
    default = worker.get("default_model") or ""
    extra = max(0, len(worker.get("models") or []) - (1 if default in (worker.get("models") or []) else 0))
    text = default or "default"
    return f"{clip(text, 24)} +{extra}" if extra else clip(text, 24)


def bench_results(run, state, width):
    """A finished run, printed under the list it was started from: nothing lost."""
    g = glyphs()
    code = run.get("code")
    elapsed = seconds((run.get("ended") or time.time())
                      - (run.get("started") or time.time()))
    passed = code == 0
    lines = ["", section("results", width),
             (S_OK if passed else S_BAD)
             + f"    exited {code} after {elapsed} {g['dot']} "
             + ("every sample passed" if passed
                else "some samples did not: the log says which"),
             ""]
    lines += run_log_lines(run, state)
    lines += ["", S_DIM + "    esc goes back to the run list · "
                          "b plans a sweep"]
    return lines


def wrap_line(text, width, indent="    "):
    """Break `text` at spaces so no line is wider than `width`.

    The confirmation screen shows the exact argv, and an argv is not allowed to
    be half-shown: a model id like `mistral/deepseek-v4-1-flash-1017` pushed it
    past 80 columns, and clipping it hid the `--jobs 3` that says how much runs
    at once. Wrapping keeps every character visible.
    """
    lines, line = [], indent
    for word in (text or "").split():
        candidate = line + ("" if line == indent else " ") + word
        if len(candidate) > width and line != indent:
            lines.append(line)
            line = indent + word
        else:
            line = candidate
    lines.append(line)
    return lines


def bench_multi_results(multi, state, width):
    """Every marked pair's results, one block each: nothing is folded away.

    Marking two rows starts two core processes with two outputs, so the
    finished screen counts them and shows the tail of each log under the
    section of its own, instead of a single "exited 0" that says nothing about
    which pair produced it.
    """
    g = glyphs()
    total = len(multi)
    lines = ["", section("results", width)]
    for i, entry in enumerate(multi, 1):
        run = entry.get("run") or {}
        code = run.get("code")
        label = clip(entry.get("label") or "?", max(12, width - 10))
        lines += ["", section(f"{i}/{total} {label}", width),
                  (S_OK if code == 0 else S_BAD)
                  + f"    exited {code} {g['dot']} "
                  + ("every sample passed" if code == 0
                     else "some samples did not: the log says which")]
        log = run.get("log") or []
        lines += ["    " + line for line in (log[-8:] if log else ["(no output yet)"])]
    lines += ["", S_DIM + "    esc goes back to the run list · "
                          "b plans a sweep"]
    return lines


def bench_flow(doc, state=None, width=100):
    """A preset or a sweep the Run tab started: pick, confirm, run, results."""
    state = state or {}
    bench = state.get("bench") or {}
    stage = bench.get("stage") or "browse"
    run = bench.get("run") or {}
    multi = bench.get("multi") or []
    g = glyphs()

    if stage == "choose":
        lines = ["", section("plan a sweep", width),
                 S_DIM + "    one brief, several workers: the core resolves every "
                         "combination before anything spends", ""]
        briefs = bench.get("briefs") or []
        if not briefs:
            lines += [S_WARN + "    no brief found. Put one in .handoff/."]
        else:
            index = max(0, min(bench.get("index") or 0, len(briefs) - 1))
            lines.append("    brief (newest first):")
            for i, path in enumerate(briefs):
                mark = g["tri"] if i == index else " "
                lines.append(f"     {mark} {path}")
        workers = bench.get("workers") or []
        if workers:
            lines += ["", f"    workers: {', '.join(workers)} {g['dot']} each one's "
                          "configured model, one sample each"]
        else:
            lines += ["", S_WARN + "    no worker is installed, ready and enabled; "
                                   "tab 2 fixes that"]
        lines += ["", S_DIM + "    enter resolves the plan (nothing is spent) · "
                              "esc cancels"]
        return lines

    if stage == "picker":
        preset = bench.get("preset") or "all"
        pairs = bench.get("pairs") or []
        marks = bench.get("marks") or []
        rows = group_rows(pairs, bench.get("opened"))
        lines = ["", section(f"pick a model for {preset}", width),
                 S_DIM + "    the preset runs 3 samples for the model you pick: "
                         "the core plans it before anything spends", ""]
        if not rows:
            lines += [S_WARN + "    no worker is installed, ready and enabled; "
                               "tab 2 fixes that"]
        else:
            index = max(0, min(bench.get("pair_index") or 0, len(rows) - 1))
            # A worker's ids fold under it, but a worker with sixty of them
            # would push the header off the screen: the window follows the
            # cursor instead.
            room = max(4, (state.get("rows") or 20) - 6)
            total = len(rows)
            start = max(0, min(index - room // 2, max(0, total - room)))
            lines.append("    worker:model")
            for i in range(start, min(total, start + room)):
                row = rows[i]
                pair = row.get("pair") or {}
                mark = g["tri"] if i == index else " "
                # The triangle stays first and the star says the pair is marked
                # to run, so the cursor and the choice never trade places.
                star = "* " if pair_key(pair) in marks else ""
                label = clip(pair.get("label") or "?", max(12, width - 16))
                more = int(row.get("more") or 0)
                if row.get("head") and more:
                    label += f" +{more}" if not row.get("open") else f" -{more}"
                lead = "     " if row.get("head") else "       "
                lines.append(f"{lead}{mark} {star}{label} {g['dot']} "
                             f"{pair.get('provider') or '-'}")
            if total > room:
                lines.append(S_DIM + f"    {index + 1} of {total} {g['dot']} "
                                     "↑/↓ moves · enter plans it")
        if bench.get("models_error"):
            lines.append(S_WARN + "    ids not listed: "
                         + clip(bench.get("models_error"), max(10, width - 26)) + " · u retries")
        if bench.get("free_only"):
            lines.append(S_DIM + "    free only: on · f shows every model")
        if marks:
            lines.append(S_DIM + f"    {len(marks)} marked: enter plans each one "
                                 "as its own sweep")
        lines += ["", S_DIM + "    → or l opens a worker, ← or h folds it · "
                              "space marks a pair (3 at most) · "
                              "f only free models · "
                              "enter shows the plan · esc cancels"]
        return lines

    if stage == "suite_confirm":
        multi = bench.get("multi") or []
        total = len(multi)
        lines = ["", section("confirm", width)]
        for i, entry in enumerate(multi, 1):
            argv_text = f"{i}/{total} handoff " + " ".join(entry.get("argv") or [])
            lines += wrap_line(argv_text, width)
        # The gate is printed before the plans and the plans are clipped: a
        # 28-fixture sweep printed every line of its dry run, which pushed the
        # one line that says this spends quota off the bottom of the screen.
        lines += ["", S_WARN + "    every sample is a real run: this spends each "
                               "worker's quota"]
        if bench.get("suite_error"):
            lines.append(S_BAD + f"    plan failed: {bench['suite_error']}")
        lines += ["", S_OK + "    y runs them all",
                  "    n or esc cancels — nothing has run yet", ""]
        room = max(4, (state or {}).get("rows") or 24)
        body = []
        for entry in multi:
            for line in entry.get("dry") or []:
                body.append(S_DIM + "    " + clip(line, width - 6))
        if len(body) > room:
            body = body[:room] + [S_DIM + f"    … {len(body) - room} more line(s)"]
        lines += body
        return lines

    if stage == "confirm":
        argv_text = "handoff " + " ".join(sweep_argv(bench.get("brief") or "",
                                                     bench.get("workers") or []))
        lines = ["", section("confirm", width), f"    {clip(argv_text, width - 8)}", "",
                 S_WARN + "    every sample is a real run: this spends each worker's "
                          "quota"]
        plan = bench.get("plan") or {}
        samples = plan.get("samples") or []
        rows = [[s.get("worker") or "-", s.get("model") or "default",
                 s.get("branch") or "-"] for s in samples]
        lines += [""] + table(["worker", "model", "branch"], rows, aligns="lll",
                              width=width)
        lines += ["", f"    {len(samples)} sample(s), repeat {plan.get('repeat') or 1} "
                      f"{g['dot']} one brief, {len(bench.get('workers') or [])} "
                      "worker(s)"]
        if bench.get("plan_error"):
            lines += [S_BAD + f"    plan failed: {bench['plan_error']}"]
        lines += ["", S_OK + "    y runs it",
                  "    n or esc cancels — nothing has run yet"]
        return lines

    if stage == "running" and multi:
        # One core process per marked pair: each line is a pair, the log below
        # is the first one's, so the screen never pretends there is one sweep.
        lines = ["", section("sweeping", width),
                 S_DIM + f"    {len(multi)} pair(s), one core process each, "
                         "at the same time"]
        for i, entry in enumerate(multi, 1):
            entry_run = entry.get("run") or {}
            elapsed = seconds(time.time() - (entry_run.get("started") or time.time()))
            label = clip(entry.get("label") or "?", max(12, width - 24))
            state_text = "done" if entry_run.get("stage") == "done" else f"{elapsed} elapsed"
            lines.append(f"    {i}/{len(multi)} {label} {g['dot']} {state_text}")
        if any((entry.get("run") or {}).get("abort_armed") for entry in multi):
            lines += [S_WARN + "    press x again to terminate every sweep"]
        else:
            lines += [S_DIM + "    ↑/↓ scrolls the first log · x terminates · "
                              "q quits (it keeps going)"]
        return lines + [""] + run_log_lines(multi[0].get("run") or {}, state)

    if stage == "running" and run:
        argv_text = "handoff " + " ".join(run.get("argv") or [])
        elapsed = seconds(time.time() - (run.get("started") or time.time()))
        lines = ["", section("sweeping", width),
                 f"    {clip(argv_text, max(20, width - 22))} {g['dot']} "
                 f"{elapsed} elapsed"]
        if run.get("abort_armed"):
            lines += [S_WARN + "    press x again to terminate the sweep"]
        else:
            lines += [S_DIM + "    one sample per combination, in order · "
                              "↑/↓ scrolls · x terminates · q quits (it keeps going)"]
        return lines + [""] + run_log_lines(run, state)

    # done: the results of what ran, until esc goes back to the list
    return (bench_multi_results(multi, state, width) if multi
            else bench_results(run, state, width))


def sweep_detail(detail, width):
    """One stored sweep: its facts, then a row per worker:model combination."""
    g = glyphs()
    totals = detail.get("totals") or {}
    cost = totals.get("cost") or {}
    lines = ["", section_exact(clip(detail.get("id") or "", max(12, width - 12)), width)]
    failed = int(totals.get("acceptance_failed") or 0) + int(totals.get("errors") or 0)
    pairs = [
        ("brief", clip(detail.get("brief") or "-", max(20, width - 26))),
        ("base", (detail.get("base") or "-")[:8] + f" {g['dot']} repeat "
                 f"{detail.get('repeat') or 1}"),
        ("ran", f"{totals.get('finished', 0)}/{totals.get('runs', 0)} samples "
                f"{g['dot']} {totals.get('passed', 0)} passed"),
        ("failed", f"{failed}" + (" (see the table)" if failed else "")),
        ("cost", money(cost.get("usd"), cost.get("known"))
         + ("" if cost.get("known") else " (unreported)")),
        ("baseline", baseline_fact(detail, g)),
    ]
    if int(totals.get("acceptance_failed") or 0):
        pairs.append(("acceptance", f"{totals.get('acceptance_failed')} failed"))
    if int(totals.get("errors") or 0):
        pairs.append(("errors", f"{totals.get('errors')} sample(s) did not produce work"))
    lines += facts(pairs, width)

    rows = []
    unfinished = 0
    for combo in detail.get("combos") or []:
        c = combo.get("cost") or {}
        samples = int(combo.get("samples") or 0)
        finished = int(combo.get("finished") or 0)
        passed_n = int(combo.get("passed") or 0)
        rows_total = int(combo.get("ledger_rows") or 0)
        disagrees = int(combo.get("ledger_disagrees") or 0)
        if finished < samples:
            unfinished += 1
        mark = ""
        if disagrees:
            mark = S_WARN
        elif finished < samples:
            mark = S_DIM
        elif finished and not passed_n:
            mark = S_BAD
        rows.append((mark, [
            combo.get("worker") or "-",
            clip(combo.get("model") or "default", 22),
            str(samples),
            f"{passed_n}/{finished}" + ("*" if finished < samples else ""),
            seconds(combo.get("median_duration_s")),
            human(combo.get("median_total_tokens")),
            money(c.get("usd"), c.get("known")),
            ("base" if (combo.get("savings") or {}).get("reason") == "claude is the baseline"
             else delta_money((combo.get("savings") or {}).get("usd"))),
            "DIFFERS" if disagrees else ("no row" if not rows_total else "agrees"),
        ]))
    lines += [""] + table(
        ["worker", "model", "n", "pass", "median", "tokens", "cost", "saved", "ledger"],
        rows, aligns="llrrrrrl", width=width)
    reasons = sorted({(combo.get("savings") or {}).get("reason") or ""
                      for combo in detail.get("combos") or []}
                     - {"", "claude is the baseline"})
    if reasons:
        lines.append(S_DIM + "    n/a because: "
                     + clip("; ".join(reasons), max(20, width - 20)))
    lines += ["", S_DIM + "    cost is what the worker reported: '-' means it "
                          "reported none, $0.00 means it ran free",
              S_DIM + "    saved is claude's reported cost for the same brief minus this "
                      "row, where both reported one and both passed",
              S_DIM + "    ledger is the usage.csv row for the same branch, a second "
                      "opinion on the stored result"]
    if unfinished:
        notes = sum(int(c.get("ledger_disagrees") or 0) for c in detail.get("combos") or [])
        lines.append(S_DIM + f"    * an unfinished sample: the sweep stopped before it "
                             f"ran ({unfinished} combination(s))")
        if notes:
            lines.append(S_WARN + f"    {notes} combination(s) disagree with usage.csv: "
                                  "read the run log, not this table")
    return lines


def usage_scope(doc, state):
    """("repo", usage) inside a repo unless g chose global; ("global", usage_global) otherwise."""
    if (doc or {}).get("repo") and (state or {}).get("scope") != "global":
        return "repo", doc.get("usage") or {}
    return "global", (doc or {}).get("usage_global") or {}


def scope_hint(doc, scope, what):
    """The line under a toggled section: which runs these are, and what g does."""
    if scope == "repo":
        return S_DIM + f"    {what} in this repo {glyphs()['dot']} g shows {what} globally"
    if (doc or {}).get("repo"):
        return S_DIM + f"    {what} globally {glyphs()['dot']} g shows this repo"
    return S_DIM + f"    {what} globally: not in a repo, so this is every repo's runs"


def view_overview(doc, state=None, width=100):
    """Everything a first look needs: system, workers, usage, recent runs."""
    def runs_text(n):
        return f"{n} run" if n == 1 else f"{n} runs"

    cfg = doc.get("config") or {}
    git = doc.get("git") or {}
    scope, usage = usage_scope(doc, state)
    diag = doc.get("diagnostics") or {}
    workers = doc.get("workers") or []
    quota = quota_of(doc, state)
    groups = usage.get("groups") or []
    totals = usage.get("totals") or {}
    cost = usage.get("cost") or {}
    stats = worker_stats(groups)

    lines = [""]
    # The whole point of the tool, said first: what delegation has saved across
    # every repo (a fact the core counts), or that there is nothing yet.
    if "usage_global" in doc:
        saved = doc.get("usage_global") or {}
        tally = (saved.get("savings") or {}).get("tokens") or {}
        delegated_runs = int(tally.get("delegated_runs") or 0)
        lines.append(section("tokens saved", width))
        if delegated_runs > 0:
            repos = int(saved.get("repos") or 0)
            lines.append(S_STRONG + clip(
                f"    {human(tally.get('delegated'))} tokens saved across "
                f"{repos} {'repo' if repos == 1 else 'repos'}", width))
            said = f"    {runs_text(delegated_runs)} done by cheaper workers instead of claude"
            priced = (saved.get("savings") or {}).get("money") or {}
            if priced.get("usd") is not None:
                said += (f" {glyphs()['dot']} ~{money(priced['usd'])} saved "
                         f"vs {priced.get('baseline_model')}")
            lines.append(S_DIM + clip(said, width))
        else:
            lines.append(S_DIM + clip("    nothing saved yet: every passed run on a "
                                      "worker other than claude counts", width))
        lines.append("")
    lines.append(section("system", width))
    config_state = ("valid" if cfg.get("valid") else
                    "invalid JSON" if cfg.get("exists") else "missing → handoff init")
    default = next((w["name"] for w in workers if w.get("default")),
                   cfg.get("default_worker") or "")
    ready = [w["name"] for w in workers
             if w.get("installed") and w.get("ready", True) and w.get("enabled", True)]
    dirty = [w for w in git.get("worktrees") or [] if w.get("dirty")]
    worktrees = len(git.get("worktrees") or [])
    pairs = [
        ("repo", doc.get("repo") or "(not a git repository)"),
        ("config", config_state + (f" {glyphs()['dot']} default {default}" if default else "")),
        ("branch", (git.get("branch") or "-")
         + (" (uncommitted work)" if git.get("dirty") else "")),
        ("worktrees", f"{worktrees}" + (f" ({len(dirty)} with uncommitted work)" if dirty else "")),
        ("workers", " ".join(ready) or "none ready"),
        ("doctor", doctor_summary(diag)),
    ]
    lines += facts(pairs, width)
    # Setup is the one thing a run cannot work around, so it is said before the
    # checks that merely warn (§5: the wizard is resumable, and visible).
    setup = doc.get("setup") or {}
    if not setup.get("completed"):
        lines.append(S_WARN + "      setup is not finished: press w, or run handoff init")
        for need in setup.get("needs") or []:
            lines.append(S_DIM + f"        - {need}")
    for check in (diag.get("checks") or []) if diag else []:
        if check.get("status") != "ok":
            mark = S_WARN if check.get("status") == "warn" else S_BAD
            note = "!" if check.get("status") == "warn" else "x"
            lines.append(mark + f"      {note} {check.get('name')}: {check.get('detail')}")

    lines += ["", section("workers", width)]
    rows = []
    for worker in workers:
        stat = stats.get(worker.get("name")) or {}
        name = ("* " if worker.get("default") else "  ") + worker.get("name", "?")
        cells = [
            name,
            worker_state(worker),
            worker.get("provider") or "-",
            model_cell(worker),
            str(stat.get("runs", 0)) if stat else "-",
            f"{stat.get('pass_rate', 0)}%" if stat else "-",
            money(stat.get("cost"), stat.get("cost_known")) if stat else "-",
        ]
        mark = "" if worker_state(worker) == "ready" else S_DIM
        rows.append((mark, cells))
    lines += table(["worker", "state", "provider", "model", "runs", "pass", "cost"],
                   rows, aligns="llllrrr", width=width)
    lines += [S_DIM + "    * marks the default worker "
                    f"{glyphs()['dot']} tab 2 manages them {glyphs()['dot']} "
                    "tab 4 runs a brief"]

    lines += quota_section(quota, width)

    lines += ["", section("usage in this repo" if scope == "repo" else "usage globally", width)]
    if scope == "repo":
        lines.append(S_DIM + "    g shows usage globally")
    elif doc.get("repo"):
        lines.append(S_DIM + "    g shows usage in this repo")
    else:
        lines.append(S_DIM + "    global: not in a repo, so this is every repo's runs")
    if not groups:
        lines += [S_DIM + "    no runs yet — press 4 to run a brief"]
    else:
        rows = []
        for group in sorted(groups, key=lambda g: -int(g.get("runs") or 0))[:6]:
            worker, _sep, model = (group.get("model") or "").partition(":")
            rows.append([
                worker or "-",
                model or "-",
                str(group.get("runs", 0)),
                f"{group.get('pass_rate', 0)}%",
                human(group.get("median_tokens")),
                seconds(group.get("median_s")),
                money(group.get("cost"), group.get("cost_known")),
            ])
        lines += table(["worker", "model", "runs", "pass", "median tok", "took", "cost"],
                       rows, aligns="llrrrrr", width=width)
        cost_text = money(cost.get("total"), cost.get("known"))
        if not cost.get("known"):
            cost_text += " (no worker reports a cost for these runs)"
        lines += ["", f"    {totals.get('runs', 0)} run(s) {glyphs()['dot']} "
                      f"{totals.get('passed', 0)} passed {glyphs()['dot']} "
                      f"{totals.get('failed', 0)} failed {glyphs()['dot']} "
                      f"{totals.get('pass_rate', 0)}% {glyphs()['dot']} cost {cost_text}"]

    # The tally is a fact the core already counted; the view only reads it,
    # never the csv, and wraps it when the terminal is too narrow for one line.
    savings = usage.get("savings") or {}
    tally = savings.get("tokens") or {}
    delegated_runs = int(tally.get("delegated_runs") or 0)
    claude_runs = int(tally.get("claude_runs") or 0)

    if savings and (delegated_runs or claude_runs):
        label = "saved     "
        one = (f"    {label}{human(tally.get('delegated'))} tokens delegated "
               f"({runs_text(delegated_runs)}) {glyphs()['dot']} "
               f"{human(tally.get('sent_to_claude'))} sent to claude "
               f"({runs_text(claude_runs)})")
        if len(one) <= width:
            lines.append(one)
        else:
            lines += [f"    {label}{human(tally.get('delegated'))} delegated "
                      f"({runs_text(delegated_runs)})",
                      f"    {' ' * len(label)}"
                      f"{human(tally.get('sent_to_claude'))} to claude "
                      f"({runs_text(claude_runs)})"]

    # Under the tally, what it saved in money: the core prices it, the view
    # only prints that figure, or the reason there is none.
    saved_money = savings.get("money") if isinstance(savings, dict) else None
    if isinstance(saved_money, dict):
        priced_runs = int(saved_money.get("priced_runs") or 0)
        unpriced_runs = int(saved_money.get("unpriced_runs") or 0)
        if priced_runs + unpriced_runs > 0:
            label = "money     "
            counts = runs_text(priced_runs)
            if unpriced_runs:
                counts += f", {unpriced_runs} unpriced"
            counts = f"({counts})"
            usd = saved_money.get("usd")
            baseline = saved_money.get("baseline_model") or "claude"
            if usd is None:
                reason = str(saved_money.get("reason") or "not priced")
                lines.append(clip(f"    {label}n/a - {reason}", width))
            else:
                head = f"    {label}~{money(usd)} saved"
                tail = f"vs {baseline} {counts}"
                if len(head) + len(tail) + 1 <= width:
                    lines.append(clip(f"{head} {tail}", width))
                else:
                    lines += [clip(head, width),
                              clip(f"    {' ' * len(label)}{tail}", width)]

    running = doc.get("running") or []
    if running:
        lines += ["", section(f"running · {len(running)}", width)]
        rows = []
        for run in running:
            stage = run.get("stage") or "?"
            rounds = int(run.get("round") or 0)
            if rounds > 0:
                stage = f"{stage} {rounds}"
            # What the run is for, in this order: the brief's title, its file
            # name, then the branch, which a run always has.
            brief = (run.get("title") or run.get("brief")
                     or branch_short(run.get("branch") or "-"))
            steps = int(run.get("steps") or 0)
            tokens = int(run.get("tokens") or 0)
            rows.append((S_OK, [
                clip(run.get("worker") or "-", 14),
                clip(run.get("model") or "default", 18),
                clip(brief, 40),
                clip(stage, 18),
                seconds(run.get("elapsed_s")),
                str(steps) if steps else "-",
                human(tokens) if tokens else "-",
            ]))
        lines += table(["worker", "model", "brief", "stage", "took", "steps", "tokens"],
                       rows, aligns="llllrrr", width=width)

    recent = usage.get("recent") or []
    if recent:
        lines += ["", section("recent", width)]
        rows = []
        for run in recent[:6]:
            ok = (run.get("acceptance") or "").startswith("PASS")
            rows.append((("" if ok else S_BAD), [
                when(run.get("timestamp")),
                branch_short(run.get("branch")),
                (run.get("model") or "-"),
                "PASS" if ok else "FAIL",
                human(run.get("total_tokens")),
                seconds(run.get("duration_s")),
            ]))
        lines += table(["when", "branch", "worker:model", "accept", "tokens", "took"],
                       rows, aligns="lllrrr", width=width)
    return lines


def view_workers(doc, state=None, width=100):
    """The worker list, the selected worker in full, and what can be done to it."""
    cfg = doc.get("config") or {}
    workers = doc.get("workers") or []
    scope, usage = usage_scope(doc, state)
    groups = usage.get("groups") or []
    stats = worker_stats(groups)
    recent = usage.get("recent") or []

    state = state or {}
    hits = state.setdefault("hits", []) if state is not None else []
    index = state.get("worker", 0)
    index = max(0, min(index, len(workers) - 1)) if workers else 0

    lines = [""]
    if not cfg.get("valid"):
        lines += [S_WARN + "  the config is not readable yet; "
                           "worker edits need it (handoff init writes one)", ""]
    lines += [section("workers", width), scope_hint(doc, scope, "stats")]
    rows = []
    for i, worker in enumerate(workers):
        stat = stats.get(worker.get("name")) or {}
        name = (glyphs()["tri"] if i == index else " ") + " " + worker.get("name", "?")
        name += " *" if worker.get("default") else ""
        cells = [
            name,
            worker_state(worker),
            worker.get("provider") or "-",
            model_cell(worker),
            str(stat.get("runs", 0)) if stat else "-",
            f"{stat.get('pass_rate', 0)}%" if stat else "-",
            money(stat.get("cost"), stat.get("cost_known")) if stat else "-",
        ]
        mark = "" if worker_state(worker) == "ready" else S_DIM
        rows.append((mark, cells))
    start = len(lines)
    lines += table(["worker", "state", "provider", "model", "runs", "pass", "cost"],
                   rows, aligns="llllrrr", width=width)
    # A row is a thing a click can pick: the table is a header, a rule, then
    # one line per row, so each row's line is where it is drawn.
    for i in range(len(workers)):
        hits.append({"line": start + 2 + i, "kind": "worker", "value": i})
    if state is not None and workers:
        state["selected_line"] = start + 2 + index

    if not workers:
        return lines + ["", S_DIM + "  no adapter files found; they live in share/workers/."]

    pick = state.get("worker_pick") or {}
    if pick.get("items"):
        # The chooser, drawn under the list: the default worker and a worker's
        # model are both picks from what the machine already offers, so neither
        # asks for an id typed out from memory.
        title = ("choose the default worker" if pick.get("kind") == "default"
                 else f"choose a model for {pick.get('worker') or '?'}")
        here = max(0, min(pick.get("index") or 0, len(pick["items"]) - 1))
        lines += ["", section(title, width)]
        for i, item in enumerate(pick["items"]):
            mark = glyphs()["tri"] if i == here else " "
            lines.append(f"     {mark} {clip(item, width - 8)}")
        lines.append(S_DIM + ("    ↑/↓ moves · enter makes it the default · "
                              "esc cancels" if pick.get("kind") == "default"
                              else "    ↑/↓ moves · enter sets it · "
                                   "t types an id · esc cancels"))
        return lines

    worker = workers[index]
    name = worker.get("name", "?")
    stat = stats.get(name) or {}
    lines += ["", section(name, width)]
    pairs = [
        ("command", worker.get("command") or "-"),
        ("on PATH", "yes" if worker.get("installed") else "no — install the CLI"),
        ("adapter", "ready" if worker.get("ready", True) else "still a template, will not run"),
        ("provider", worker.get("provider") or "(the adapter's own answer)"),
        ("default model", worker.get("default_model") or "(the adapter's own)"),
        ("models", ", ".join(worker.get("models") or []) or "(no list configured)"),
        ("resumes", worker.get("resume") or "no resume flag"),
        ("in config", "yes" if worker.get("configured") else "no — press a to add it"),
        ("enabled", "yes" if worker.get("enabled", True) else "no — a run refuses it"),
        ("default", "yes" if worker.get("default") else "no"),
    ]
    if stat:
        pairs += [
            ("usage", f"{stat['runs']} run(s) {glyphs()['dot']} {stat['pass_rate']}% passed "
                      f"{glyphs()['dot']} cost {money(stat.get('cost'), stat.get('cost_known'))}"),
            ("models used", ", ".join(sorted({(g.get('model') or '').partition(':')[2]
                                         for g in groups
                                         if (g.get('model') or '').startswith(name + ':')})) or "-"),
        ]
    else:
        pairs += [("usage", "no runs yet")]
    mine = [r for r in recent if (r.get("model") or "").startswith(name + ":")][:3]
    if mine:
        pairs += [("recent", "  ".join(
            f"{branch_short(r.get('branch'), 18)} {'PASS' if (r.get('acceptance') or '').startswith('PASS') else 'FAIL'}"
            for r in mine))]
    lines += facts(pairs, width)
    lines += worker_quota(name, quota_of(doc, state), width)
    lines += ["", S_DIM + "    credentials stay in the worker's own CLI; "
                          "handoff never stores them"]
    lines += [S_DIM + "    d pick the default worker · e enable/disable · "
                      "m pick a model (t types one) · M next configured model · "
                      "a add to config · x remove"]
    return lines


def view_history(doc, state=None, width=100):
    state = state or {}
    review = state.get("review") or {}
    stage = review.get("stage") or "browse"
    g = glyphs()

    if stage == "running":
        return (["", section("reviewing", width),
                 f"    handoff review {clip(review.get('branch') or '', width - 24)}",
                 ""] + run_log_lines(review.get("run") or {}, state))

    if stage == "confirm":
        branch = review.get("branch") or ""
        lines = ["", section("review", width),
                 f"    {clip('handoff review ' + branch, width - 8)}", "",
                 S_WARN + "    every reviewer is a real run: this spends each "
                          "worker's quota"]
        for line in review.get("dry") or []:
            lines.append(S_DIM + "    " + clip(line, width - 6))
        lines += ["", S_OK + "    y runs it",
                  "    n or esc cancels — nothing has run yet"]
        return lines

    hits = state.setdefault("hits", []) if state is not None else []
    scope, usage = usage_scope(doc, state)
    everywhere = scope == "global"
    recent = usage.get("recent") or []
    lines = ["", section("history globally" if everywhere else "history in this repo", width),
             scope_hint(doc, scope, "history"),
             S_DIM + f"    the last {len(recent)} run(s), newest first {g['dot']} "
                     "a branch is a run: the diff lives in its worktree"]
    if not recent:
        return lines + [S_DIM + "    no runs yet"]
    index = max(0, min(review.get("index") or 0, len(recent) - 1))
    rows = []
    for i, run in enumerate(recent):
        quota = (run.get("stop") or "") == "quota_limit"
        ok = (run.get("acceptance") or "").startswith("PASS")
        rows.append((S_WARN if quota else ("" if ok else S_BAD), [
            g["tri"] if i == index else " ",
            when(run.get("timestamp")),
            *([clip(os.path.basename(run.get("repo") or "") or "-", 18)] if everywhere else []),
            branch_short(run.get("branch"), 34),
            clip(run.get("model") or "-", 26),
            "QUOTA" if quota else ("PASS" if ok else "FAIL"),
            human(run.get("total_tokens")),
            seconds(run.get("duration_s")),
            money(run.get("cost"), (run.get("cost") or 0) > 0),
        ]))
    start = len(lines)
    lines += table(["", "when", *(["repo"] if everywhere else []), "branch", "worker:model",
                    "accept", "tokens", "took", "cost"], rows,
                   aligns="lll" + ("l" if everywhere else "") + "lrrrr", width=width)
    # The runs are the rows: a click on one reviews that run, as ↑/↓ would.
    for i in range(len(recent)):
        hits.append({"line": start + 2 + i, "kind": "history", "value": i})
    state["selected_line"] = start + 2 + index
    lines += ["", S_DIM + ("    ↑/↓ picks a run · v reviews runs of this repo only: g goes back"
                           if everywhere else
                           "    ↑/↓ picks a run · v sends it for review (asks first)"),
              S_DIM + "    git -C .handoff/worktrees/<branch> diff shows what a run did"]
    return lines


def view_planned(doc, state=None, width=100):
    """What the docs propose and the code does not do, read off the docs.

    Each block names the gap in one sentence, then the file that proposes it, so
    a reader can open the section rather than take the line on trust. Nothing
    built is listed here: the sections that describe built things are the other
    tabs.
    """
    lines = [
        "",
        section("not built yet", width),
        S_DIM + "    listed so the gap is visible instead of implied",
        "",
    ]

    def source(path, section_name=""):
        """The attribution line: the file, and the section when the file is long."""
        text = f"from docs/forme/{path}"
        if section_name:
            text += f" \u00a7{section_name}"
        indent = " " * 18
        if section_name and 4 + len(text) > width:
            text = f"from docs/forme/{path}"   # the file matters more than the section
        if len(indent) + len(text) > width:
            # A narrow terminal cannot hold both the indent and the whole path,
            # and a path cut in half is not a path: give up the indent instead.
            indent = " " * max(4, width - len(text))
        return S_DIM + indent + text

    ideas = [
        ("orchestrators", "codex and agy planning, briefing, reviewing and merging as well "
                          "as Claude does: the brief and tests skills in their own format "
                          "(agy converts the plugin; codex needs AGENTS.md), the plan-and-"
                          "delegate rule, the working rules Claude keeps in memory, a notice "
                          "when a run ends, then the same planning request given to each and "
                          "measured by first-try passes and merges that needed a fix.",
         "next-steps.md", "1"),
        ("hand off more", "find what Claude still does itself that a worker or a plain "
                          "command could: `handoff merge` (apply, copy tests, run them, "
                          "mark) and `handoff wait` need no model; scouting a brief's "
                          "`Where to look:`, a first-pass review, docs research and test "
                          "triage can go to cheap workers, saving time and Claude's usage.",
         "next-steps.md", "2"),
        ("recommend", "`handoff recommend [--category X] [--json]`: per category and "
                      "worker:model, pass rate first, then cost per passed sample, then "
                      "median steps and time. It reads suite results and repo sweeps, never "
                      "usage.csv, and says `not enough samples (1 of 3)` instead of guessing. "
                      "It prints the config command and writes no config.",
         "recommendations-and-suites.md", "3"),
        ("best for", "the Workers tab gains one line per worker: `best for: tests (3/3, "
                     "~$0.00/pass)` or `not enough samples yet`, read from the same "
                     "aggregation as `handoff recommend` so the tab cannot drift from the CLI.",
         "recommendations-and-suites.md", "3"),
        ("categories", "partly built: a brief's `Category:` line labels the run and routes it "
                       "(`routing.<category>`); left: `workers.<name>.categories`, the "
                       "per-worker claim a recommendation names, written only by you (or by "
                       "`handoff config` when you accept its printed command), and comparisons "
                       "kept inside one category.",
         "savingsnext.md", "3"),
        ("templates", "a brief template per category, so the kind sets the run up instead of "
                      "only labelling it: `review` with the no-edit acceptance, `tests` with the "
                      "mutant check, `ui` with the design-system file under `Read only:`.",
         "recommendations-and-suites.md", "1"),
        ("run line", "the Run plan prints one line when the brief's category has a "
                     "recommendation that is not the default worker: `recommended for tests: "
                     "vibe:deepseek-\u2026 (suite 2026-12-03)`. The run still uses the default "
                     "unless `--worker` says otherwise.",
         "recommendations-and-suites.md", "3"),
        ("verdict", "partly built: the suite table and its `n/a \u00b7 <reason>` lines exist; "
                    "left: the cross-model verdict, which needs `handoff recommend` reading suite "
                    "results and a real-quota suite run rather than a fake worker, so claude is "
                    "still the only baseline.",
         "batch5-plans.md", "Status, 2026-12-04"),
        ("registry", "a catalogue for workers: where its index lives (a URL, a bundled list, a "
                     "git repo) and how the adapter scripts it hands you are trusted. Until that "
                     "decision a worker is a file in share/workers/ plus `handoff config "
                     "add-worker`.",
         "savingsnext.md", "3"),
        ("claude hooks", "Claude Code lifecycle hooks, the PostToolUse reducer first: cut a "
                         "handoff report to verdict, warnings, diffstat and files before Claude "
                         "reads it; SessionStart would print the status digest. Parked because "
                         "every hook adds tokens to Claude's context, so it pays only if reading "
                         "a report costs more than about 2K.",
         "possibleoptimizations.md", "Claude Code hooks"),
        ("CI", "`.github/workflows/ci.yml` on push and pull request: `bash -n` over every script, "
               "`py_compile`, then `test/run.sh`. ShellCheck only after a local pass, so the first "
               "run is not a wall of pre-existing warnings.",
         "possibleoptimizations.md", "CI workflow"),
        ("test pick", "map a diff to the test files worth running, instead of the reviewer "
                      "choosing them at merge; worth building only if that manual choice starts "
                      "missing breakages.",
         "possibleoptimizations.md", "Other parked items"),
        ("model workers", "partly built: a worker is a CLI adapter in share/workers/, so only "
                          "agents run today; left: a model-worker adapter through OmniRoute's "
                          "OpenAI-compatible API, with provider/model choice, catalog and "
                          "capability discovery, usage and cost, fallback, and providers kept "
                          "apart from worker adapters so each kind is benchmarked on its own.",
         "omniroute.md", "New model workers"),
        ("recon", "one deterministic look at the repo that Claude can read instead of exploring: "
                  "git status and recent commits, modified and untracked files, layout, "
                  "languages and frameworks, the test and build commands, out as a short "
                  "context report.",
         "automation.md", "3.1 Repository Reconnaissance"),
        ("context snap", "partly built: the run history holds what each assignment did and "
                         "cost; left: a compact project and session snapshot Claude can ask "
                         "for \— past assignments, failed attempts, test results, decisions "
                         "\— instead of opening the same repository files again.",
         "automation.md", "3.5 Context and Session Management"),
        ("opencode use", "partly built: quota stops and the usage lines come from our own runs; "
                         "left: `opencode stats --days 0 --json` summed over the free models, "
                         "with an explicitly rough remaining estimate, time to exhaustion and "
                         "the 00:15 UTC reset countdown, labelled this device only.",
         "opencodeusage.md", "Estimation logic"),
        ("free tier", "partly built: any model works as a worker once its adapter file exists; "
                      "left: the four free models added as a separate experimental tier and run "
                      "on the same tasks against DeepSeek 1017 as the baseline, so a free model "
                      "is promoted on passes and not on price.",
         "opencode.md", "2. Initial Worker Architecture"),
        ("scope drift", "partly built: preflight warns about a brief with no `Read only:` line and "
                        "the run keeps its diff; left: verification that names the files a worker "
                        "changed outside the brief's `Scope:`, next to structured check results "
                        "rather than a wall of terminal output.",
         "automation.md", "3.2 Automated Verification"),
        ("new metrics", "partly built: suites and the global stats count passes, cost, time and "
                        "tokens saved; left: per-worker regression rate, false-positive rate from "
                        "`handoff review stats`, and the human intervention a run needed, so "
                        "automation is judged on quality as well as on tokens.",
         "automation.md", "7. New Benchmark Metrics"),
        ("release", "`.github/workflows/release.yml` on a version tag: check the tag, run the "
                    "suite, build the source archive and its checksums, write the notes, then "
                    "publish, and publish nothing when a check fails.",
         "githubworkflowsandtools.md", "Phase B"),
        ("nightly", "`.github/workflows/maintenance.yml` on a schedule and by hand, read-only: "
                    "nightly the suite, the install scripts and broken documentation links; "
                    "weekly dependency and CLI compatibility; monthly deprecated worker flags, "
                    "out as a repository health report.",
         "githubworkflowsandtools.md", "Phase C"),
        ("ci failures", "an agent on a failed workflow: read the job log, name the failing test "
                        "or command and the files behind it, say whether a recent change is the "
                        "likely cause, and report on the issue without editing anything.",
         "githubworkflowsandtools.md", "6.2 CI Failure"),
        ("update/remove", "`handoff update` and `handoff uninstall`, the two commands the design "
                          "names and install.sh does not cover: fetch and replace an install, "
                          "and remove what the install added, both from the core.",
         "TUI-DESIGN.md", "7 CLI integration"),
        ("bench analysis", "an agent on a new benchmark record: regressions, per-worker trends "
                           "and unusual acceptance rates, read only from stored results, never "
                           "from a fresh run and never from a sample too small to conclude.",
         "githubworkflowsandtools.md", "6.3 Benchmark"),
        ("docs upkeep", "an agent that compares the documentation with the CLI: commands "
                        "documented but gone, missing worker pages and stale README lines, out "
                        "as suggestions or a draft pull request rather than a direct commit.",
         "githubworkflowsandtools.md", "6.4 Documentation"),
        ("issue triage", "an agent on a new issue: bug or request, the components it likely "
                         "touches, near-duplicates, the reproduction it is missing and the "
                         "labels to suggest; it comments and never closes.",
         "githubworkflowsandtools.md", "6.1 Issue Triage"),
    ]

    for title, text, path, section_name in ideas:
        block = wrap_line(text, width, " " * 18)
        # The first line carries the title in place of the wrap indent.
        block[0] = "  " + title.ljust(16) + block[0][18:]
        lines += block + [source(path, section_name), ""]

    return lines


def view_run(doc, state=None, width=100):
    """The only view that acts. It shows the core's plan, then the core's output."""
    run = (state or {}).get("run") or new_run()
    stage = run["stage"]
    # A preset, a sweep or a review started here draws its own screens until
    # it is dismissed; the list comes back after.
    if ((state or {}).get("bench") or {}).get("stage", "browse") != "browse":
        return bench_flow(doc, state, width)
    if ((state or {}).get("review") or {}).get("stage", "browse") != "browse":
        return view_history(doc, state, width)
    briefs = run["briefs"]
    index = min(run["index"], len(briefs) - 1) if briefs else 0
    selected = briefs[index] if briefs else ""
    lines = []

    if stage == "select":
        lines += ["", section("run", width),
                  S_DIM + "    nothing is spent until you confirm the plan on the "
                          "next screen", ""]
        start = len(lines)
        columns, spans = run_columns(state or {}, width)
        lines += columns
        # A row is a thing a click can pick: the spans say which x on which
        # line lands on which row of which column.
        hits = state.setdefault("hits", []) if state is not None else []
        for j, span in enumerate(spans):
            for x0, x1, col, i in span:
                hits.append({"line": start + j, "kind": "run",
                             "value": [col, i], "x0": x0, "x1": x1})
        if run.get("plan_error"):
            lines += ["", S_BAD + f"    plan failed: {run['plan_error']}"]
        lines += row_detail(doc, state or {}, width)
        lines += [""] + [S_DIM + line for line in wrap_line(
            "j/k moves · h/l switches column · space folds · enter runs the row "
            "(asks before anything spends) · v validates a benchmark or reviews "
            "a run · b sweeps a brief · f types a path · r rescans", width - 2)]

    elif stage == "confirm_default":
        action = run.get("default_action") or {}
        row = action.get("row") or {}
        argv = default_command(row, action.get("kind"))
        validating = action.get("kind") == "validate"
        lines += ["", section("confirm", width), f"    handoff {' '.join(argv)}", ""]
        lines += [("    this runs the fixture's own check.sh twice — the fixture "
                   "as it ships (it must fail) and with solution.patch applied "
                   "(it must pass). No worker is asked and nothing is spent."
                   if validating else
                   "    this runs one sample of a shipped fixture: a real worker, "
                   "in a throwaway repo, spending that worker's quota")]
        lines += ["", S_DIM + f"    what it is   {row.get('why') or ''}"[:110]]
        lines += ["", S_OK + "    y runs it", "    n or esc cancels — nothing has run yet"]

    elif stage == "confirm":
        lines += ["", section("confirm", width),
                  f"    handoff {selected}", "",
                  S_WARN + "    this runs the worker for real and spends its quota"]
        lines += [""] + ["    " + line for line in plan_lines(selected, run["plan"])]
        if run.get("plan_error"):
            lines += ["", S_BAD + f"    plan failed: {run['plan_error']}"]
        lines += ["", S_OK + "    y runs it", "    n or esc cancels — nothing has run yet"]

    elif stage == "running":
        elapsed = seconds(time.time() - (run.get("started") or time.time()))
        lines += ["", section("running", width),
                  f"    handoff {selected} {glyphs()['dot']} {elapsed} elapsed"]
        if run.get("abort_armed"):
            lines += [S_WARN + "    press x again to terminate the worker"]
        else:
            lines += [S_DIM + "    ↑/↓ scrolls the log · x terminates · "
                              "q quits the TUI (the run keeps going)"]
        lines += [""] + run_log_lines(run, state)

    else:  # done
        elapsed = seconds((run.get("ended") or time.time())
                          - (run.get("started") or time.time()))
        code = run.get("code")
        passed = code == 0
        lines += ["", section("finished", width),
                  (S_OK if passed else S_BAD)
                  + f"    {'PASS' if passed else 'FAIL'} {glyphs()['dot']} "
                    f"handoff {selected} exited {code} after {elapsed}", "",
                  S_DIM + "    the diff and the acceptance command are the truth, "
                          "not the worker's summary", ""]
        lines += run_log_lines(run, state)
        if run.get("log_path"):
            lines += ["", S_DIM + f"    log kept at {run['log_path']}"]
        lines += ["", S_DIM + "    enter picks another brief · r reloads status · "
                              "2 has the worker"]
    return lines


def row_text(row, width, g):
    """One row of a Run column, without the cursor."""
    kind = row.get("kind")
    if kind == "head":
        return ("- " if row.get("open") else "+ ") + row.get("label", "").upper()
    if kind == "suite" and row.get("key"):
        return ("- " if row.get("open") else "+ ") + row.get("label", "")
    if kind == "past":
        item = row.get("item") or {}
        ok = (item.get("acceptance") or "").startswith("PASS")
        return (f"{when(item.get('timestamp')):<9} {'PASS' if ok else 'FAIL'}  "
                f"{clip(item.get('model') or '-', 24):<24}  "
                f"{branch_short(item.get('branch'), max(10, width - 48))}")
    if kind == "sweep":
        item = row.get("item") or {}
        return (f"{clip(item.get('id') or '?', 30):<30}  "
                f"{item.get('passed') or 0}/{item.get('runs') or 0}  "
                f"{when(item.get('started_at'))}")
    return row.get("label") or ""


def run_column(state, col, width, room):
    """One column's lines, and the row each line draws.

    `picks[j]` is the index in run_rows of the row drawn on `lines[j]`, or
    None for the "N of M" line, which stands for no row at all.
    """
    g = glyphs()
    run = state.get("run") or {}
    rows = run_rows(state, col)
    focused = run.get("col", 0) == col
    here = max(0, min((run.get("cursor") or [0, 0])[col], len(rows) - 1))
    start = max(0, min(here - room // 2, max(0, len(rows) - room)))
    lines, picks = [], []
    for i in range(start, min(len(rows), start + room)):
        row = rows[i]
        on = focused and i == here
        item = row.get("item") or {}
        mark = (S_STRONG if on else S_HEAD if row["kind"] == "head"
                else S_BAD if row["kind"] == "past"
                and not (item.get("acceptance") or "").startswith("PASS") else "")
        text = "  " * row.get("depth", 0) + row_text(row, width - 6, g)
        lines.append(mark + "  " + (g["tri"] if on else " ") + " " + clip(text, width - 5))
        picks.append(i)
    if len(rows) > room:
        lines.append(S_DIM + f"    {here + 1} of {len(rows)}")
        picks.append(None)
    return lines, picks


def run_columns(state, width):
    """The two columns side by side, or one above the other when narrow.

    `spans[j]` is the pickable part of `lines[j]`: (x0, x1, column, row), where
    a click at x0 <= x < x1 lands on that row of that column.
    """
    room = max(8, (state.get("rows") or 20) - 8)
    if width < 100:
        left, lrows = run_column(state, 0, width, room)
        right, rrows = run_column(state, 1, width, room)
        lines = left + [""] + right
        spans = []
        for row in lrows:
            spans.append([(0, 10 ** 6, 0, row)] if row is not None else [])
        spans.append([])  # the blank line between the two columns
        for row in rrows:
            spans.append([(0, 10 ** 6, 1, row)] if row is not None else [])
        return lines, spans
    left_w = width * 2 // 5
    left, lrows = run_column(state, 0, left_w, room)
    right, rrows = run_column(state, 1, width - left_w, room)
    focus = (state.get("run") or {}).get("col", 0)
    lines, spans = [], []
    for i in range(max(len(left), len(right))):
        l = left[i] if i < len(left) else ""
        r = right[i] if i < len(right) else ""
        mark_l = l[0] if l[:1] in MARKS else ""
        mark_r = r[0] if r[:1] in MARKS else ""
        # One style per line: the focused column's, so the cursor row stands out.
        mark = (mark_r or mark_l) if focus else (mark_l or mark_r)
        lines.append(mark + clip(plain(l), left_w - 1).ljust(left_w) + plain(r))
        span = []
        if i < len(lrows) and lrows[i] is not None:
            span.append((0, left_w, 0, lrows[i]))
        if i < len(rrows) and rrows[i] is not None:
            span.append((left_w, 10 ** 6, 1, rrows[i]))
        spans.append(span)
    return lines, spans


def row_detail(doc, state, width):
    """What the highlighted row is, and what enter would do with it."""
    g = glyphs()
    run = state.get("run") or {}
    col = run.get("col", 0)
    rows = run_rows(state, col)
    if not rows:
        return []
    row = rows[max(0, min((run.get("cursor") or [0, 0])[col], len(rows) - 1))]
    kind = row.get("kind")
    item = row.get("row") or row.get("item") or {}
    if kind == "brief":
        return ["", S_DIM + f"    enter plans handoff {row['path']} · "
                            "b sweeps it across every ready worker"]
    if kind == "suite":
        return ["", S_DIM + f"    enter picks a worker:model and runs {row['name']}: "
                            "3 samples, planned before anything spends"
                + (" · space folds it" if row.get("key") else "")]
    if kind == "bench":
        return ["", section_exact(item.get("id") or "", width)] + facts([
            ("difficulty", item.get("difficulty") or "-"),
            ("command", item.get("command") or "-"),
        ], width) + wrap_line(item.get("why") or "", width - 4) + [S_DIM + "    enter tries it once (asks first) · "
                             "v validates its own check (spends nothing)"]
    if kind == "tool":
        branch = run.get("review_branch") or review_default(doc)
        return ["", section_exact(item.get("id") or "", width)] + facts([
            ("command", item.get("command") or "-"),
            ("branch", branch or "none: no run in usage.csv has one"),
        ], width) + wrap_line(item.get("why") or "", width - 4) + [S_DIM + "    enter reviews that branch (asks first) · "
                             "pick another under previous runs"]
    if kind == "past":
        ok = (item.get("acceptance") or "").startswith("PASS")
        return ["", section_exact(item.get("branch") or "-", width)] + facts([
            ("when", f"{when(item.get('timestamp'))} {g['dot']} "
                     f"{item.get('timestamp') or '-'}"),
            ("worker", item.get("model") or "-"),
            ("result", ("PASS" if ok else "FAIL") + f" {g['dot']} "
                       f"{item.get('acceptance') or '-'}"),
            ("took", f"{seconds(item.get('duration_s'))} {g['dot']} "
                     f"{human(item.get('total_tokens'))} tokens {g['dot']} "
                     f"{item.get('files_changed') or 0} file(s) {g['dot']} "
                     f"{item.get('rounds') or 1} round(s)"),
            ("cost", money(item.get("cost"), (item.get("cost") or 0) > 0)),
        ], width) + [S_DIM + "    enter or v sends it for review (asks first) · "
                             "git -C .handoff/worktrees/<branch> diff shows it"]
    if kind == "sweep":
        detail = (state.get("bench") or {}).get("doc")
        if detail is None or detail.get("id") != item.get("id"):
            return ["", S_DIM + "    reading the selected sweep…"]
        return sweep_detail(detail, width)
    return ["", S_DIM + "    enter or space folds this section"]


def review_default(doc):
    """The branch a review takes when none was picked: the newest run's."""
    recent = ((doc or {}).get("usage") or {}).get("recent") or []
    return next((r.get("branch") for r in recent if r.get("branch")), "")


def models_order(groups):
    """The MODELS table's order: the pairs that pass most, then the busiest."""
    return sorted(groups or [], key=lambda x: (-int(x.get("pass_rate") or 0),
                                               -int(x.get("runs") or 0)))


def models_rows(doc):
    """The Models tab's rows, in the order one cursor walks them.

    The categories come first, then the models in the MODELS table's own order,
    so the view can draw both tables from this list and the key loop can move
    over exactly what was drawn.
    """
    usage = (doc or {}).get("usage_global") or (doc or {}).get("usage") or {}
    picked = {pick.get("category") or "": pick.get("model") or ""
              for pick in usage.get("picks") or []}
    categories = sorted({entry.get("category") or ""
                         for entry in usage.get("categories") or []})
    rows = [{"kind": "category", "category": category, "pick": picked.get(category, "")}
            for category in categories]
    rows += [{"kind": "model", "model": group.get("model") or ""}
             for group in models_order(usage.get("groups") or [])]
    return rows


def model_history_lines(usage, model, g):
    """One line per week `model` was measured: its record as a ten-cell bar."""
    lines = []
    for week in usage.get("history") or []:
        if (week.get("model") or "") != model:
            continue
        runs = int(week.get("runs") or 0)
        passed = int(week.get("passed") or 0)
        full = round(10 * passed / runs) if runs else 0
        bar = g["full"] * full + g["empty"] * (10 - full)
        lines.append(f"    {week.get('week') or '-'}  {bar}  {passed}/{runs} passed")
    return lines


STOP_WORDS = [
    ("turn_limit", "turn limit"), ("timeout", "timeout"),
    ("quota_limit", "free quota"),
    ("failed_check", "check"), ("error", "error"), ("unknown", "unknown"),
]
STOP_PHRASES = [
    ("turn_limit", "hit the turn limit"), ("timeout", "timed out"),
    ("quota_limit", "hit the free quota"),
    ("failed_check", "failed its check"),
    ("error", "stopped with an error"),
    ("unknown", "stopped for an unknown reason"),
]


def passes_text(group):
    """The pass rate, with the 95% range in brackets when it is known."""
    low, high = group.get("pass_low"), group.get("pass_high")
    if low is not None and high is not None:
        return f"{group.get('pass_rate', 0)}% ({low}–{high})"
    return f"{group.get('pass_rate', 0)}%"


def per_pass_text(group):
    """What one passing run costs: its tokens and its seconds."""
    tokens = group.get("tokens_per_pass")
    secs = group.get("seconds_per_pass")
    if tokens is None and secs is None:
        return "no passes yet"
    parts = []
    if tokens is not None:
        parts.append(human(tokens))
    if secs is not None:
        parts.append(seconds(secs))
    return " · ".join(parts)


def why_fail_text(group, words=None):
    """The non-zero non-passed stops, most fixable first; `-` when none."""
    stops = group.get("stops") or {}
    pairs = words or STOP_WORDS
    said = [f"{int(stops.get(key) or 0)} {word}" for key, word in pairs
            if int(stops.get(key) or 0)]
    return ", ".join(said) or "-"


def merges_text(group):
    """`<clean>/<reviewed> clean`, or `not reviewed` when nothing was."""
    marks = group.get("marks") or {}
    reviewed = int(marks.get("reviewed") or 0)
    if reviewed <= 0:
        return "not reviewed"
    return f"{int(marks.get('clean') or 0)}/{reviewed} clean"


def view_models(doc, state=None, width=100):
    """Every worker:model the ledger has measured, and what the numbers point to."""
    usage = doc.get("usage_global") or doc.get("usage") or {}
    groups = usage.get("groups") or []
    g = glyphs()
    lines = ["", section("recommendations", width),
             S_DIM + f"    read from every repo's runs ({usage.get('repos') or 0} repo"
                     f"{'' if usage.get('repos') == 1 else 's'})"
                     f"{' since ' + usage['since'] if usage.get('since') else ''}"
                     f" {g['dot']} a pick needs {MIN_RUNS}+ runs of the same worker:model, "
                     "and passing means 80%+"]
    picks = recommend(groups)
    if not picks:
        lines.append(S_DIM + f"    nothing has {MIN_RUNS} runs yet: a preset in tab 4 "
                             "runs 3 samples of one worker:model")
    for label, group, why in picks:
        lines.append((S_BAD if label == "avoid" else S_OK)
                     + f"    {label:<20} {clip(group.get('model') or '?', 40):<40} {why}")

    # One cursor walks the categories and then the models, so the two tables
    # below are drawn from the same list the key loop moves over.
    rows = models_rows(doc)
    cursor = 0
    if rows:
        cursor = max(0, min(int(((state or {}).get("models") or {}).get("row") or 0),
                            len(rows) - 1))
    by_category, by_model, best_for = {}, {}, {}
    for entry in usage.get("categories") or []:
        by_category.setdefault(entry.get("category") or "", []).append(entry)
        by_model.setdefault(entry.get("model") or "", []).append(entry)
    picked = {}
    for pick in usage.get("picks") or []:
        picked[pick.get("category") or ""] = pick
        best_for.setdefault(pick.get("model") or "", []).append(pick.get("category") or "")
    routing = (doc.get("config") or {}).get("routing") or {}

    lines += ["", section("best per category", width),
              S_DIM + f"    a pick needs {MIN_RUNS}+ runs in the category · j/k move · "
                      "s routes it · x clears · PgUp/PgDn scroll"]
    cat_rows, at = [], 0
    for category in sorted(by_category):
        pick = picked.get(category) or {}
        entries = by_category[category] or []
        runs = max((int(entry.get("runs") or 0) for entry in entries), default=0)
        here = bool(rows) and cursor == at and rows[at]["kind"] == "category"
        cat_rows.append((S_STRONG if here else "", [
            g["tri"] if here else " ", category,
            pick.get("model") or "not enough runs",
            pick.get("reason") or f"{runs} of {MIN_RUNS} runs",
            routing.get(category) or "-",
        ]))
        at += 1
    cat_start = len(lines)
    lines += table(["", "category", "pick", "why", "routed"], cat_rows,
                   aligns="lllll", width=width)
    # A row is a thing a click can pick: each table is a header, a rule, then
    # one line per row, so each row's line is where it is drawn.
    hits = state.setdefault("hits", []) if state is not None else []
    for i in range(len(cat_rows)):
        hits.append({"line": cat_start + 2 + i, "kind": "models", "value": i})
    cats = len(cat_rows)

    lines += ["", section("models", width)]
    model_rows_ = []
    for group in models_order(groups):
        worker, _sep, model = (group.get("model") or "").partition(":")
        runs = int(group.get("runs") or 0)
        here = bool(rows) and cursor == at and rows[at]["kind"] == "model"
        model_rows_.append((S_STRONG if here else ("" if runs >= MIN_RUNS else S_DIM), [
            g["tri"] if here else " ",
            worker or "-", clip(model or "-", 34), str(runs),
            passes_text(group), per_pass_text(group),
            why_fail_text(group), merges_text(group),
            ", ".join(best_for.get(group.get("model") or "") or []) or "-",
        ]))
        at += 1
    model_start = len(lines)
    lines += table(["", "worker", "model", "runs", "passes", "per success",
                    "why runs fail", "merges", "best for"], model_rows_,
                   aligns="lllrrrrll", width=width)
    for i in range(len(model_rows_)):
        hits.append({"line": model_start + 2 + i, "kind": "models",
                     "value": cats + i})
    if state is not None and rows:
        state["selected_line"] = (cat_start + 2 + cursor if cursor < cats
                                  else model_start + 2 + cursor - cats)
    lines.append(S_DIM + f"    dim rows have fewer than {MIN_RUNS} runs: shown, "
                         "never recommended")
    lines.append(S_DIM + "    passes: measured rate, and in brackets where the "
                         "true rate likely is · fewer runs, wider range")
    lines.append(S_DIM + "    per success: tokens and time per passing run, "
                         "failed attempts included")
    lines.append(S_DIM + "    why runs fail: turn limit (the brief was too big for it) · "
                         "check (its work failed the acceptance test) · timeout · error")
    lines.append(S_DIM + "    merges: of the runs reviewed with handoff mark, "
                         "how many merged without fixes")

    if rows:
        row = rows[cursor]
        if row["kind"] == "category":
            category = row["category"]
            pick = picked.get(category) or {}
            lines += ["", section_exact(category, width)]
            lines += table(["model", "runs", "pass", "median tok", "took", "cost"], [
                [clip(entry.get("model") or "-", 34), str(int(entry.get("runs") or 0)),
                 f"{entry.get('pass_rate', 0)}%", human(entry.get("median_tokens")),
                 seconds(entry.get("median_s")),
                 money(entry.get("cost"), entry.get("cost_known"))]
                for entry in by_category.get(category) or []],
                aligns="lrrrrr", width=width)
            hint = (f"s routes {category} to {pick['model']} · "
                    if pick.get("model") else "")
            lines.append(S_DIM + "    " + hint + "x clears its route")
        else:
            model = row["model"]
            group = next((g for g in groups
                          if (g.get("model") or "") == model), {})
            stops = group.get("stops") or {}
            marks = group.get("marks") or {}
            runs = int(group.get("runs") or 0)
            passed = int(stops.get("passed", group.get("passed", 0)) or 0)
            low, high = group.get("pass_low"), group.get("pass_high")
            tokens = group.get("tokens_per_pass")
            secs = group.get("seconds_per_pass")
            lines += ["", section_exact(model, width)]
            if low is not None and high is not None:
                lines.append(f"    passes       {group.get('pass_rate', 0)}% of "
                             f"{runs} runs · likely between {low}% and {high}%")
            else:
                lines.append(f"    passes       {group.get('pass_rate', 0)}% of {runs} runs")
            if tokens is None and secs is None:
                lines.append("    a success    none yet")
            else:
                parts = []
                if tokens is not None:
                    parts.append(f"costs {human(tokens)} tokens")
                if secs is not None:
                    parts.append(f"{seconds(secs)}")
                text = " and ".join(parts) + ", counting the runs that failed"
                lines.append(f"    a success    {text}")
            full = round(20 * passed / runs) if runs else 0
            bar = (g["full"] * full + g["empty"] * (20 - full))
            said = [f"{passed} passed"]
            said += [f"{int(stops.get(key) or 0)} {word}" for key, word in STOP_PHRASES
                     if int(stops.get(key) or 0)]
            lines.append(f"    outcomes     {bar}  " + " · ".join(said))
            reviewed = int(marks.get("reviewed") or 0)
            if reviewed > 0:
                lines.append(f"    merges       {int(marks.get('clean') or 0)} clean"
                             f" · {int(marks.get('fixed') or 0)} needed fixes"
                             f" · {int(marks.get('rejected') or 0)} rejected"
                             f" ({reviewed} reviewed)")
            else:
                lines.append("    merges       none reviewed yet: handoff mark "
                             f"{model} clean|fixed|rejected")
            lines.append(f"    best for     "
                         f"{', '.join(best_for.get(model) or []) or '-'}")
            lines.append(f"    raw          median {human(group.get('median_tokens'))}"
                         f" tokens · {human(group.get('cache_read'))} cache read"
                         f" · {seconds(group.get('median_s'))}"
                         f" · cost {money(group.get('cost'), group.get('cost_known'))}")
            lines += model_history_lines(usage, model, g)
            lines += table(["category", "runs", "pass"], [
                [clip(entry.get("category") or "-", 34),
                 str(int(entry.get("runs") or 0)), f"{entry.get('pass_rate', 0)}%"]
                for entry in by_model.get(model) or []], aligns="lrr", width=width)

    measured = {group.get("model") for group in groups}
    unmeasured = []
    for worker in doc.get("workers") or []:
        name = worker.get("name") or ""
        ids = [worker.get("default_model")] + list(worker.get("models") or [])
        for model in dict.fromkeys(m for m in ids if m):
            if f"{name}:{model}" not in measured:
                unmeasured.append(f"{name}:{model}")
    if unmeasured:
        lines += ["", section("configured, not measured yet", width)]
        lines += ["    " + line.strip() for line in
                  wrap_line(", ".join(unmeasured), width - 4, indent="")]

    # The stored sweeps measure the same pairs side by side, on one brief: the
    # newest one, or the one picked under `sweeps found` in tab 4.
    bench = (state or {}).get("bench") or {}
    detail = bench.get("doc")
    if bench.get("error"):
        lines += ["", S_BAD + "    " + clip(bench["error"], width - 6)]
    if detail:
        lines += sweep_detail(detail, width)
    elif not bench.get("list") and bench.get("at"):
        lines += ["", S_WARN + "    no sweeps yet — b on a brief in tab 4 plans one",
                  S_DIM + "    the CLI does it too: handoff benchmark "
                          "<brief> --workers a,b"]
    lines += ["", S_DIM + "    every number is the core's: usage.csv through handoff "
                          "status --json, sweeps through handoff benchmark show --json"]
    return lines


def view_setup(doc, state=None, width=100):
    """One frame of the setup screen, for --dump and for the tests.

    `state` may carry {"setup_stage": N} to render a stage other than the first;
    nothing here writes, because a dump has no cursor to confirm with.
    """
    state = state or {}
    stage = max(0, min(int(state.get("setup_stage") or 0), len(STAGES) - 1))
    form = Setup(doc or {}, handoff, lambda label: "")
    # wait: a dump has no loop to fall back into, so the model lists must be in
    # the frame being printed. The screen asks for them in the background.
    form.go(stage, wait=True)
    return form.lines(width)


RENDER = {
    "overview": view_overview,
    "workers": view_workers,
    "history": view_history,
    "run": view_run,
    "models": view_models,
    "planned": view_planned,
    "setup": view_setup,
}


def session_banner(doc, width):
    """The bar under the title: is Claude told to plan and delegate?

    The plugin's SessionStart hook says so in every session unless the machine
    turned it off, and that is easy to forget either way, so the screen says it
    on every view: (on, text), the text padded to the full width.
    """
    on = (doc or {}).get("session_hint", True)
    dot = glyphs()["dot"]
    text = (f" ● HANDOFF ON {dot} Claude plans and delegates through handoff "
            f"in every session {dot} 1 then h turns it off" if on else
            f" ○ HANDOFF OFF {dot} Claude is NOT told to delegate: it writes the "
            f"code itself {dot} 1 then h turns it on")
    return on, clip(text, width).ljust(width)


def render(doc, view, width=100, state=None):
    if state is not None:
        # Every frame starts with nothing under the pointer: a view with
        # selectable rows records them again as it draws.
        state["hits"] = []
        state["selected_line"] = None
    if doc is None:
        return ["", "  handoff status failed. Is this a git repository with handoff?"]
    body = RENDER[view](doc, state, width)
    out = []
    for line in body:
        mark = line[0] if line[:1] in MARKS else ""
        out.append(mark + clip(plain(line), width))
    return out

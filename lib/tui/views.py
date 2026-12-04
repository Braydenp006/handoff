"""the seven views, each a rendering of the core's JSON."""

import time

from .style import MARKS, S_BAD, S_DIM, S_OK, S_STRONG, S_WARN, clip, glyphs, plain
from .core import handoff, plan, plan_lines
from .fmt import branch_short, delta_money, facts, human, money, seconds, section, section_exact, table, when
from .quota import doctor_summary, quota_of, quota_section, worker_quota, worker_state, worker_stats
from .run import default_command, new_run, run_log_lines
from .bench import baseline_fact, group_rows, pair_key, sweep_argv, tab_rows
from .setup import STAGES, Setup


# Six views: what this machine reads (Execution, the settings that change
# things, lives in the setup screen beside the wizard that writes them).
VIEWS = ["Overview", "Workers", "History", "Run", "Benchmarks", "Planned"]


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
    lines += ["", S_DIM + "    esc clears this and lists the presets again · "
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
    lines += ["", S_DIM + "    esc clears this and lists the presets again · "
                          "b plans a sweep"]
    return lines


def view_benchmarks(doc, state=None, width=100):
    """The presets and the sweeps, then the selected one: pass, time, cost, ledger."""
    state = state or {}
    bench = state.get("bench") or {}
    stage = bench.get("stage") or "browse"
    items = bench.get("list") or []
    detail = bench.get("doc")
    selected = bench.get("selected") or ""
    error = bench.get("error") or ""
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

    # browse: the shipped presets first, then this repo's sweeps
    tail = []
    if stage == "done":
        tail = (bench_multi_results(multi, state, width) if multi
                else bench_results(run, state, width))
    lines = ["", section("benchmarks", width),
             S_DIM + "    one brief across workers and models, read through the "
                     "core: handoff benchmark show --json"]
    if error:
        lines += [S_BAD + "    " + clip(error, width - 6)]
    rows = tab_rows(items, bench.get("suites"))
    if not rows:
        if not bench.get("at"):
            return lines + ["", S_DIM + "    reading…"] + tail
        return lines + ["", S_WARN + "    no sweeps yet — press b to plan one",
                        S_DIM + "    the CLI does it too: handoff benchmark "
                                "<brief> --workers a,b"] + tail

    chosen = selected or ""
    here = max(0, min(bench.get("row") or 0, len(rows) - 1))
    if any(row.get("kind") == "preset" for row in rows):
        lines.append("    presets:")
        for i, row in enumerate(rows):
            if row.get("kind") != "preset":
                continue
            mark = g["tri"] if i == here else " "
            lines.append(f"     {mark} {row.get('name') or '?'} "
                         f"({row.get('count') or 0} benchmark(s))")

    sweeps = []
    for i, row in enumerate(rows):
        if row.get("kind") != "sweep":
            continue
        item = row.get("item") or {}
        focus = i == here
        sweeps.append((S_STRONG if focus else S_DIM, [
            (g["tri"] if focus else " ") + " " + clip(item.get("id") or "?", 30),
            when(item.get("started_at")),
            f"{item.get('passed') or 0}/{item.get('runs') or 0}",
            ",".join(item.get("workers") or []),
        ]))
        if len(sweeps) == 12:
            break
    if sweeps:
        lines += [""] + table(["benchmark", "when", "pass", "workers"],
                              sweeps, aligns="llrl", width=width)
    else:
        # The presets are rows whatever this repo has swept, so "nothing here
        # yet" is now a line under them, not a screen that hides them.
        lines += ["", S_WARN + "    no sweeps yet — press b to plan one",
                  S_DIM + "    the CLI does it too: handoff benchmark "
                          "<brief> --workers a,b"]
        return lines + tail

    if detail is None or detail.get("id") != chosen:
        return lines + ["", S_DIM + "    reading the selected sweep…"] + tail

    totals = detail.get("totals") or {}
    cost = totals.get("cost") or {}
    lines += ["", section_exact(clip(detail.get("id") or "", max(12, width - 12)), width)]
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
    lines += ["", S_DIM + "    enter picks a model and runs a preset (asks first) · "
                          "b plans a sweep · r reloads · q quits"]
    return lines + tail


def view_overview(doc, state=None, width=100):
    """Everything a first look needs: system, workers, usage, recent runs."""
    cfg = doc.get("config") or {}
    git = doc.get("git") or {}
    usage = doc.get("usage") or {}
    diag = doc.get("diagnostics") or {}
    workers = doc.get("workers") or []
    quota = quota_of(doc, state)
    groups = usage.get("groups") or []
    totals = usage.get("totals") or {}
    cost = usage.get("cost") or {}
    stats = worker_stats(groups)

    lines = [""]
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

    lines += ["", section("usage", width)]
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
    def runs_text(n):
        return f"{n} run" if n == 1 else f"{n} runs"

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
        lines += ["", section("running", width)]
        rows = []
        for run in running:
            stage = run.get("stage") or "?"
            rounds = int(run.get("round") or 0)
            if rounds > 0:
                stage = f"{stage} {rounds}"
            rows.append((S_OK, [
                clip(run.get("worker") or "-", 14),
                clip(run.get("model") or "default", 18),
                clip(stage, 18),
                seconds(run.get("elapsed_s")),
                branch_short(run.get("branch") or "-"),
            ]))
        lines += table(["worker", "model", "stage", "took", "branch"],
                       rows, aligns="lllrl", width=width)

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
    usage = doc.get("usage") or {}
    groups = usage.get("groups") or []
    stats = worker_stats(groups)
    recent = usage.get("recent") or []

    state = state or {}
    index = state.get("worker", 0)
    index = max(0, min(index, len(workers) - 1)) if workers else 0

    lines = [""]
    if not cfg.get("valid"):
        lines += [S_WARN + "  the config is not readable yet; "
                           "worker edits need it (handoff init writes one)", ""]
    lines.append(section("workers", width))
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
    lines += table(["worker", "state", "provider", "model", "runs", "pass", "cost"],
                   rows, aligns="llllrrr", width=width)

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

    usage = doc.get("usage") or {}
    recent = usage.get("recent") or []
    lines = ["", section("history", width),
             S_DIM + f"    the last {len(recent)} run(s), newest first {g['dot']} "
                     "a branch is a run: the diff lives in its worktree"]
    if not recent:
        return lines + [S_DIM + "    no runs yet"]
    index = max(0, min(review.get("index") or 0, len(recent) - 1))
    rows = []
    for i, run in enumerate(recent):
        ok = (run.get("acceptance") or "").startswith("PASS")
        rows.append(("" if ok else S_BAD, [
            g["tri"] if i == index else " ",
            when(run.get("timestamp")),
            branch_short(run.get("branch"), 34),
            clip(run.get("model") or "-", 26),
            "PASS" if ok else "FAIL",
            human(run.get("total_tokens")),
            seconds(run.get("duration_s")),
            money(run.get("cost"), (run.get("cost") or 0) > 0),
        ]))
    lines += table(["", "when", "branch", "worker:model", "accept", "tokens", "took",
                    "cost"], rows, aligns="llllrrrr", width=width)
    lines += ["", S_DIM + "    ↑/↓ picks a run · v sends it for review (asks first)",
              S_DIM + "    git -C .handoff/worktrees/<branch> diff shows what a run did"]
    return lines


def view_planned(doc, state=None, width=100):
    return [
        "",
        section("not built yet", width),
        S_DIM + "    listed so the gap is visible instead of implied",
        "",
        "  Marketplace     discover and add workers. Today: drop a file in",
        "                  share/workers/, then `handoff config add-worker`.",
        "  Savings         built: the overview counts the tokens delegated to",
        "                  other workers and those sent to claude, and tab 5's",
        "                  saved column estimates (~$) a side with no reported",
        "                  cost from the typed price table. Still to come: the",
        "                  running money tally. docs/savingsnext.md §2.",
        "  Recommend       pick a worker for a task by what it has measured. The",
        "                  benchmark data exists (tab 5); nothing reads it back into",
        "                  default_worker yet, and one sweep is not evidence.",
        "",
        "  Quotas are built: see the quota section of tab 1 (and tab 2 for the",
        "  selected worker). It shows only what a CLI actually reports. vibe and",
        "  opencode answer with the keys their CLIs already store (Mistral billing,",
        "  OpenRouter credits), claude with its usage endpoint. agy needs the",
        "  antigravity-usage helper installed and logged in; copilot is the one",
        "  stated gap, and a typed credits.* figure covers it.",
        S_DIM + "    The layout is the design's; what is left of the content is",
        S_DIM + "    above. `handoff init` (or w, the setup screen) is the wizard, and",
        S_DIM + "    tab 5 is the benchmark view.",
    ]


def view_run(doc, state=None, width=100):
    """The only view that acts. It shows the core's plan, then the core's output."""
    run = (state or {}).get("run") or new_run()
    stage = run["stage"]
    briefs = run["briefs"]
    index = min(run["index"], len(briefs) - 1) if briefs else 0
    selected = briefs[index] if briefs else ""
    lines = []

    if stage == "select":
        lines += ["", section("run a brief", width),
                  S_DIM + "    one brief per run; nothing is spent until you confirm "
                          "the plan on the next screen"]
        lines += ["", S_DIM + "    the plan is the core's own `handoff <brief> "
                              "--dry-run --json`, never a copy", ""]
        if not briefs:
            lines += [S_WARN + "    no brief found. Put one in .handoff/ "
                               "(or press f for a path)."]
        else:
            lines.append("    briefs (newest first):")
            for i, path in enumerate(briefs):
                mark = glyphs()["tri"] if i == index else " "
                lines.append(f"     {mark} {path}")
        if run.get("plan_error"):
            lines += ["", S_BAD + f"    plan failed: {run['plan_error']}"]

        # The briefs that ship with handoff: fixtures with their own repo and
        # their own check, plus the tool briefs, which answer with findings.
        # Same core call as `handoff briefs`, so the two never disagree.
        defaults = (state or {}).get("defaults") or {}
        rows = defaults.get("rows") or []
        focused = run.get("focus") == "defaults"
        lines += ["", S_DIM + "    default briefs   shipped with this install · "
                              "J/K moves here · j/k goes back to your briefs"]
        if defaults.get("error"):
            lines.append(S_BAD + f"    handoff briefs failed: {defaults['error']}"[:100])
        elif not rows:
            lines.append(S_DIM + "    (none: this install ships no fixtures)")
        else:
            for i, row in enumerate(rows):
                mark = glyphs()["tri"] if (focused and i == defaults.get("row", 0)) else " "
                if row.get("kind") == "benchmark":
                    lines.append(f"     {mark} {row.get('id'):<28} "
                                 f"{(row.get('difficulty') or ''):<8} benchmark")
                else:
                    lines.append(f"     {mark} {row.get('id'):<28} "
                                 f"{'':<8} tool · {row.get('command')}"
                                 f"  (needs {row.get('needs')})")
        lines += ["", S_DIM + "    enter resolves the plan (a default asks first too) · "
                              "v validates a benchmark's own check · f types a path · "
                              "r rescans · 1-6 other views"]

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
    "benchmarks": view_benchmarks,
    "planned": view_planned,
    "setup": view_setup,
}


def render(doc, view, width=100, state=None):
    if doc is None:
        return ["", "  handoff status failed. Is this a git repository with handoff?"]
    body = RENDER[view](doc, state, width)
    out = []
    for line in body:
        mark = line[0] if line[:1] in MARKS else ""
        out.append(mark + clip(plain(line), width))
    return out

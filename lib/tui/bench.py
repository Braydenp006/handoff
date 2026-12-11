"""sweeps: the index, one sweep, and the plan the core would run."""

import json

from .core import brief_candidates, handoff
from .fmt import human, money


BENCH_REFRESH_S = 15


def benchmark_list():
    """The index, straight from the core: manifests only, so it stays cheap."""
    code, out, err = handoff("benchmark", "list", "--json", timeout=120)
    if code != 0 or not out.strip():
        return [], (err.strip() or f"handoff benchmark list exited {code}")
    try:
        doc = json.loads(out)
    except json.JSONDecodeError as exc:
        return [], f"benchmark list is not JSON: {exc}"
    return doc.get("benchmarks") or [], None


def benchmark_show(bench_id=""):
    """One sweep, aggregated by the core, cross-checked against usage.csv there."""
    args = ["benchmark", "show", "--json"] + ([bench_id] if bench_id else [])
    code, out, err = handoff(*args, timeout=180)
    if code != 0 or not out.strip():
        return None, (err.strip() or f"handoff benchmark show exited {code}")
    try:
        return json.loads(out), None
    except json.JSONDecodeError as exc:
        return None, f"benchmark show is not JSON: {exc}"


def bench_fetch(selected=""):
    """The sweeps and the selected one, in one load.

    One call for both, because the detail panel must never describe a
    different sweep than the highlighted row. The model listing is *not* here:
    it asks every installed CLI what it can run, which takes seconds on a
    machine with all of them, and the tab must not wait to draw. The picker
    asks for it when it opens.
    """
    items, err = benchmark_list()
    ids = [item.get("id") or "" for item in items]
    chosen = selected if selected in ids else (ids[0] if ids else "")
    doc, derr = (None, None) if not chosen else benchmark_show(chosen)
    return {"list": items, "doc": doc, "selected": chosen,
            "error": err or derr or ""}


def pair_key(pair):
    """A worker and its model in one string: what a mark remembers.

    The picker's rows fold and unfold, so a mark cannot be a row number: it has
    to survive `l`, `h` and a fresh listing of ids. `<worker>:<model>` is the
    pair itself, and an empty model means "whatever the worker is configured
    with", which is a pair of its own.
    """
    pair = pair or {}
    return f"{pair.get('worker') or ''}:{pair.get('model') or ''}"


def new_bench(initial=""):
    return {
        "list": [], "doc": None, "selected": "", "error": "", "at": 0.0,
        "thread": None, "stage": "browse", "briefs": brief_candidates(initial),
        "index": 0, "brief": "", "plan": None, "plan_error": "",
        "workers": [], "run": None,
        "preset": "all", "pairs": [], "pair_index": 0,
        "models": {}, "suite": "all", "suite_models": [],
        "suite_dry": None, "suite_error": "", "marks": [], "multi": [],
        "free_only": False, "jobs": 3, "repeat": 3, "difficulty": "",
    }


def sweep_workers(doc):
    """Who a sweep would use: installed, ready and enabled — a fact, not a guess.

    `--models` is left unset on purpose, so each worker sweeps the model it is
    configured with (tab 2 sets it). The plan screen shows the resolved list
    before anything spends.
    """
    names = []
    for worker in (doc or {}).get("workers") or []:
        if not worker.get("installed") or not worker.get("ready", True):
            continue
        if not worker.get("enabled", True):
            continue
        name = worker.get("name") or ""
        if name:
            names.append(name)
    return names


def models_doc(timeout=120):
    """`handoff models --json`: which workers and ids a picker can offer."""
    code, out, err = handoff("models", "--json", timeout=timeout)
    if code != 0 or not out.strip():
        return {}, (err.strip() or f"handoff models exited {code}")
    try:
        return json.loads(out), None
    except json.JSONDecodeError as exc:
        return {}, f"models is not JSON: {exc}"


def pinned_rows(status_doc, models_doc):
    """The presets a machine keeps to hand, one row each, above the workers.

    They come from `share/model-presets.json` — or from `models.presets` in the
    config, which replaces it — so the list is edited by hand in one place and
    the tab never guesses at one. A pinned row is an ordinary pair otherwise:
    it marks, plans and runs exactly like a worker row.
    """
    providers = {}
    for worker in (status_doc or {}).get("workers") or []:
        providers[worker.get("name") or ""] = worker.get("provider") or "-"
    rows = []
    for preset in (models_doc or {}).get("presets") or []:
        worker = (preset or {}).get("worker") or ""
        model = (preset or {}).get("model") or ""
        if not worker:
            continue
        label = (preset or {}).get("label") or f"{worker}:{model or 'default'}"
        rows.append({"label": f"{label} · {worker}:{model or 'default'}",
                     "worker": worker, "model": model,
                     "provider": providers.get(worker, "-"), "pinned": True})
    return rows


def model_rows(status_doc, models_doc, enabled_names, free_only=False):
    """One row per enabled worker and model: its own first, then what it lists.

    The rows come from the status object, which is fast and always current; the
    model listing only *adds* ids, so a slow or absent listing still leaves a
    picker with every worker and the model it is configured with. claude is
    skipped on purpose: it has no listing command, so its ids are not knowable
    from here and a picker full of guesses is worse than none.
    """
    names = set(enabled_names or [])
    listed = {}
    for worker in (models_doc or {}).get("workers") or []:
        listed[worker.get("name") or ""] = (worker.get("models") or [])
    rows = pinned_rows(status_doc, models_doc)
    for worker in (status_doc or {}).get("workers") or []:
        name = worker.get("name") or ""
        if not name or name not in names or name == "claude":
            continue
        if not worker.get("installed") or not worker.get("ready", True):
            continue
        provider = worker.get("provider") or "-"
        # `status` carries the configured model as `default_model`; `model`
        # is what the older shape called it. Reading the wrong one showed
        # `agy:default` for a worker configured with a real id.
        default = worker.get("default_model") or worker.get("model") or ""
        rows.append({"label": f"{name}:{default or 'default'}", "worker": name,
                     "model": default, "provider": provider})
        for entry in listed.get(name) or []:
            model = (entry or {}).get("id") or ""
            if not model or model == default:
                continue
            # `f` hides a catalogue of paid ids without ever hiding the model a
            # worker is configured with: the flag is about browsing, not running.
            if free_only and not (entry or {}).get("free"):
                continue
            rows.append({"label": f"{name}:{model}", "worker": name,
                         "model": model, "provider": provider})
    return rows


def group_rows(pairs, opened=None):
    """The picker's rows: one head per run of a worker, its ids folded under it.

    A worker can list dozens of ids, and every one of them is a row, so the
    head is what keeps a worker reachable when another one has fifty models
    below it. `opened` names the workers whose ids are shown; a worker is
    folded by default. Nothing is dropped: the head carries how many ids are
    under it either way.
    """
    groups = []
    for pair in pairs or []:
        worker = (pair or {}).get("worker") or ""
        if groups and groups[-1][0] == worker:
            groups[-1][1].append(pair)
        else:
            groups.append((worker, [pair]))
    rows = []
    for worker, run in groups:
        is_open = worker in (opened or [])
        rows.append({"pair": run[0], "worker": worker, "head": True,
                     "more": len(run) - 1, "open": is_open})
        if is_open:
            for pair in run[1:]:
                rows.append({"pair": pair, "worker": worker, "head": False,
                             "more": 0, "open": True})
    return rows


def cycle(value, top):
    """The next value in 1..top, wrapping: one key walks the whole range."""
    return value % top + 1 if 1 <= value <= top else 1


# The order `d` walks: no filter first, then the seven difficulties. An empty
# value is not a difficulty, it is the absence of one — every fixture runs.
DIFFICULTIES = ["", "easy", "medium", "hard", "harder", "deadly", "impossible", "deadliest", "opus-killer"]


def next_difficulty(value):
    """The next difficulty, wrapping: one key walks all nine choices."""
    if value not in DIFFICULTIES:
        return ""
    return DIFFICULTIES[(DIFFICULTIES.index(value) + 1) % len(DIFFICULTIES)]


def suite_argv(suite, workers, models, jobs, missing=False, repeat=None,
               difficulty=""):
    """The command the suite confirmation shows, and the one that runs."""
    argv = ["benchmark", "--suite", suite]
    if workers:
        argv += ["--workers", ",".join(workers)]
    picked = [model for model in models or [] if model]
    if picked:
        argv += ["--models", ",".join(picked)]
    # `--missing` decides its own repeat count, so only a full suite is told.
    if repeat and not missing:
        argv += ["--repeat", str(repeat)]
    if missing:
        argv.append("--missing")
    # `--missing` filters too: the difficulty narrows which fixtures count.
    if difficulty:
        argv += ["--difficulty", difficulty]
    return argv + ["--jobs", str(jobs)]


def suite_plan(suite, workers, models, jobs, missing=False, repeat=None,
               difficulty=""):
    """The core's own dry run, kept as its output lines: a typo costs nothing."""
    code, out, err = handoff(*suite_argv(suite, workers, models, jobs,
                                        missing=missing, repeat=repeat,
                                        difficulty=difficulty),
                             "--dry-run", timeout=120)
    if code != 0:
        return None, (err.strip() or out.strip() or f"handoff exited {code}")
    return out.splitlines(), None


def sweep_argv(brief, workers):
    """The command the confirmation screen shows, and the one that runs."""
    argv = ["benchmark", brief]
    if workers:
        argv += ["--workers", ",".join(workers)]
    return argv


def sweep_plan(brief, workers):
    """The core's own plan for every combination: a typo here costs nothing."""
    code, out, err = handoff(*sweep_argv(brief, workers), "--dry-run", "--json",
                             timeout=120)
    if code != 0:
        return None, (err.strip() or out.strip() or f"handoff exited {code}")
    try:
        return json.loads(out), None
    except json.JSONDecodeError as exc:
        return None, f"plan is not JSON: {exc}"


def baseline_fact(detail, g):
    """What the savings were measured against, in one short phrase.

    The long reason lives in the `n/a because:` line: a fact cell is clipped to
    its column, and half a sentence is worse than a short one.
    """
    base = detail.get("baseline") or {}
    if base.get("cost_usd") is not None:
        text = money(base.get("cost_usd"), True) + f"/sample {g['dot']} claude"
        if (base.get("samples") or 0) > 1:
            text += f" {g['times']}{base.get('samples')}"
        return text
    if not base.get("samples"):
        return "n/a " + f"{g['dot']} no claude sample"
    return "n/a " + f"{g['dot']} claude reported no cost"


# A pick needs this many runs of the same worker:model: one lucky pass is not
# evidence, and a preset runs 3 samples, so one preset run is enough.
MIN_RUNS = 3


def recommend(groups, min_runs=MIN_RUNS):
    """What the measured runs point to, as (label, group, reason) triples.

    Read off usage.csv's groups and nothing else: a model with fewer than
    `min_runs` runs is never picked, and "passes" means 80% or more of them.
    """
    tried = [g for g in groups or [] if int(g.get("runs") or 0) >= min_runs]
    good = [g for g in tried if int(g.get("pass_rate") or 0) >= 80]
    picks = []

    def runs(g):
        return f"{g.get('pass_rate', 0)}% of {g.get('runs', 0)} runs"

    def range_note(g):
        low, high = g.get("pass_low"), g.get("pass_high")
        if low is None or high is None:
            return ""
        return f" (likely {low}–{high}%)"

    def low_rate(g):
        rate = g.get("pass_low")
        if rate is None:
            rate = g.get("pass_rate")
        return int(rate or 0)

    def high_rate(g):
        rate = g.get("pass_high")
        if rate is None:
            rate = g.get("pass_rate")
        return int(rate or 0)

    if tried:
        best = max(tried, key=lambda g: (low_rate(g), int(g.get("runs") or 0)))
        picks.append(("most reliable", best, runs(best) + range_note(best)))
    timed = [g for g in good if g.get("median_s") is not None]
    if timed:
        fast = min(timed, key=lambda g: float(g["median_s"]))
        picks.append(("fastest that passes", fast, f"{fast['median_s']:.0f}s median, {runs(fast)}"))
    counted = [g for g in good if g.get("median_tokens")]
    if counted:
        lean = min(counted, key=lambda g: int(g["median_tokens"]))
        picks.append(("fewest tokens", lean, f"{human(lean['median_tokens'])} median, {runs(lean)}"))
    priced = [g for g in good if g.get("cost_known")]
    if priced:
        cheap = min(priced, key=lambda g: float(g.get("cost") or 0) / int(g["runs"]))
        per = float(cheap.get("cost") or 0) / int(cheap["runs"])
        picks.append(("cheapest per run", cheap, f"${per:.3f}/run, {runs(cheap)}"))
    for g in tried:
        if high_rate(g) < 50:
            picks.append(("avoid", g, runs(g)))
    return picks

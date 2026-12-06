"""a worker's remaining allowance, rendered from the core's quota object."""

from .style import S_DIM, clip, glyphs
from .fmt import age_label, bar, countdown, facts, pace_cell, pace_of, pace_sentence, quota_mark, section, table, window_left, window_reset, window_used


# How often the quota object alone is fetched while a view shows it. The core's
# own ttl decides whether that costs a probe or nothing, so this is only the
# screen's patience, not a second source of truth.
QUOTA_REFRESH_S = 30


def worker_stats(groups):
    """`usage.csv` aggregates are keyed worker:model; the overview wants per worker.

    Nothing is summed that cannot be summed: medians stay in the per-model table,
    and a worker's cost is only "known" if every group behind it reported one.
    """
    out = {}
    for group in groups:
        key = group.get("model") or ""
        worker = key.partition(":")[0]
        entry = out.setdefault(worker, {"runs": 0, "passed": 0, "cost": 0.0,
                                        "cost_known": True, "groups": 0})
        entry["runs"] += int(group.get("runs") or 0)
        entry["passed"] += int(group.get("passed") or 0)
        entry["cost"] += float(group.get("cost") or 0)
        entry["cost_known"] = entry["cost_known"] and bool(group.get("cost_known"))
        entry["groups"] += 1
    for entry in out.values():
        entry["pass_rate"] = (round(100 * entry["passed"] / entry["runs"])
                              if entry["runs"] else 0)
    return out


def worker_state(worker):
    """One honest word per worker, in the order that matters to a user."""
    if not worker.get("ready", True):
        return "template"
    if not worker.get("installed"):
        return "not on PATH"
    if not worker.get("enabled", True):
        return "disabled"
    if not worker.get("configured"):
        return "unconfigured"
    return "ready"


def doctor_summary(diag):
    if not diag:
        return "not run"
    state = "OK" if not diag.get("failed") else "FAILED"
    return (f"{state}: {diag.get('passed', 0)} passed, {diag.get('failed', 0)} failed, "
            f"{diag.get('warnings', 0)} warning(s)")


def quota_of(doc, state):
    """The quota object to render.

    The TUI refreshes only this object on its own timer (it is the one thing that
    changes while you watch), so a fresher copy in the state wins over the one
    inside the status object. Both come from `handoff quota --json`.
    """
    live = (state or {}).get("quota")
    if live:
        return live
    return (doc or {}).get("quota") or {}


def quota_section(quota, width=100):
    """One row per window: the bar, the percentage used, and when it resets."""
    workers = quota.get("workers") or []
    lines = ["", section("quota", width)]
    if not workers:
        return lines + [S_DIM + "    handoff quota reported nothing"]

    bar_width = 20 if width >= 92 else (14 if width >= 76 else 8)
    # The pace column costs seven cells, so it only appears where the table can
    # hold it without dropping a column the reader needs more.
    show_pace = width >= 84

    def row(mark, cells, pace):
        # The pace sits between "resets in" and "reading": it is what those two
        # add up to, so it belongs next to them.
        return (mark, cells[:5] + [pace] + cells[5:] if show_pace else cells)

    rows = []
    for worker in workers:
        name = worker.get("name") or "?"
        windows = worker.get("windows") or []
        if not windows:
            # A gap is a fact here, not a blank: name it and move on.
            rows.append(row(S_DIM, [name, "-" * bar_width, "-", "-", "-",
                                    clip(worker.get("reason") or "no quota source",
                                         max(14, min(32, width - 56)))], "-"))
            continue
        age = age_label(worker)
        for window in windows:
            left = window_left(window)
            if left is None and window.get("unit") == "usd":
                # Money without a percentage: show what it is, never a bar.
                if window.get("used") is not None or window.get("remaining") is None:
                    amount = f"${float(window.get('used') or 0):.2f} used"
                else:
                    amount = f"${float(window['remaining']):.2f} left"
                rows.append(row(S_DIM, [name, "-" * bar_width, amount,
                                        window.get("label") or "credits",
                                        ("no reset time" if window.get("resets_at") is None
                                         else "resets"), age], "-"))
                continue
            reset = window_reset(window)
            used = window_used(window)
            rows.append(row(quota_mark(window, left), [
                name,
                bar(used, bar_width),
                "n/a" if used is None else f"{used:.0f}%",
                window.get("label") or "window",
                ("no reset time" if reset is None
                 else ("rolled over" if reset < 0 else countdown(reset))),
                age,
            ], pace_cell(window)))
    headers = ["worker", "used", "%", "window", "resets in", "reading"]
    if show_pace:
        headers.insert(5, "pace")
    lines += table(headers, rows, aligns="lllrll" + ("l" if show_pace else ""),
                   width=width)
    if show_pace:
        # Two sentences: what the number is, and what the colours mean. Colour
        # alone would be a second language for the same fact.
        lines += [S_DIM + "    pace = the used% this window is heading for at its reset, at the"
                          " rate of the reading above",
                  S_DIM + "    " + glyphs()["dot"] + " green comfortable (under 85%) "
                          + glyphs()["dot"] + " yellow tight to on time (85-105%) "
                          + glyphs()["dot"] + " red over 105%"]
    mode = quota.get("mode") or "local"
    ttl = quota.get("ttl")
    hint = ("live probes on" if mode == "live"
            else "on-disk only; `handoff config --user set quota.mode live` asks the providers")
    lines += [S_DIM + f"    {hint}" +
              (f" {glyphs()['dot']} refresh {ttl}s" if ttl else "")]
    return lines


def worker_quota(name, quota, width=100):
    """The selected worker's allowance in full, with where the number came from."""
    worker = next((w for w in (quota.get("workers") or [])
                   if w.get("name") == name), None)
    lines = ["", section(f"{name} quota", width)]
    if worker is None:
        return lines + [S_DIM + "    handoff quota has no entry for this worker"]
    windows = worker.get("windows") or []
    if not windows:
        # A gap is not a zero: there is no reading to be fresh or stale.
        lines += facts([("source", "none"),
                        ("reading", "nothing published")], width, label=9)
        return lines + [S_DIM + "    "
                        + clip(worker.get("reason") or "no quota source", width - 6)]
    lines += facts([("source", worker.get("source") or "none"),
                    ("reading", age_label(worker)
                     + (" (stale)" if worker.get("stale") else ""))],
                   width, label=9)
    for window in windows:
        left = window_left(window)
        reset = window_reset(window)
        used = window_used(window)
        part = bar(used, 20) + " "
        part += "n/a" if used is None else f"{used:.0f}% used"
        part += f" {glyphs()['dot']} {window.get('label') or 'window'}"
        if left is None and window.get("note"):
            # No percentage: the note is the only thing that explains the n/a.
            part += f" {glyphs()['dot']} {clip(window['note'], max(20, width - 40))}"
        if reset is not None:
            part += (f" {glyphs()['dot']} " +
                     ("reset passed" if reset < 0
                      else "resets in " + countdown(reset)))
        if window.get("limit") is not None and window.get("unit") == "usd":
            part += (f" {glyphs()['dot']} ${float(window.get('used') or 0):,.2f}"
                     f" of ${float(window['limit']):,.2f}")
        elif window.get("limit") is not None:
            spent = window.get("used")
            if spent is None and window.get("remaining") is not None:
                spent = float(window["limit"]) - float(window["remaining"])
            part += (f" {glyphs()['dot']} {spent:g} of {window.get('limit')} "
                     f"{window.get('unit') or ''} used" if spent is not None else
                     f" {glyphs()['dot']} limit {window.get('limit')} {window.get('unit') or ''}").rstrip()
        pace = pace_sentence(window)
        if pace:
            part += f" {glyphs()['dot']} {pace}"
        lines.append(quota_mark(window, left) + "    " + part)
        if window.get("note"):
            lines.append(S_DIM + "      " + clip(window["note"], width - 8))
        if not pace_of(window).get("available") and pace_of(window).get("reason"):
            # No projection is a fact with a reason, and the reason is the point:
            # "too early" is not the same news as "this window has no length".
            lines.append(S_DIM + "      pace: none - "
                         + clip(pace_of(window)["reason"], width - 22))
    if worker.get("reason"):
        lines += [S_DIM + "    " + clip(worker["reason"], width - 6)]
    return lines

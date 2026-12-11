#!/usr/bin/env bash
# Passes when next_fire and iter_fires follow README.md exactly: the syntax,
# the day rule, and the wall-clock rules on the days clocks change. Checks
# rejected expressions, hand-picked answers, about 2,000 random fires against a
# minute-by-minute reference in ten zones, and speed on rare and impossible
# schedules (2 seconds at most per call). Run with the fixture repo as the working directory.
set -u
set +e
output="$(timeout 200 python3 -W ignore - <<'PY' 2>&1
import random
import signal
import sys
import time
from datetime import date, datetime, timedelta, timezone
from zoneinfo import ZoneInfo

sys.path.insert(0, ".")
from errors import CronError  # noqa: E402
import schedule  # noqa: E402
from cronexpr import parse  # noqa: E402

UTC = timezone.utc
MINUTE = timedelta(minutes=1)
problems = []


def problem(text):
    if len(problems) < 25:
        problems.append(text)
    elif len(problems) == 25:
        problems.append("... more problems not shown")


# ---------------------------------------------------------------- reference
MONTHS = "JAN FEB MAR APR MAY JUN JUL AUG SEP OCT NOV DEC".split()
DAYS = "SUN MON TUE WED THU FRI SAT".split()
MACROS = {"@yearly": "0 0 1 1 *", "@annually": "0 0 1 1 *", "@monthly": "0 0 1 * *",
          "@weekly": "0 0 * * 0", "@daily": "0 0 * * *", "@midnight": "0 0 * * *",
          "@hourly": "0 * * * *"}
LIMITS = [(0, 59, None), (0, 23, None), (1, 31, None), (1, 12, MONTHS), (0, 7, DAYS)]


class Bad(Exception):
    pass


def ref_value(tok, lim):
    low, high, names = lim
    if names and tok.upper() in names:
        return names.index(tok.upper()) + (1 if names is MONTHS else 0)
    if not (tok.isascii() and tok.isdigit()):
        raise Bad(tok)
    v = int(tok)
    if not low <= v <= high:
        raise Bad(tok)
    return v


def ref_field(text, lim):
    low, high, _ = lim
    out = set()
    for el in text.split(","):
        step, has_step = 1, "/" in el
        if has_step:
            el, s = el.split("/", 1)
            if not (s.isascii() and s.isdigit()) or int(s) == 0:
                raise Bad(s)
            step = int(s)
        if el == "*":
            a, b = low, high
        elif "-" in el:
            x, y = el.split("-", 1)
            a, b = ref_value(x, lim), ref_value(y, lim)
            if a > b:
                raise Bad(el)
        elif el:
            a = ref_value(el, lim)
            b = high if has_step else a
        else:
            raise Bad("empty")
        out.update(range(a, b + 1, step))
    return out


def ref_parse(expr):
    text = expr.strip()
    if text.startswith("@"):
        if text.lower() not in MACROS:
            raise Bad(text)
        text = MACROS[text.lower()]
    parts = text.split()
    if len(parts) != 5:
        raise Bad("fields")
    sets = [ref_field(p, lim) for p, lim in zip(parts, LIMITS)]
    sets[4] = {0 if d == 7 else d for d in sets[4]}
    return {"min": sets[0], "hour": sets[1], "dom": sets[2], "mon": sets[3], "dow": sets[4],
            "dom_star": parts[2].startswith("*"), "dow_star": parts[4].startswith("*"),
            "hour_star": parts[1].startswith("*")}


def ref_day(c, d):
    if d.month not in c["mon"]:
        return False
    a = d.day in c["dom"]
    b = (d.weekday() + 1) % 7 in c["dow"]
    if not c["dom_star"] and not c["dow_star"]:
        return a or b
    return a and b


def ref_wall(c, w):
    return w.minute in c["min"] and w.hour in c["hour"] and ref_day(c, w.date())


def naive(t, zone):
    return t.astimezone(zone).replace(tzinfo=None, fold=0)


def ref_next(c, after, zone, horizon_days=3200):
    """Walk UTC minute by minute; decide each instant from the wall-clock
    times that the clock passed on reaching it. Skips whole local days and
    hours that cannot match when no offset change lies inside the skip."""
    au = after.astimezone(UTC)
    t = au.replace(second=0, microsecond=0) + MINUTE
    end = t + timedelta(days=horizon_days)
    while t < end:
        lt = t.astimezone(zone)
        w = lt.replace(tzinfo=None, fold=0)
        p = naive(t - MINUTE, zone)
        if w > p + MINUTE:
            passed, second_pass = [], False
            x = p + MINUTE
            while x <= w:
                passed.append(x)
                x += MINUTE
        else:
            passed, second_pass = [w], lt.fold == 1
        if any(ref_wall(c, x) for x in passed) and (not second_pass or c["hour_star"]):
            return t
        if len(passed) == 1:
            off = lt.utcoffset()
            jump = None
            if not ref_day(c, w.date()):
                nxt = datetime.combine(w.date() + timedelta(days=1), datetime.min.time())
                jump = min(nxt.replace(tzinfo=zone).astimezone(UTC),
                           nxt.replace(tzinfo=zone, fold=1).astimezone(UTC)) - 5 * MINUTE
            elif w.hour not in c["hour"]:
                jump = t + (60 - w.minute) * MINUTE
            if jump is not None and jump > t + MINUTE and jump.astimezone(zone).utcoffset() == off:
                t = jump
                continue
        t += MINUTE
    return None


# ---------------------------------------------------------------- helpers
def same(result, expected, zone, label):
    if expected is None:
        if result is not None:
            problem("%s: expected no fire, got %r" % (label, result))
        return False
    if result is None:
        problem("%s: expected %s, got None" % (label, show(expected, zone)))
        return False
    if not isinstance(result, datetime) or result.utcoffset() is None:
        problem("%s: expected an aware datetime, got %r" % (label, result))
        return False
    if getattr(result.tzinfo, "key", None) != zone.key:
        problem("%s: result is not in ZoneInfo(%r): %r" % (label, zone.key, result))
        return False
    if result.astimezone(UTC) != expected or result.second or result.microsecond:
        problem("%s: expected %s, got %s" % (label, show(expected, zone), show(result, zone)))
        return False
    if result.fold != expected.astimezone(zone).fold:
        problem("%s: %s should have fold=%d" % (label, show(expected, zone),
                                                 expected.astimezone(zone).fold))
        return False
    return True


def show(t, zone):
    lt = t.astimezone(zone)
    return "%s (UTC%s%s)" % (lt.strftime("%Y-%m-%d %H:%M"), lt.strftime("%z"),
                             ", second pass" if lt.fold else "")


class Slow(Exception):
    pass


def alarm(_signum, _frame):
    raise Slow()


signal.signal(signal.SIGALRM, alarm)


def call(fn, *args):
    signal.setitimer(signal.ITIMER_REAL, 2.0)
    try:
        return fn(*args), None
    except CronError as error:
        return None, error
    except Slow:
        return None, "no answer within 2 seconds"
    except Exception as error:  # noqa: BLE001
        return None, "%s: %s" % (type(error).__name__, error)
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)


# ---------------------------------------------------------------- rejected
BAD = ["", "* * * *", "* * * * * *", "60 * * * *", "* 24 * * *", "* * 0 * *",
       "* * 32 * *", "* * * 0 *", "* * * 13 *", "* * * * 8", "*/0 * * * *",
       "5-1 * * * *", "1,,2 * * * *", ",1 * * * *", "1- * * * *", "-1 * * * *",
       "* * * FOO *", "* * * * MONDAY", "@reboot", "@every", "a * * * *",
       "1/ * * * *", "/5 * * * *", "* * * DEC-JAN *", "* * * * SAT-SUN",
       "1.5 * * * *", "+1 * * * *", "١ * * * *", "* * * * 1-8"]
for expr in BAD:
    for label, fn, args in (("parse", parse, (expr,)),
                            ("next_fire", schedule.next_fire,
                             (expr, datetime(2026, 1, 1, tzinfo=UTC), "UTC"))):
        result, error = call(fn, *args)
        if not isinstance(error, CronError):
            problem("%s(%r) should raise CronError, got %r" % (label, expr, error or result))

for label, args in (("naive after", ("* * * * *", datetime(2026, 1, 1), "UTC")),
                    ("unknown zone", ("* * * * *", datetime(2026, 1, 1, tzinfo=UTC), "Mars/Base"))):
    result, error = call(schedule.next_fire, *args)
    if not isinstance(error, CronError):
        problem("%s should raise CronError, got %r" % (label, error or result))

# ---------------------------------------------------------------- hand-picked
def at(zone_name, *fields, fold=0):
    return datetime(*fields, tzinfo=ZoneInfo(zone_name), fold=fold)


HAND = [
    # expr, after, zone, expected local (y, m, d, H, M, fold) list
    ("30 2 * * *", at("America/Toronto", 2026, 3, 8, 1, 0), "America/Toronto",
     [(2026, 3, 8, 3, 0, 0), (2026, 3, 9, 2, 30, 0)]),
    ("*/15 2 * * *", at("America/Toronto", 2026, 3, 8, 1, 59), "America/Toronto",
     [(2026, 3, 8, 3, 0, 0), (2026, 3, 9, 2, 0, 0)]),
    ("0,30 2,3 * * *", at("America/Toronto", 2026, 3, 8, 1, 0), "America/Toronto",
     [(2026, 3, 8, 3, 0, 0), (2026, 3, 8, 3, 30, 0), (2026, 3, 9, 2, 0, 0)]),
    ("30 1 * * *", at("America/Toronto", 2026, 11, 1, 0, 0), "America/Toronto",
     [(2026, 11, 1, 1, 30, 0), (2026, 11, 2, 1, 30, 0)]),
    ("30 * * * *", at("America/Toronto", 2026, 11, 1, 0, 45), "America/Toronto",
     [(2026, 11, 1, 1, 30, 0), (2026, 11, 1, 1, 30, 1), (2026, 11, 1, 2, 30, 0)]),
    ("*/20 */1 * * *", at("America/Toronto", 2026, 11, 1, 1, 40, fold=1), "America/Toronto",
     [(2026, 11, 1, 2, 0, 0)]),
    ("*/20 */1 * * *", at("America/Toronto", 2026, 11, 1, 1, 40), "America/Toronto",
     [(2026, 11, 1, 1, 0, 1), (2026, 11, 1, 1, 20, 1)]),
    ("15 2 * * *", at("Australia/Lord_Howe", 2026, 10, 4, 1, 0), "Australia/Lord_Howe",
     [(2026, 10, 4, 2, 30, 0), (2026, 10, 5, 2, 15, 0)]),
    ("45 1 * * *", at("Australia/Lord_Howe", 2026, 4, 5, 0, 0), "Australia/Lord_Howe",
     [(2026, 4, 5, 1, 45, 0), (2026, 4, 6, 1, 45, 0)]),
    ("50 * * * *", at("Australia/Lord_Howe", 2026, 4, 5, 1, 0), "Australia/Lord_Howe",
     [(2026, 4, 5, 1, 50, 0), (2026, 4, 5, 1, 50, 1), (2026, 4, 5, 2, 50, 0)]),
    ("0 0 * * *", at("America/Santiago", 2026, 9, 5, 12, 0), "America/Santiago",
     [(2026, 9, 6, 1, 0, 0), (2026, 9, 7, 0, 0, 0)]),
    ("0 0 29 2 *", at("UTC", 2026, 1, 1, 0, 0), "UTC",
     [(2028, 2, 29, 0, 0, 0), (2032, 2, 29, 0, 0, 0)]),
    ("0 0 29 2 *", at("UTC", 2097, 1, 1, 0, 0), "UTC",
     [(2104, 2, 29, 0, 0, 0)]),
    ("0 12 13 * FRI", at("UTC", 2026, 2, 1, 0, 0), "UTC",
     [(2026, 2, 6, 12, 0, 0), (2026, 2, 13, 12, 0, 0), (2026, 2, 20, 12, 0, 0)]),
    ("0 12 */13 * FRI", at("UTC", 2026, 2, 1, 0, 0), "UTC",
     [(2026, 2, 27, 12, 0, 0), (2026, 3, 27, 12, 0, 0)]),
    ("0 12 13 * */7", at("UTC", 2026, 2, 1, 0, 0), "UTC",
     [(2026, 9, 13, 12, 0, 0)]),
    ("0 9 * jan-Mar sun,SAT", at("UTC", 2026, 3, 30, 0, 0), "UTC",
     [(2027, 1, 2, 9, 0, 0), (2027, 1, 3, 9, 0, 0)]),
    ("0 9 * * 5-7", at("UTC", 2026, 6, 4, 0, 0), "UTC",
     [(2026, 6, 5, 9, 0, 0), (2026, 6, 6, 9, 0, 0), (2026, 6, 7, 9, 0, 0)]),
    ("50/5 23 31 */2 *", at("UTC", 2026, 1, 31, 23, 52), "UTC",
     [(2026, 1, 31, 23, 55, 0), (2026, 3, 31, 23, 50, 0)]),
    ("  @Weekly  ", at("UTC", 2026, 6, 1, 0, 0), "UTC", [(2026, 6, 7, 0, 0, 0)]),
    ("@hourly", at("UTC", 2026, 6, 1, 0, 0, 30), "UTC", [(2026, 6, 1, 1, 0, 0)]),
    ("@annually", at("Pacific/Chatham", 2026, 1, 1, 0, 0), "Pacific/Chatham",
     [(2027, 1, 1, 0, 0, 0)]),
    ("0 0 31 4,6,9,11 *", at("UTC", 2026, 1, 1), "UTC", []),
    ("0 0 30,31 FEB *", at("UTC", 2026, 1, 1), "UTC", []),
    ("0 9 * * *", datetime(2026, 7, 1, 13, 0, 59, 999999, tzinfo=UTC), "America/Toronto",
     [(2026, 7, 2, 9, 0, 0)]),
    ("0 9 * * *", datetime(2026, 7, 1, 12, 59, 59, 999999, tzinfo=UTC), "America/Toronto",
     [(2026, 7, 1, 9, 0, 0)]),
]
for expr, after, zone_name, want in HAND:
    zone = ZoneInfo(zone_name)
    label = "%r after %s in %s" % (expr, after.isoformat(), zone_name)
    if not want:
        result, error = call(schedule.next_fire, expr, after, zone_name)
        if error is not None or result is not None:
            problem("%s: expected None, got %r" % (label, error or result))
        continue
    result, error = call(schedule.iter_fires, expr, after, zone_name, len(want))
    if error is not None:
        problem("%s: raised %s" % (label, error))
        continue
    result = list(result or [])
    if len(result) != len(want):
        problem("%s: expected %d fires, got %d" % (label, len(want), len(result)))
        continue
    for i, (got, (y, mo, d, h, mi, fold)) in enumerate(zip(result, want)):
        expected = datetime(y, mo, d, h, mi, tzinfo=zone, fold=fold).astimezone(UTC)
        if not same(got, expected, zone, "%s fire %d" % (label, i + 1)):
            break

# ---------------------------------------------------------------- random
ZONES = ["America/Toronto", "Europe/London", "Australia/Lord_Howe", "America/Santiago",
         "Pacific/Chatham", "America/St_Johns", "Asia/Kolkata", "UTC", "Europe/Dublin",
         "America/Havana"]


def transitions(zone, first=2024, last=2033):
    out = []
    t = datetime(first, 1, 1, tzinfo=UTC)
    end = datetime(last, 1, 1, tzinfo=UTC)
    prev = t.astimezone(zone).utcoffset()
    while t < end:
        nxt = t + timedelta(hours=12)
        off = nxt.astimezone(zone).utcoffset()
        if off != prev:
            lo, hi = t, nxt
            while hi - lo > MINUTE:
                mid = lo + (hi - lo) / 2
                mid = mid.replace(second=0, microsecond=0)
                if mid <= lo:
                    mid = lo + MINUTE
                if mid.astimezone(zone).utcoffset() == prev:
                    lo = mid
                else:
                    hi = mid
            out.append(hi)
            prev = off
        t = nxt
    return out


TRANS = {name: transitions(ZoneInfo(name)) for name in ZONES}


def element(rng, low, high, names):
    kind = rng.random()
    if kind < 0.25:
        return str(rng.randint(low, high))
    if kind < 0.45:
        a = rng.randint(low, high)
        b = rng.randint(a, high)
        return "%d-%d" % (a, b)
    if kind < 0.6:
        a = rng.randint(low, high)
        b = rng.randint(a, high)
        return "%d-%d/%d" % (a, b, rng.randint(1, 5))
    if kind < 0.7:
        return "%d/%d" % (rng.randint(low, high), rng.randint(1, 12))
    if kind < 0.85 and names:
        return rng.choice(names).lower() if rng.random() < 0.3 else rng.choice(names)
    return "*/%d" % rng.randint(1, max(1, (high - low) // 2))


def field(rng, low, high, names, star):
    r = rng.random()
    if r < star:
        return "*"
    if r < star + 0.1:
        return "*/%d" % rng.randint(2, max(2, (high - low) // 3))
    return ",".join(element(rng, low, high, names) for _ in range(rng.randint(1, 3)))


def random_expr(rng):
    return " ".join([
        field(rng, 0, 59, None, 0.15),
        field(rng, 0, 23, None, 0.35) if rng.random() < 0.6 else
        ",".join(str(h) for h in rng.sample([0, 1, 2, 3, 23], rng.randint(1, 2))),
        field(rng, 1, 31, None, 0.6),
        field(rng, 1, 12, MONTHS, 0.7),
        field(rng, 0, 7, DAYS, 0.6),
    ])


checked = 0
budget = time.time() + 60
for seed in range(1, 100000):
    if checked >= 1800 or time.time() > budget or len(problems) >= 25:
        break
    rng = random.Random(seed)
    expr = random_expr(rng)
    ref = ref_parse(expr)
    zone_name = rng.choice(ZONES)
    zone = ZoneInfo(zone_name)
    if TRANS[zone_name] and rng.random() < 0.75:
        base = rng.choice(TRANS[zone_name])
        if rng.random() < 0.6:
            after = base + timedelta(seconds=rng.randint(-3 * 3600, 1800))
        else:
            after = base + timedelta(seconds=rng.randint(-26 * 3600, 2 * 3600))
    else:
        after = datetime(2024, 1, 1, tzinfo=UTC) + timedelta(seconds=rng.randint(0, 9 * 365 * 86400))
    if rng.random() < 0.3:
        after = after.astimezone(ZoneInfo(rng.choice(ZONES)))
    label = "%r after %s in %s" % (expr, after.isoformat(), zone_name)
    prev = after
    for step in range(3):
        expected = ref_next(ref, prev, zone)
        result, error = call(schedule.next_fire, expr, prev, zone_name)
        checked += 1
        if error is not None:
            problem("%s: raised %s" % (label, error))
            break
        if expected is None and result is not None and \
                result.astimezone(UTC) > prev.astimezone(UTC) + timedelta(days=3199):
            break
        if not same(result, expected, zone, "%s fire %d" % (label, step + 1)):
            break
        if expected is None:
            break
        prev = result
if checked < 500 and not problems:
    problem("random cases ran too slowly: only %d checked" % checked)

# ---------------------------------------------------------------- speed
SLOW = ["0 0 29 2 *", "59 23 31 12 *", "0 0 1 1 */7", "30 2 29 2 *", "0 0 13 * *"]
start = time.time()
for i in range(300):
    if time.time() - start > 4:
        break
    expr = SLOW[i % len(SLOW)]
    after = datetime(2026 + (i * 7) % 70, 1 + i % 12, 1 + i % 28, tzinfo=ZoneInfo("America/Toronto"))
    call(schedule.next_fire, expr, after, "America/Toronto")
spent = time.time() - start
if spent > 4:
    problem("300 rare schedules took %.1fs; each should take milliseconds" % spent)
start = time.time()
for i in range(200):
    if time.time() - start > 1:
        break
    call(schedule.next_fire, "0 0 31 2,4,6,9,11 *", datetime(2026, 1, 1, tzinfo=UTC), "UTC")
spent = time.time() - start
if spent > 1:
    problem("200 schedules that never fire took %.1fs" % spent)

print("random fires checked:", checked, file=sys.stderr)
for line in problems:
    print(line)
sys.exit(1 if problems else 0)
PY
)"
status=$?
if [ "$status" -eq 0 ]; then
  echo "ok: cron schedule follows README.md"
  exit 0
fi
[ "$status" -eq 124 ] && echo "check timed out after 200 seconds"
printf '%s\n' "$output" | tail -n 40
exit 1

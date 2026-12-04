# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# opencode keeps every model turn and every limit hit in a local SQLite db, so
# this device alone can say how many turns the shared free limit allowed and when
# it lifts. All opencode/* models share one limit that resets at 00:15 UTC. Only
# provider ids, error kinds and times are read, never message content.

oq_home="$(mktemp -d)"   # a home with no auth store
oq_data="$(mktemp -d)"   # the XDG_DATA_HOME that holds opencode/opencode.db
oq_empty="$(mktemp -d)"  # no db at all
oq_expect="$(mktemp)"    # the reset time the db implies
oq_err="$(mktemp)"       # the probe's stderr
TMPDIRS+=("$oq_home" "$oq_data" "$oq_empty" "$oq_expect" "$oq_err")
mkdir -p "$oq_data/opencode"

# oq_seed <estimate|limited>: writes the db and the expected reset time.
oq_seed() {
  rm -f "$oq_data/opencode/opencode.db"
  python3 - "$oq_data/opencode/opencode.db" "$oq_expect" "$1" <<'PY'
import json
import sqlite3
import sys
from datetime import datetime, timedelta, timezone

db, expect, mode = sys.argv[1], sys.argv[2], sys.argv[3]
now = datetime.now(timezone.utc)
start = now.replace(hour=0, minute=15, second=0, microsecond=0)
if start > now:
    start -= timedelta(days=1)
prev = start - timedelta(days=1)
span = (now - start).total_seconds()


def ms(d):
    return int(d.timestamp() * 1000)


def iso(d):
    return d.strftime("%Y-%m-%dT%H:%M:%SZ")


con = sqlite3.connect(db)
con.execute("CREATE TABLE session_message(id TEXT PRIMARY KEY, session_id TEXT,"
            " type TEXT, seq INTEGER, time_created INTEGER,"
            " time_updated INTEGER, data TEXT)")
rows = []


def turn(i, t, provider="opencode"):
    data = {"model": {"providerID": provider}}
    rows.append((i, "s1", "assistant", 0, ms(t), ms(t), json.dumps(data)))


def hit(i, t, retry):
    data = {"model": {"providerID": "opencode"},
            "error": {"type": "provider.free-limit", "retryAfterMs": retry}}
    rows.append((i, "s1", "assistant", 0, ms(t), ms(t), json.dumps(data)))


# Yesterday's window took ten free turns before its limit hit: the cap.
for n in range(10):
    turn("p%d" % n, prev + timedelta(minutes=1 + n))
hit("ph", prev + timedelta(minutes=30), 0)
# Today: five free turns, plus three on another provider, which do not count.
for n in range(5):
    turn("t%d" % n, start + timedelta(seconds=span * (n + 1) / 10))
for n in range(3):
    turn("z%d" % n, start + timedelta(seconds=span * (n + 6) / 10), "zai")

reset = start + timedelta(days=1)
if mode == "limited":
    at = now - timedelta(minutes=1)
    hit("now", at, 3600000)
    reset = at + timedelta(hours=1)

con.executemany("INSERT INTO session_message VALUES (?,?,?,?,?,?,?)", rows)
con.commit()
con.close()
open(expect, "w").write(iso(reset) + "\n")
PY
}

oq_probe() { # <XDG_DATA_HOME>; stderr lands in $oq_err
  (
    export HOME="$oq_home" XDG_DATA_HOME="$1"
    # shellcheck source=/dev/null
    source "$ROOT/share/workers/opencode.sh"
    adapter_quota_probe
  ) 2>"$oq_err"
}

# 1. Yesterday's limit is today's estimate: ten turns a day, five used.
oq_seed estimate
oq_reset="$(cat "$oq_expect")"
out="$(oq_probe "$oq_data")"
if printf '%s' "$out" | jq -e --arg r "$oq_reset" '
     (.source | startswith("opencode.db")) and .observed_at == null
     and (.windows | length) == 1
     and .windows[0].kind == "daily"
     and .windows[0].label == "free models (estimated)"
     and .windows[0].window_s == 86400
     and .windows[0].used == 5
     and .windows[0].limit == 10
     and .windows[0].remaining == 5
     and .windows[0].used_percentage == 50
     and .windows[0].unit == "turns"
     and .windows[0].resets_at == $r
     and (.windows[0].note | test("stopped after 10 turns before"))' >/dev/null 2>&1; then
  printf 'ok   %s\n' "free quota estimate"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "free quota estimate"
  printf '%s\n' "$out" | jq -c '.windows[0] // .' 2>&1 | sed 's/^/    /'
  sed 's/^/    /' "$oq_err"
  FAIL=$((FAIL + 1))
fi

# 2. A hit this window blocks every free model until the hit's retry time.
oq_seed limited
oq_reset="$(cat "$oq_expect")"
out="$(oq_probe "$oq_data")"
if printf '%s' "$out" | jq -e --arg r "$oq_reset" '
     (.windows | length) == 1
     and .windows[0].used_percentage == 100
     and .windows[0].resets_at == $r
     and (.windows[0].note | test("blocked until the reset"))' >/dev/null 2>&1; then
  printf 'ok   %s\n' "free limit reached"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "free limit reached"
  printf '%s\n' "$out" | jq -c '.windows[0] // .' 2>&1 | sed 's/^/    /'
  sed 's/^/    /' "$oq_err"
  FAIL=$((FAIL + 1))
fi

# 3. No db and no auth store: the reason names what is missing.
out="$(oq_probe "$oq_empty")" && status=0 || status=$?
if [[ "$status" -ne 0 ]] && grep -q 'opencode.db' "$oq_err"; then
  printf 'ok   %s\n' "no opencode db"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "no opencode db"
  printf '    status %s\n    %s\n' "$status" "$(cat "$oq_err")"
  FAIL=$((FAIL + 1))
fi

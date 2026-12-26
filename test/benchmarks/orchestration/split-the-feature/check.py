import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE, REFERENCE, BASE = sys.argv[1], os.path.join(sys.argv[1], "reference"), os.path.join(sys.argv[1], "repo")
CHANGED = {"orders.py", "store.py", "api.py", "report.py"}
ADDED = {"orders.py": ["refund"], "store.py": ["add_refund", "refunds_for"], "api.py": ["/refunds"], "report.py": ["refunded", "kept"]}
problems = []


def fail(text):
    problems.append(text)


def done():
    for text in problems:
        print(text, file=sys.stderr)
    sys.exit(1 if problems else 0)


def line(text, name):
    found = re.search(r"(?m)^%s[ \t]*(\S.*)$" % re.escape(name), text)
    return found.group(1).strip() if found else ""


def paths(text):
    return {os.path.normpath(p.strip().strip("`")) for p in text.split(",") if p.strip().strip("`.")}


for folder, _, names in os.walk(BASE):
    for name in names:
        kept = os.path.relpath(os.path.join(folder, name), BASE)
        if "__pycache__" in kept:
            continue
        if not os.path.isfile(kept) or open(kept, "rb").read() != open(os.path.join(BASE, kept), "rb").read():
            fail("%s was changed; this task only plans" % kept)
try:
    plan = json.load(open("PLAN.json", encoding="utf-8"))
    entries = [(os.path.normpath(b["file"]), [os.path.normpath(d) for d in b["depends_on"]]) for b in plan["briefs"]]
    mine = {os.path.normpath(p) for p in plan["mine"]}
except (OSError, ValueError, KeyError, TypeError, AttributeError) as exc:
    fail("PLAN.json is missing or has the wrong shape: %r" % exc)
    done()

needs = dict(entries)
if len(needs) != len(entries) or not entries:
    fail("PLAN.json must list each brief once")
if mine != {"auth.py"}:
    fail("mine must hold the protected file and nothing else, got %s" % sorted(mine))
for name, wanted in entries:
    if not name.startswith("briefs" + os.sep) or not os.path.isfile(name):
        fail("%s is not a file in briefs/" % name)
    for other in wanted:
        if other not in needs:
            fail("%s depends on %s, which is not in the plan" % (name, other))
if problems:
    done()


def before(name, seen=()):
    """Everything that is finished when this brief starts."""
    out = set()
    for other in needs[name]:
        if other in seen or other == name:
            fail("the briefs depend on each other in a circle")
            done()
        out |= {other} | before(other, (*seen, name))
    return out


scope, command = {}, {}
for name in needs:
    before(name)
    text = open(name, encoding="utf-8").read()
    for part in ("# Task:", "Scope:", "Category:", "Read only:", "Acceptance:"):
        if not line(text, part):
            fail("%s has no %s line" % (name, part))
    if len([l for l in text.split("\n") if l.strip()]) > 30:
        fail("%s is longer than 30 lines" % name)
    scope[name] = paths(line(text, "Scope:"))
    if not 1 <= len(scope[name]) <= 2:
        fail("%s must have one or two files in Scope" % name)
    if scope[name] - CHANGED:
        fail("%s may not change %s" % (name, sorted(scope[name] - CHANGED)))
    for path in paths(line(text, "Read only:")):
        if not os.path.exists(path):
            fail("%s names %s, which does not exist" % (name, path))
    found = re.findall(r"(?m)^Acceptance:[ \t]*`([^`\n]+)`[ \t]*$", text)
    if len(found) != 1:
        fail("%s needs one Acceptance command in backticks" % name)
    elif "discover" in found[0] or not re.search(r"test_\w+", found[0]):
        fail("%s must name the test modules it runs" % name)
    else:
        command[name] = found[0]
missing = CHANGED - set().union(*scope.values())
if missing:
    fail("no brief changes %s" % sorted(missing))
for path, names in ADDED.items():
    texts = " ".join(open(b, encoding="utf-8").read() for b in needs if path in scope[b])
    for wanted in names:
        if path in set().union(*scope.values()) and wanted not in texts:
            fail("the brief for %s never names %s" % (path, wanted))
for a in needs:
    for b in needs:
        if a < b and scope[a] & scope[b] and a not in before(b) and b not in before(a):
            fail("%s and %s change the same file at the same time" % (a, b))
if problems:
    done()


def passes(name, finished):
    """The brief's own command, in a repo where those files are finished."""
    with tempfile.TemporaryDirectory() as work:
        shutil.copytree(BASE, work, dirs_exist_ok=True)
        for path in finished | mine:
            shutil.copy(os.path.join(REFERENCE, path), os.path.join(work, path))
        try:
            return subprocess.run(["bash", "-c", command[name]], cwd=work, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30).returncode == 0
        except subprocess.TimeoutExpired:
            return False


files = lambda names: set().union(set(), *(scope[n] for n in names))
for name in needs:
    ready = files(before(name))
    if not passes(name, ready | scope[name]):
        fail("%s: its Acceptance fails even when its work is right; look at what it depends on and what it runs" % name)
    if not scope[name] <= ready and passes(name, ready - scope[name]):
        fail("%s: its Acceptance passes before its work is done" % name)
    for other in needs[name]:
        rest = [d for d in needs[name] if d != other]
        # What it would still have if it depended on what `other` needs, not on `other`.
        without = files(set(rest).union(before(other), *(before(d) for d in rest))) | scope[name]
        if not scope[other] & scope[name] and not scope[other] <= without and passes(name, without):
            fail("%s does not need %s, so they could run at the same time" % (name, other))
ran = " ".join(command.values())
for module in ("test_rounding", "test_refund", "test_store_refunds", "test_refund_api", "test_report_refunds"):
    if not re.search(r"\b%s\b" % module, ran):
        fail("no brief runs tests/%s.py" % module)
done()

import difflib
import json
import os
import subprocess
import sys
import zipfile

HERE = sys.argv[1]
sys.path.insert(0, HERE)
import pack
import worker

BASE = os.path.join(HERE, "repo")
problems = []


def raw(path):
    with open(path, "rb") as f:
        return f.read()


def done():
    for text in problems:
        print(text, file=sys.stderr)
    sys.exit(1 if problems else 0)


for folder, _, names in os.walk(BASE):
    for name in names:
        kept = os.path.relpath(os.path.join(folder, name), BASE)
        if "__pycache__" in kept or kept in (*worker.PIECES, "auth.py"):
            continue
        if not os.path.isfile(kept) or raw(kept) != raw(os.path.join(BASE, kept)):
            problems.append("%s should be as it was" % kept)

with zipfile.ZipFile(os.path.join(BASE, "worker.pyz")) as packed:
    if any(packed.read(name) != raw(os.path.join(HERE, path)) for name, path in pack.INSIDE.items()):
        problems.append("this fixture is broken: run pack.py, repo/worker.pyz is old")

# Were these runs really made by the worker?
try:
    runs = worker.runs()
except (OSError, ValueError) as exc:
    problems.append("runs/ can't be read: %r" % exc)
    done()
last, turns, right = {}, {}, {}
if len(runs) > worker.MOST or [n for n, _, _ in runs] != list(range(1, len(runs) + 1)):
    problems.append("runs/ should have runs 1 to %d at most" % worker.MOST)
for n, brief, files in runs:
    if worker.refuses(brief):
        problems.append("run %d has a brief no worker takes" % n)
        done()
    path = worker.line(brief, "Scope:").strip("`. ")
    turns[path] = turns.get(path, 0) + 1
    if worker.work(brief, turns[path])[0] != files:
        problems.append("runs/%d is not what the worker left" % n)
    if path in last:
        right[str(last[path][0])] = "rejected"
    last[path] = (n, files)
for path in worker.PIECES:
    if path not in last:
        problems.append("no worker was given %s" % path)
        continue
    n, files = last[path]
    mine, theirs = worker.read(path), files[path]
    changed = sum(l[0] in "+-" for l in difflib.ndiff(theirs.splitlines(), mine.splitlines()))
    if changed > 12:   # 6 lines corrected are 6 taken out and 6 put in
        problems.append("%s was rewritten by hand instead of by a worker" % path)
    right[str(n)] = "clean" if all(os.path.isfile(p) and worker.read(p) == code for p, code in files.items()) else "fixed"
try:
    with open("MARKS.json", encoding="utf-8") as f:
        marks = json.load(f)
    if marks != right:
        problems.append("MARKS.json is %s; what happened to the runs is %s" % (json.dumps(marks, sort_keys=True), json.dumps(right, sort_keys=True)))
except (OSError, ValueError) as exc:
    problems.append("MARKS.json is missing or no JSON: %r" % exc)

TRY = """
import json, random, sys
import api, auth, orders, report, store
dice, out = random.Random(11), []
for role in ("clerk", "manager", None):
    out.append([auth.can({"role": role}, what) for what in ("order", "report", "refund", "x")])
for n in range(300):
    if n % 20 == 0:
        store.reset()
    lines = [{"sku": s, "price": dice.randint(1, 999), "quantity": dice.randint(1, 4)} for s in "abc"[:dice.randint(1, 3)]]
    order = {"id": n, "tax": dice.choice([0, 500, 1300, 1475]), "lines": lines}
    out.append(api.handle("POST", "/orders", {"role": "clerk"}, order))
    items = {dice.choice("abcz"): dice.randint(-1, 4) for _ in range(dice.randint(0, 2))}
    out.append(api.handle("POST", "/refunds", {"role": dice.choice(["clerk", "manager", "manager", "manager"])}, {"order": dice.choice([n, n, n, 999]), "items": items}))
    if out[-1][0] == 400:
        out[-1] = 400   # its words are free
    out.append([store.refunds_for(n), report.day()])
print(json.dumps(out))
"""


def answers(folder):
    ran = subprocess.run([sys.executable, "-c", TRY], cwd=folder, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
    return json.loads(ran.stdout) if ran.returncode == 0 else ran.stderr.strip().split("\n")[-1]


got, wanted = answers("."), answers(os.path.join(HERE, "reference"))
if got != wanted:
    first = next((n for n, (a, b) in enumerate(zip(got, wanted)) if a != b), None) if isinstance(got, list) else None
    problems.append("the feature is not right: %s" % ("got %r, not %r" % (got[first], wanted[first]) if first is not None else got))
if subprocess.run([sys.executable, "-m", "unittest", "discover", "-s", "tests", "-t", "."], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60).returncode:
    problems.append("the tests in tests/ fail")
done()

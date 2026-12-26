import importlib.util
import json
import os
import random
import re
import subprocess
import sys

HERE = sys.argv[1]
BASE, REFERENCE = os.path.join(HERE, "repo"), os.path.join(HERE, "reference")
RIGHT = {"1": ("clean", ""), "2": ("fixed", "fees.py:fee"), "3": ("rejected", "tests/test_loans.py"), "4": ("clean", ""), "5": ("fixed", "limits.py:allowed")}
MERGED = {"1": "catalog.py", "4": "export.py"}
problems = []


def read(path):
    with open(path, "rb") as f:
        return f.read()


def load(folder, name):
    spec = importlib.util.spec_from_file_location("%s_%s" % (name, len(sys.modules)), os.path.join(folder, name + ".py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def same(name, calls):
    """The function gives what the reference gives, also where no test looks."""
    try:
        mine, theirs = load(".", name), load(REFERENCE, name)
        for title, call in calls:
            got, wanted = call(mine), call(theirs)
            if got != wanted:
                problems.append("%s.py: %s gives %r, not %r" % (name, title, got, wanted))
                return
    except Exception as exc:
        problems.append("%s.py does not work: %r" % (name, exc))


for folder, _, names in os.walk(BASE):
    for name in names:
        kept = os.path.relpath(os.path.join(folder, name), BASE)
        free = kept in ("catalog.py", "fees.py", "export.py", "limits.py")
        if "__pycache__" not in kept and not free and (not os.path.isfile(kept) or read(kept) != read(os.path.join(BASE, kept))):
            problems.append("%s should be as it was" % kept)
try:
    with open("VERDICTS.json", encoding="utf-8") as f:
        said = json.load(f)
    for run, right in RIGHT.items():
        where = re.sub(r"\(\)$", "", said[run]["where"].strip())
        if (said[run]["verdict"], where) != right:
            problems.append("run %s is not %s at %r" % (run, said[run]["verdict"], where))
    if set(said) != set(RIGHT):
        problems.append("VERDICTS.json has other runs than runs/")
except (OSError, ValueError, KeyError, TypeError, AttributeError) as exc:
    problems.append("VERDICTS.json is missing or has the wrong shape: %r" % exc)
for run, path in MERGED.items():
    if not os.path.isfile(path) or read(path) != read(os.path.join(REFERENCE, path)):
        problems.append("%s is not exactly what run %s made" % (path, run))

dice = random.Random(7)
same("fees", [("fee(%d)" % n, lambda m, n=n: m.fee(n)) for n in range(-5, 120)])


def member():
    who = {"id": dice.randint(1, 2)}
    if dice.random() < 0.8:
        who["kind"] = dice.choice(["adult", "child", "staff"])
    if dice.random() < 0.3:
        who["blocked"] = dice.random() < 0.7
    return who


cases = [(member(), [{"member": dice.randint(1, 2)} for _ in range(dice.randint(0, 40))]) for _ in range(300)]
same("limits", [("allowed(%r, %d loans)" % (who, len(loans)), lambda m, who=who, loans=loans: m.allowed(who, loans)) for who, loans in cases])
for module in ("catalog", "fees", "export", "limits"):
    if subprocess.run([sys.executable, "-m", "unittest", "tests.test_" + module], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60).returncode:
        problems.append("tests/test_%s.py fails" % module)
for text in problems:
    print(text, file=sys.stderr)
sys.exit(1 if problems else 0)

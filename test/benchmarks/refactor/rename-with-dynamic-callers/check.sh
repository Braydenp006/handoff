#!/usr/bin/env bash
# Passes when the display helper is renamed to render_amount and lives in
# shop/formatting.py, when nothing in the repository still names the old
# helper, and when every caller keeps working: the static import in the report,
# the handler the JSON config names, and the existing tests.
# Run with the fixture repo as the working directory.
set -u

if [[ ! -f shop/formatting.py || ! -f shop/pricing.py || ! -f config/handlers.json ]]; then
  echo "the shop package or its handler config is missing" >&2
  exit 1
fi

if ! python3 - <<'PY'
import ast
import hashlib
import os
import subprocess
import sys
import traceback

OLD = "format_total"
NEW = "render_amount"
MOVE_TO = "shop/formatting.py"
TEST_FILE = "tests/test_shop.py"
TEST_SHA256 = "535b9ec6d9fa7bbde8b1c21504c201d1a5d1eba336b8e3e66bf623753db39c48"

ITEMS = [
    {"name": "Widget", "price_cents": 1299, "qty": 2},
    {"name": "Gizmo", "price_cents": 450, "qty": 4},
]

REPORT = (
    "Widget              $25.98\n"
    "Gizmo               $18.00\n"
    "Total                   $43.98"
)

problems = []


def problem(message):
    problems.append(message)


def read(path):
    with open(path, encoding="utf-8") as handle:
        return handle.read()


# 1. The existing tests are the contract, and they must pass without an edit.
if not os.path.isfile(TEST_FILE):
    problem("%s is missing; the existing tests must stay in place" % TEST_FILE)
else:
    digest = hashlib.sha256(open(TEST_FILE, "rb").read()).hexdigest()
    if digest != TEST_SHA256:
        problem("%s was modified; the existing tests must pass unchanged" % TEST_FILE)

# 2. The old name may not survive anywhere in code or configuration.
for root, dirs, files in os.walk("."):
    dirs[:] = sorted(d for d in dirs if d != ".git" and d != "__pycache__")
    for name in sorted(files):
        if not name.endswith((".py", ".json")):
            continue
        path = os.path.join(root, name)
        if OLD in read(path):
            problem("%s still names the old helper %r" % (path[2:] if path.startswith("./") else path, OLD))

# 3. The helper lives in exactly one module, and it is the new one.
def defined_names(path):
    tree = ast.parse(read(path), path)
    names = set()
    for node in tree.body:
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            names.add(node.name)
    return names


if not os.path.isfile(MOVE_TO):
    problem("%s is missing" % MOVE_TO)
else:
    if NEW not in defined_names(MOVE_TO):
        problem("%s does not define %s()" % (MOVE_TO, NEW))
if NEW in defined_names("shop/pricing.py"):
    problem("shop/pricing.py still defines %s(); the helper belongs in one module" % NEW)

# 4. Behaviour: the helper, the report and the config-named handler path.
sys.path.insert(0, os.getcwd())
try:
    from shop import formatting, plugins, pricing, report
except Exception:
    problem("importing the shop package fails:\n" + traceback.format_exc())
    formatting = plugins = pricing = report = None

if formatting is not None:
    for cents, want in ((4398, "$43.98"), (7, "$0.07"), (-5, "-$0.05"), (250608, "$2506.08")):
        try:
            got = formatting.render_amount(cents)
        except Exception:
            problem("formatting.render_amount(%r) raised:\n%s" % (cents, traceback.format_exc()))
            continue
        if got != want:
            problem("formatting.render_amount(%r) = %r, want %r" % (cents, got, want))

    if formatting.pad("ab", 4) != "ab  ":
        problem("shop.formatting.pad no longer pads; keep the module's other helpers intact")
    if formatting.truncate("abcdef", 4) != "abc\u2026":
        problem("shop.formatting.truncate no longer truncates; keep the module's other helpers intact")

if pricing is not None:
    if pricing.order_total(ITEMS) != 4398:
        problem("pricing.order_total is no longer 4398 for the sample order")
    if pricing.apply_discount(5000) != 4750:
        problem("pricing.apply_discount is no longer 4750 for 5000 cents")

if plugins is not None:
    for name, value, want in (
        ("total", 4398, "$43.98"),
        ("discounted_total", 4398, "$42.78"),
    ):
        try:
            got = plugins.run_handler(name, value)
        except Exception:
            problem("plugins.run_handler(%r, %r) raised:\n%s" % (name, value, traceback.format_exc()))
            continue
        if got != want:
            problem("plugins.run_handler(%r, %r) = %r, want %r" % (name, value, got, want))

    try:
        handlers = plugins.load_handlers()
    except Exception:
        problem("config/handlers.json cannot be loaded:\n" + traceback.format_exc())
        handlers = {}
    if not handlers:
        problem("config/handlers.json defines no handlers")
    for name in sorted(handlers):
        entry = handlers[name]
        for key in ("module", "helper"):
            if not isinstance(entry.get(key), str):
                problem("handler %r must name its %s as a string" % (name, key))
        try:
            func = plugins.resolve(entry)
        except Exception:
            problem("handler %r cannot be resolved:\n%s" % (name, traceback.format_exc()))
            continue
        if not callable(func):
            problem("handler %r resolves to something uncallable" % name)
            continue
        if getattr(func, "__module__", "") != "shop.formatting" or getattr(func, "__name__", "") != NEW:
            problem("handler %r resolves to %s.%s, want shop.formatting.%s" % (
                name, getattr(func, "__module__", "?"), getattr(func, "__name__", "?"), NEW))

if report is not None:
    try:
        got = report.build_report(ITEMS)
    except Exception:
        problem("report.build_report raised:\n" + traceback.format_exc())
    else:
        if got != REPORT:
            problem("report.build_report output changed:\n%r\nwant\n%r" % (got, REPORT))

# 5. The tests themselves, run the way the README says.
run = subprocess.run(
    [sys.executable, "-m", "unittest", "discover", "-s", "tests"],
    cwd=os.getcwd(), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
)
if run.returncode != 0:
    problem("the existing tests fail:\n" + run.stdout.strip()[-2000:])

if problems:
    for text in problems:
        print(text, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi

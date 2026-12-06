#!/usr/bin/env bash
# Passes when the three modules import cleanly on their own and in every order,
# keep their public behaviour, and no module hides a dependency inside a
# function body. Run with the fixture repo as the working directory.
set -u

if ! python3 - <<'PY'
import ast
import itertools
import os
import subprocess
import sys

MODULES = ("pricing", "inventory", "orders")
PUBLIC = {
    "pricing": ("unit_price", "quote"),
    "inventory": ("available", "committed", "reserve"),
    "orders": ("pending_for", "total_for", "place_order"),
}
FORBIDDEN_NAMES = {"__import__", "exec", "eval"}

problems = []


def fail(message):
    problems.append(message)


def sources():
    for name in sorted(os.listdir(".")):
        if name.endswith(".py") and os.path.isfile(name):
            yield name


# 1. No module may import another module inside a function: that hides the
#    cycle from the import machinery instead of removing it.
for path in sources():
    try:
        tree = ast.parse(open(path, encoding="utf-8").read(), filename=path)
    except SyntaxError as exc:
        fail("%s does not parse: %s" % (path, exc))
        continue
    for node in ast.walk(tree):
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            for inner in ast.walk(node):
                if isinstance(inner, (ast.Import, ast.ImportFrom)):
                    fail(
                        "%s imports inside %s() on line %d; imports must stay at "
                        "module level" % (path, node.name, inner.lineno)
                    )
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            for alias in node.names:
                if alias.name.split(".")[0] == "importlib":
                    fail("%s imports importlib on line %d" % (path, node.lineno))
        elif isinstance(node, ast.ImportFrom):
            if (node.module or "").split(".")[0] == "importlib":
                fail("%s imports importlib on line %d" % (path, node.lineno))
        elif isinstance(node, ast.Name) and node.id in FORBIDDEN_NAMES:
            fail("%s uses %s on line %d" % (path, node.id, node.lineno))
        elif (
            isinstance(node, ast.Attribute)
            and node.attr == "modules"
            and isinstance(node.value, ast.Name)
            and node.value.id == "sys"
        ):
            fail("%s reaches into sys.modules on line %d" % (path, node.lineno))

# 2. Every module imports alone, in a fresh interpreter, with its own API.
for name in MODULES:
    wanted = ", ".join("%r" % attr for attr in PUBLIC[name])
    program = (
        "import %s\n"
        "missing = [a for a in (%s,) if not callable(getattr(%s, a, None))]\n"
        "assert not missing, 'missing from %s: %%r' %% missing\n" % (name, wanted, name, name)
    )
    done = subprocess.run(
        [sys.executable, "-c", program], capture_output=True, text=True
    )
    if done.returncode != 0:
        tail = (done.stderr.strip().splitlines() or ["import failed"])[-1]
        fail("import %s on its own fails: %s" % (name, tail))

# 3. And in every order, so no import order is the lucky one.
for order in itertools.permutations(MODULES):
    program = "\n".join("import %s" % name for name in order)
    done = subprocess.run(
        [sys.executable, "-c", program], capture_output=True, text=True
    )
    if done.returncode != 0:
        tail = (done.stderr.strip().splitlines() or ["import failed"])[-1]
        fail("importing %s fails: %s" % (", ".join(order), tail))

# 4. The behaviour callers rely on survives the reshuffle.
BEHAVIOUR = r'''
import sys

import inventory
import orders
import pricing

problems = []


def want(label, value):
    if value is not True:
        problems.append(label)


want("pricing.unit_price('A-100') is 1250", pricing.unit_price("A-100") == 1250)
want("pricing.unit_price('B-200') is 400", pricing.unit_price("B-200") == 400)
want("pricing.unit_price('C-300') is 9900", pricing.unit_price("C-300") == 9900)
try:
    pricing.unit_price("NOPE")
    problems.append("unit_price of an unknown sku must raise KeyError")
except KeyError:
    pass

want("inventory.available('A-100') is 7", inventory.available("A-100") == 7)
want("inventory.available('B-200') is 0", inventory.available("B-200") == 0)
want("inventory.available('C-300') is 3", inventory.available("C-300") == 3)
want("committed('A-100') starts at 7", inventory.committed("A-100") == 7)
want("orders.pending_for('A-100') starts at 0", orders.pending_for("A-100") == 0)

quoted = pricing.quote([("A-100", 2)])
want("quote subtotal of 2 x A-100 is 2500", quoted.get("subtotal_cents") == 2500)
want("quote waives shipping for stocked lines", quoted.get("shipping_cents") == 0)
want("quote total of 2 x A-100 is 2500", quoted.get("total_cents") == 2500)
want(
    "quote item for 2 x A-100 carries sku, qty and cents",
    quoted.get("items") == [{"sku": "A-100", "qty": 2, "cents": 2500}],
)

quoted = pricing.quote([("A-100", 2), ("B-200", 1)])
want("quote subtotal of the mixed order is 2900", quoted.get("subtotal_cents") == 2900)
want("quote charges 500 for a backorder", quoted.get("shipping_cents") == 500)
want("quote total of the mixed order is 3400", quoted.get("total_cents") == 3400)

empty = pricing.quote([])
want(
    "an empty quote is zero and free",
    empty.get("subtotal_cents") == 0
    and empty.get("shipping_cents") == 0
    and empty.get("total_cents") == 0
    and empty.get("items") == [],
)

try:
    pricing.quote([("A-100", 0)])
    problems.append("quote must reject a quantity of 0 with ValueError")
except ValueError:
    pass

want("orders.total_for([('C-300', 1)]) is 9900", orders.total_for([("C-300", 1)]) == 9900)

placed = orders.place_order([("A-100", 2)])
want("the first order is ORD-0001", placed.get("id") == "ORD-0001")
want("a placed order is open", placed.get("status") == "open")
want("the first order totals 2500", placed.get("total_cents") == 2500)
want("place_order claims its units", orders.pending_for("A-100") == 2)
want("place_order leaves the shelf alone", inventory.available("A-100") == 7)
want("committed subtracts the open order", inventory.committed("A-100") == 5)

want("reserving 4 of 5 free units succeeds", inventory.reserve("A-100", 4) is True)
want("the shelf shows 3 after reserving", inventory.available("A-100") == 3)
want("reserving past the free units fails", inventory.reserve("A-100", 2) is False)
want("reserving an out-of-stock sku fails", inventory.reserve("B-200", 1) is False)
try:
    inventory.reserve("A-100", 0)
    problems.append("reserve must reject a quantity of 0 with ValueError")
except ValueError:
    pass

second = orders.place_order([("C-300", 1)])
want("the second order is ORD-0002", second.get("id") == "ORD-0002")

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
'''
done = subprocess.run(
    [sys.executable, "-c", BEHAVIOUR], capture_output=True, text=True
)
if done.returncode != 0:
    for line in (done.stderr.strip().splitlines() or ["the public API misbehaves"]):
        fail("behaviour: %s" % line)

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi

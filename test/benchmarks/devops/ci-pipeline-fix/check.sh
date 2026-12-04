#!/usr/bin/env bash
# Passes when ci.yml is a valid workflow with pinned Python, pip cache and a
# least-privilege trigger set. Run with the fixture repo as the working directory.
set -u
workflow=".github/workflows/ci.yml"

if [[ ! -f "$workflow" ]]; then
  echo "$workflow is missing" >&2
  exit 1
fi

if ! python3 - "$workflow" <<'PY'
import sys

text = open(sys.argv[1], encoding="utf-8").read()
problems = []

def fail(message):
    problems.append(message)

try:
    import yaml
except ImportError:
    # The suite ships PyYAML in the test environment, but keep the check
    # useful on a bare machine: assert the same strings structurally.
    for needle in (
        "pull_request", "contents: read", "cancel-in-progress: true",
        "actions/setup-python@v5", "cache: pip", "3.10", "3.12",
        "python -m pytest -q", "compileall -q src", "timeout-minutes: 10",
    ):
        if needle not in text:
            fail("workflow does not contain %r" % needle)
    if "branches:" not in text or "main" not in text:
        fail("triggers are not restricted to main")
else:
    try:
        doc = yaml.safe_load(text)
    except yaml.YAMLError as exc:
        print("ci.yml is not valid YAML: %s" % exc, file=sys.stderr)
        sys.exit(1)
    if not isinstance(doc, dict):
        print("ci.yml must be a YAML mapping", file=sys.stderr)
        sys.exit(1)

    # PyYAML implements YAML 1.1, where an unquoted `on:` key is True.
    on = doc.get("on", doc.get(True))
    if not isinstance(on, dict):
        fail("the workflow must trigger on push and pull_request, not %r" % (on,))
        on = {}
    for event in ("push", "pull_request"):
        spec = on.get(event)
        if spec is None:
            fail("missing the %s trigger" % event)
            continue
        if not isinstance(spec, dict):
            fail("%s must restrict branches to main" % event)
            continue
        branches = spec.get("branches")
        if isinstance(branches, str):
            branches = [branches]
        if not isinstance(branches, list) or "main" not in branches:
            fail("%s must restrict branches to main" % event)

    permissions = doc.get("permissions")
    if not isinstance(permissions, dict) or permissions.get("contents") != "read":
        fail("workflow permissions must be contents: read")

    concurrency = doc.get("concurrency")
    if not isinstance(concurrency, dict):
        fail("workflow concurrency must be a mapping")
    else:
        group = str(concurrency.get("group", ""))
        if "github.workflow" not in group or "github.ref" not in group:
            fail("concurrency.group must use github.workflow and github.ref")
        if concurrency.get("cancel-in-progress") is not True:
            fail("concurrency.cancel-in-progress must be true")

    jobs = doc.get("jobs")
    if not isinstance(jobs, dict):
        fail("the workflow has no jobs")
        jobs = {}
    test = jobs.get("test")
    if not isinstance(test, dict):
        fail("the test job is missing")
        test = {}
    if test.get("runs-on") != "ubuntu-latest":
        fail("test must run on ubuntu-latest")
    if test.get("timeout-minutes") != 10:
        fail("test must set timeout-minutes: 10")
    strategy = test.get("strategy") or {}
    matrix = strategy.get("matrix") or {}
    versions = matrix.get("python-version")
    if not isinstance(versions, list) or set(map(str, versions)) != {"3.10", "3.12"}:
        fail("test must use a matrix over Python '3.10' and '3.12'")
    if strategy.get("fail-fast") is not False:
        fail("the test matrix must set fail-fast: false")

    steps = test.get("steps")
    if not isinstance(steps, list):
        fail("the test job has no steps")
        steps = []
    actions = {}
    runs = []
    for step in steps:
        if not isinstance(step, dict):
            continue
        if isinstance(step.get("uses"), str):
            actions[step["uses"].split("@")[0]] = step
        if isinstance(step.get("run"), str):
            runs.append(step["run"])
    if "actions/checkout" not in actions:
        fail("test must check out the repository")
    setup = actions.get("actions/setup-python")
    if setup is None:
        fail("test must use actions/setup-python@v5")
    else:
        if not str(setup.get("uses", "")).startswith("actions/setup-python@v5"):
            fail("setup-python must be pinned to @v5")
        with_ = setup.get("with") or {}
        if str(with_.get("python-version")) != "${{ matrix.python-version }}":
            fail("setup-python must read ${{ matrix.python-version }}")
        if with_.get("cache") != "pip":
            fail("setup-python must enable the pip cache")
        if str(with_.get("cache-dependency-path")) != "requirements.txt":
            fail("the pip cache must use requirements.txt")
    joined_runs = "\n".join(runs)
    if "pip install" not in joined_runs or "requirements.txt" not in joined_runs:
        fail("test must install requirements.txt")
    if "python -m pytest -q" not in joined_runs:
        fail("test must run python -m pytest -q")

    lint = jobs.get("lint")
    if not isinstance(lint, dict):
        fail("the lint job is missing")
    else:
        if lint.get("runs-on") != "ubuntu-latest":
            fail("lint must run on ubuntu-latest")
        lint_runs = [
            step.get("run", "") for step in lint.get("steps") or []
            if isinstance(step, dict)
        ]
        if not any("python -m compileall -q src" in run for run in lint_runs):
            fail("lint must run python -m compileall -q src")

if problems:
    for problem in problems:
        print("ci.yml: " + problem, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi

hash_of() {
  python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"
}
for pair in \
  "requirements.txt:979ce722361b8537d17af4ff4909fb35a47a0521f0371756544e858759e691f7" \
  "src/calc.py:1ce18d05e35e03f1661503192dc15a00bcf5dbb943ebe8cdc69dddbfdf176953" \
  "tests/test_calc.py:b7cac983548246ea812729a8b0c3870c87edcc45bdf016c2e8283d9464881b60"; do
  file="${pair%%:*}"
  want="${pair#*:}"
  if [[ "$(hash_of "$file")" != "$want" ]]; then
    echo "$file was modified; change only the workflow" >&2
    exit 1
  fi
done

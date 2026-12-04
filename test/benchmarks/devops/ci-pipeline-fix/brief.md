# Task: repair the GitHub Actions pipeline

Category: devops

Scope: .github/workflows/ci.yml

Read only: .github/workflows/ci.yml, requirements.txt, src/calc.py, tests/test_calc.py

Do not touch: requirements.txt, src/calc.py, tests/test_calc.py.

The workflow was copied from another repository and never worked: it runs
`pytest` without installing a supported interpreter, never installs the
dependencies, and runs on every push to every branch.

Rewrite `.github/workflows/ci.yml` so that:

- it triggers on pushes and pull requests that target `main`;
- the workflow declares `permissions: contents: read`;
- a workflow-level `concurrency` group uses the workflow name and the ref, with
  `cancel-in-progress: true`;
- job `test` runs on `ubuntu-latest`, has `timeout-minutes: 10`, and a matrix
  over the quoted Python versions `"3.10"` and `"3.12"` with `fail-fast: false`;
- the test steps check out the repository, use `actions/setup-python@v5` with
  `python-version: ${{ matrix.python-version }}`, enable the pip cache with
  `cache: pip` and `cache-dependency-path: requirements.txt`, install the
  requirements and run `python -m pytest -q`;
- a second job `lint` runs on `ubuntu-latest` and runs
  `python -m compileall -q src`.

Keep the workflow valid YAML. Do not change the application or its tests.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.

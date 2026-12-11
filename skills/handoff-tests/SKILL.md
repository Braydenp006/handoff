---
name: handoff-tests
description: How to lay out and write a repo's tests so cheap worker models (through handoff or any CLI agent) can run and extend them in few steps. Use when setting up tests in a repo that takes handoffs, adding a test file for a new feature, choosing a brief's Acceptance command, or when a worker run burned its turns on the test suite.
---

# Tests that keep handoffs cheap

A worker reads every test file it opens and every line a test prints, and
then re-sends all of it on each later step. A suite that is cheap for a human
can be the most expensive thing a worker touches. Build it so that a worker
opens about 100 lines and runs one file in seconds.

## Layout

1. **One test file per feature.** No 3,000-line script. A new feature gets a
   new file, and its brief names only that file.
   - shell: `test/lib.sh` (setup and shared fixtures), `test/cases/NNN-name.sh`,
     and a `test/run.sh [file…]` that sources the lib, then every case file in
     order (or only the ones given)
   - Python: `tests/conftest.py` plus `tests/test_<feature>.py`
   - Go: `<pkg>/<feature>_test.go`, run with `go test ./<pkg> -run <Name>`
2. **Every file passes on its own,** not only as part of the full run. A file
   that reads a variable or repo another file set up must create the same
   state when it is missing (`[[ -n "${x:-}" ]] || x="$(make_x)"`). A fixture
   two files need goes in the shared helper, never in one of the two files.
   Check this by running every file alone, in parallel:
   `ls test/cases/*.sh | xargs -P6 -I{} sh -c 'test/run.sh {} >/dev/null 2>&1 || echo FAIL {}'`
3. **One command runs one file.** That command, plus a syntax check, is the
   brief's `Acceptance:`. The full suite is for CI (rule 11).

## Each test

4. **Hermetic.** Use a temp dir per case, redirect `HOME`/`XDG_*`, put fake
   CLIs on `PATH`, make no network calls and touch no real user data.
5. **Immune to the worker's environment.** Agent harnesses inject settings. A
   handoff worker runs with `GIT_CONFIG_COUNT/KEY_0/VALUE_0` pointing
   `core.hooksPath` at hooks that refuse every commit. A suite that builds
   throwaway git repos must start with
   `unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0`. Otherwise every
   case fails inside the worker, and the worker spends its turns debugging your
   harness instead of its change.
6. **Quiet on success, specific on failure.** One `ok   <name>` line per case.
   On failure, print the name, the exit code and the relevant lines indented.
   Never dump the whole log. End with one `N passed, M failed` line and a
   non-zero exit on failure. Do **not** silence it in an `Acceptance:`
   command (`>/dev/null 2>&1`): the output is already short, and on a failure
   it is all the harness's failure summary has to show you.
7. **Fast.** One file runs in seconds. Anything over about a minute tempts the
   worker to investigate instead of waiting.
8. **Asserts behaviour, not the current output.** Check exact values (JSON
   fields with `jq -e`, a printed line with `grep -qF`), the exit code, and the
   negative case (absent when empty, refused when invalid). A test that only
   re-states what the code happens to print today proves nothing.
9. **Each kind has one short pattern to copy:** a JSON contract, a CLI exit
   code, a rendered screen at a narrow width. A brief points the worker at that
   pattern instead of letting it search.

## Before a brief uses the tests

10. Run the acceptance command once on the base commit, in the worker's
    environment, and confirm it passes or fails cleanly for the right reason.
11. After merging, run only what the change can break: the batch's new test
    files, plus the existing files that cover the modules the diffs touched
    (`grep -l` the changed command or file name in the test directory, or
    `graphify query "<function>"` when `graphify-out/` exists: test files that
    reference it show up as neighbours). Leave the
    full suite to CI, which runs it on push, so nobody waits on it. Run it
    locally only when the repo has no CI or the user asks. With one
    file per feature, parallel runs never conflict in the tests.

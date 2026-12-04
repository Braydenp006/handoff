# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the setup screen: the wizard as a form ----------------------------------
# The line-based interview is still there for a pipe and for CI. This is the same
# interview for a person, so the worker list is a list and the models are the ids
# the CLI publishes. A dump renders one stage without a terminal.
setup_repo="$(new_repo)"
setup_env() {
  printf '%s\n' "XDG_CONFIG_HOME=$setup_repo/.home/config" "XDG_CACHE_HOME=$setup_repo/.home/cache" \
    "XDG_STATE_HOME=$setup_repo/.home/state" "HANDOFF_QUOTA_MODE=local" \
    "HANDOFF_MODELS_TIMEOUT=10" "PATH=$FAKE_BIN:/usr/bin:/bin"
}
setup_dump() { (cd "$setup_repo" && env $(setup_env) "$ROOT/bin/handoff-tui" --dump setup --width 96 "$@"); }
if setup_dump | grep -qF 'SETUP' &&
  setup_dump | grep -qF '1 Environment' &&
  setup_dump | grep -qF 'nothing is written until the review stage' &&
  setup_dump --stage 2 | grep -qF 'on PATH' &&
  setup_dump --stage 2 | grep -qF 'agy' &&
  setup_dump --stage 3 | grep -qF '2 model(s) from the CLI' &&
  setup_dump --stage 3 | grep -qF 'fake-high' &&
  # A CLI with no listing command gets the instructions and a box for the id.
  setup_dump --stage 3 | grep -qF 'ids [ ' &&
  setup_dump --stage 3 | grep -qF "the CLI's own default" &&
  # Execution and safety are one stage: how a run behaves and what it may touch.
  setup_dump --stage 4 | grep -qF 'default worker' &&
  setup_dump --stage 4 | grep -qF 'a run may never write' &&
  setup_dump --stage 4 | grep -qF 'resume budget (s)' &&
  setup_dump --stage 4 | grep -qF 'the worker a run uses when the brief' &&
  setup_dump --stage 5 | grep -qF 'press enter to mark this machine set up' &&
  ! setup_dump --stage 4 | grep -qF 'Safety'; then
  printf 'ok   %s\n' "the setup screen renders every stage without a terminal"
  PASS=$((PASS + 1))
else
  printf 'FAIL the setup screen renders every stage without a terminal\n'
  setup_dump --stage 3 | head -8 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A catalogue longer than the terminal scrolls: the window follows the cursor and
# says how much is left on each side, so no id is reachable only by shrinking the
# font. The line count must fit the room it is given.
scroll_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.setup import Setup
from tui.style import plain

doc = {"workers": [{"name": "opencode", "enabled": True, "installed": True,
                    "configured": True}],
       "config": {"default_worker": "opencode"}}
models = [{"id": "provider/model-%02d" % i} for i in range(24)]


def run(*args):
    if args[0] == "models":
        return 0, json.dumps({"workers": [{"source": "listed", "models": models}]}), ""
    return 0, "", ""


form = Setup(doc, run, lambda label: "")
form.go(2, wait=True)
form.index = len(form.rows) - 1          # the last id
lines = [plain(line).rstrip() for line in form.lines(92, room=14)]
print("lines=%d last=%s" % (len(lines), any("provider/model-23" in l for l in lines)))
print("\n".join(lines))
PYEOF
)"
if grep -qE 'lines=1[0-4] last=True' <<<"$scroll_out" &&
  grep -qF 'line(s) above' <<<"$scroll_out" &&
  ! grep -qF 'line(s) below' <<<"$scroll_out" &&
  grep -qE 'q quit|enter next' <<<"$scroll_out"; then
  printf 'ok   %s\n' "a long model list scrolls to the cursor"
  PASS=$((PASS + 1))
else
  printf 'FAIL a long model list scrolls to the cursor\n'
  printf '%s\n' "$scroll_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# There is no settings view any more: its read-only facts are the setup screen's
# first stage, and asking for the old view says so instead of drawing nothing.
# `|| true`: asking for the gone view exits 2, and this is the test for that, so
# the assignment itself must not stop the suite.
old_view="$(cd "$setup_repo" && env $(setup_env) "$ROOT/bin/handoff-tui" --dump settings 2>&1 || true)"
if grep -qF 'unknown view settings' <<<"$old_view" &&
  setup_dump --stage 1 | grep -qF 'currency'; then
  printf 'ok   %s\n' "the settings view is gone and its facts are in setup"
  PASS=$((PASS + 1))
else
  printf 'FAIL the settings view is gone and its facts are in setup\n'
  printf '%s\n' "$old_view" | head -3 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A CLI with no listing command is answered where the question is asked: the box
# under its instructions takes the ids, and the plan carries them — no prompt, no
# separate screen.
box_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.setup import Setup

doc = {"workers": [{"name": "claude", "enabled": True, "installed": True,
                    "configured": True, "models": [], "default_model": ""}],
       "config": {"default_worker": "claude"}}


def run(*args):
    if args[0] == "models":
        return 0, json.dumps({"workers": [{"source": "instructions",
                                           "instructions": "name an id"}]}), ""
    return 0, "", ""


form = Setup(doc, run, lambda label: "")
form.go(2, wait=True)
form.index = [i for i, r in enumerate(form.rows) if r[0] == "ids"][0]
form.key(ord("t"))
for ch in "claude-sonnet-4-5, claude-opus-4-1":
    form.key(ord(ch))
form.key(13)
print("\n".join(label for _args, label in form.planned()))
PYEOF
)"
if grep -qF 'workers.claude.models = claude-sonnet-4-5,claude-opus-4-1' <<<"$box_out" &&
  grep -qF 'workers.claude.default = claude-sonnet-4-5' <<<"$box_out"; then
  printf 'ok   %s\n' "the ids box takes the ids a CLI will not list"
  PASS=$((PASS + 1))
else
  printf 'FAIL the ids box takes the ids a CLI will not list\n'
  printf '%s\n' "$box_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Opening the Models stage must not wait for the CLIs: the listing command can
# spend its whole timeout, so the stage draws at once and fills in when the
# answers land — the difference between a form and a hang.
slow_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys, time
sys.path.insert(0, os.environ["LIB"])
from tui.setup import Setup

doc = {"workers": [{"name": "slow", "enabled": True, "installed": True,
                    "configured": True}],
       "config": {"default_worker": "slow"}}


def run(*args):
    if args[0] == "models":
        time.sleep(1.5)
        return 0, json.dumps({"workers": [{"source": "listed",
                                           "models": [{"id": "m1"}]}]}), ""
    return 0, "", ""


form = Setup(doc, run, lambda label: "")
start = time.time()
form.go(2)
first = time.time() - start
asking = any("asking the CLI" in line for line in form.lines(92))
time.sleep(2)
filled = any("1 model(s) from the CLI" in line for line in form.lines(92))
print("open=%.2f asking=%s filled=%s" % (first, asking, filled))
PYEOF
)"
if grep -qE 'open=0\.[0-4][0-9] asking=True filled=True' <<<"$slow_out"; then
  printf 'ok   %s\n' "the models stage opens before the CLIs answer"
  PASS=$((PASS + 1))
else
  printf 'FAIL the models stage opens before the CLIs answer\n'
  printf '%s\n' "$slow_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# ... and applying writes through `handoff config`, then asks `handoff init
# --finish` whether this machine is set up. Picking a model and making it the
# default is the smallest real change; the mark must follow doctor.
cat >"$setup_repo/drive-setup.py" <<'DRIVER'
import json, os, sys

sys.path.insert(0, os.environ["TUI_LIB"])
from tui import paths
paths.set_entry(os.environ["TUI_ENTRY"])
from tui.core import handoff, status
from tui.setup import Setup

doc, err = status()
if doc is None:
    print(json.dumps({"error": err}))
    raise SystemExit(1)
form = Setup(doc, handoff, lambda label: "")
form.go(2, wait=True)           # Models (wait: no loop here to catch up later)
for i, (kind, name, value) in enumerate(form.rows):
    if kind == "model" and value == "fake-low":
        form.index = i
        form.key(ord(" "))       # pick it
        form.key(ord("d"))       # and make it the default
        break
form.go(4)                      # Review (five stages: 1..5)
form.key(13)                    # apply
print(json.dumps({"setup": (form.finished or {}).get("setup"),
                  "changes": form.changes,
                  "failures": getattr(form, "failures", None)}))
DRIVER
setup_out="$(cd "$setup_repo" && env $(setup_env) TUI_LIB="$ROOT/lib" \
  TUI_ENTRY="$ROOT/bin/handoff-tui" python3 "$setup_repo/drive-setup.py" 2>&1)"
if jq -e '(.setup.state | startswith("done")) and (.failures | length) == 0' \
    <<<"$setup_out" >/dev/null 2>&1 &&
  jq -e '.workers.agy.models == ["fake-low"] and .workers.agy.default == "fake-low"' \
    "$setup_repo/.handoff.json" >/dev/null 2>&1 &&
  jq -e '(.setup.completed_at | length) > 0' \
    "$setup_repo/.home/config/handoff/config.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "the setup screen writes through config and lets doctor mark it"
  PASS=$((PASS + 1))
else
  printf 'FAIL the setup screen writes through config and lets doctor mark it\n'
  printf '%s\n' "$setup_out" | head -4 | sed 's/^/    /'
  jq -c '.workers.agy' "$setup_repo/.handoff.json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A required check that fails must not be marked from this screen either: the
# same gate as the line wizard, because it is the same `init --finish`.
printf '%s\n' '{"workers": {"agy": {"default": "fake"}}, "continue": {"rounds": 3}}' \
  >"$setup_repo/.handoff.json"
git -C "$setup_repo" add .handoff.json && git -C "$setup_repo" commit -qm rounds
setup_refused="$(cd "$setup_repo" && env $(setup_env) TUI_LIB="$ROOT/lib" \
  TUI_ENTRY="$ROOT/bin/handoff-tui" XDG_CONFIG_HOME="$setup_repo/.fresh/config" \
  python3 "$setup_repo/drive-setup.py" 2>&1)"
if jq -e '.setup.state == "incomplete"' <<<"$setup_refused" >/dev/null 2>&1 &&
  { [[ ! -f "$setup_repo/.fresh/config/handoff/config.json" ]] ||
    [[ -z "$(jq -r '.setup.completed_at // ""' "$setup_repo/.fresh/config/handoff/config.json")" ]]; }; then
  printf 'ok   %s\n' "the setup screen refuses to mark a failing setup"
  PASS=$((PASS + 1))
else
  printf 'FAIL the setup screen refuses to mark a failing setup\n'
  printf '%s\n' "$setup_refused" | head -3 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

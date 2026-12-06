# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- default briefs: the shipped fixtures, listed and checkable --------------
# `handoff briefs` is the one list the CLI and the Run tab read, so a fixture
# added to test/benchmarks/ appears in both. The two kinds are kept apart on
# purpose: a benchmark has a repo and a check, a tool brief answers with
# findings and needs a branch.

briefs_json="$("$HANDOFF" briefs --json 2>/dev/null)"
briefs_bench="$(jq -r '[.briefs[] | select(.kind == "benchmark")] | length' <<<"$briefs_json" 2>/dev/null)"
briefs_tool="$(jq -r '[.briefs[] | select(.kind == "tool")] | length' <<<"$briefs_json" 2>/dev/null)"
briefs_bad="$(jq -r '[.briefs[] | select(.kind == "benchmark")
  | select((.id == (.category + "/" + .name)) | not)] | length' <<<"$briefs_json" 2>/dev/null)"
briefs_review="$(jq -r '.briefs[] | select(.id == "review") | .kind + "|" + .command + "|" + .needs' <<<"$briefs_json" 2>/dev/null)"

# The fixtures on disk: the index must not invent one or lose one.
briefs_disk="$(find "$ROOT/test/benchmarks" -name meta.json -maxdepth 3 2>/dev/null | wc -l | tr -d ' ')"

if [[ "$briefs_bench" =~ ^[0-9]+$ ]] && [[ "$briefs_bench" -ge 10 ]] &&
  [[ "$briefs_bench" == "$briefs_disk" ]] && [[ "$briefs_bad" == "0" ]] &&
  [[ "$briefs_tool" -ge 1 ]] &&
  [[ "$briefs_review" == "tool|handoff review <branch>|a branch with a diff" ]]; then
  printf 'ok   %s\n' "briefs --json lists every fixture and the tool briefs apart"
  PASS=$((PASS + 1))
else
  printf 'FAIL briefs --json lists every fixture and the tool briefs apart\n'
  printf '    benchmarks=%s on disk=%s bad-ids=%s tools=%s review=%s\n' \
    "$briefs_bench" "$briefs_disk" "$briefs_bad" "$briefs_tool" "$briefs_review"
  FAIL=$((FAIL + 1))
fi

# `validate` is the check the plan asks for, and the one thing that proves a
# benchmark is honest: check.sh must fail on the fixture as it ships and pass
# with solution.patch applied. It asks no worker, so it costs nothing.
# `cmd && rc=0 || rc=$?` on purpose: under `set -e` a bare failing command would
# end the case file instead of being measured.
briefs_val="$( { "$HANDOFF" benchmark validate database/migration-backfill 2>&1; } )" \
  && briefs_val_rc=0 || briefs_val_rc=$?
briefs_val_json="$("$HANDOFF" benchmark validate database/migration-backfill --json 2>/dev/null)"
if [[ "$briefs_val_rc" -eq 0 ]] &&
  grep -qF "nothing is spent" <<<"$briefs_val" &&
  grep -qE '^  ok    database/migration-backfill' <<<"$briefs_val" &&
  [[ "$(jq -r '.checked, .passed, .benchmarks[0].ok' <<<"$briefs_val_json" | tr '\n' ' ')" == "1 1 true " ]]; then
  printf 'ok   %s\n' "benchmark validate proves one fixture's check without a worker"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark validate proves one fixture'"'"'s check without a worker\n'
  printf '    rc=%s\n' "$briefs_val_rc"
  printf '%s\n' "$briefs_val" | tail -6 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A fixture that does not exist is a setup error, not a pass and not a crash.
{ "$HANDOFF" benchmark validate data/no-such-fixture >/dev/null 2>&1; } \
  && briefs_missing_rc=0 || briefs_missing_rc=$?
if [[ "$briefs_missing_rc" -eq 3 ]]; then
  printf 'ok   %s\n' "benchmark validate exits 3 for a fixture that does not exist"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark validate exits 3 for a fixture that does not exist (got %s)\n' \
    "$briefs_missing_rc"
  FAIL=$((FAIL + 1))
fi

# `try` is one fixture through the ordinary run path: the plan must name one
# benchmark and one run, and must spend nothing.
briefs_try="$( { cd "$(new_repo)" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" \
  benchmark try database/migration-backfill --dry-run --json 2>&1; } )" \
  && briefs_try_rc=0 || briefs_try_rc=$?
if [[ "$briefs_try_rc" -eq 0 ]] &&
  [[ "$(jq -r '.dry_run, (.benchmarks | length), .runs, .repeat' <<<"$briefs_try" | tr '\n' ' ')" == "true 1 1 1 " ]]; then
  printf 'ok   %s\n' "benchmark try plans exactly one shipped fixture"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark try plans exactly one shipped fixture\n'
  printf '    rc=%s %s\n' "$briefs_try_rc" "$(head -c 300 <<<"$briefs_try")"
  FAIL=$((FAIL + 1))
fi

# --- the Run view: the columns, the folds, and what enter means -------------
# Drawn and driven at the python level, so the test does not depend on a
# terminal's size or on curses' repaint order.
briefs_view="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import views
from tui.run import new_run
from tui.screen import Screen

rows = [{"kind": "benchmark", "id": "database/migration-backfill", "category": "database",
         "name": "migration-backfill", "difficulty": "medium",
         "command": "handoff benchmark try database/migration-backfill",
         "needs": "nothing: the fixture brings its own repo",
         "why": "a task with a check that decides pass or fail from the code alone"},
        {"kind": "tool", "id": "review", "command": "handoff review <branch>",
         "needs": "a branch with a diff", "why": "findings, not code"}]
run = new_run()
run.update(briefs=[], cursor=[0, 0])
doc = {"workers": [], "usage": {"recent": []}}
state = {"run": run, "rows": 40, "offset": 0, "doc": doc,
         "defaults": {"rows": rows, "error": "", "loaded": True}}
print(" ".join(views.render(doc, "run", 110, state)))

# Left column: your briefs, benchmarks, all, data, tools, review. Three j land
# on the data category; space unfolds it and j reaches its one fixture.
screen = Screen()
screen.state.update(state)
for key in "jjj":
    screen.run_keys(ord(key))
screen.run_keys(ord(" "))
screen.run_keys(ord("j"))
print("CURSOR", screen.state["run"]["cursor"][0])

# enter on a benchmark row asks first, and names the command it would run.
screen.run_keys(10)
action = screen.state["run"].get("default_action") or {}
print("ENTER", screen.state["run"]["stage"], action.get("kind"),
      (action.get("row") or {}).get("id"))

# v on the same row is the validate path: no worker is named.
screen.state["run"].update(stage="select", default_action=None)
screen.run_keys(ord("v"))
action = screen.state["run"].get("default_action") or {}
print("VALIDATE", action.get("kind"), (action.get("row") or {}).get("id"))

# The review tool needs a branch: with no run in usage.csv it says so instead
# of starting something that would fail a second later.
screen.state["run"].update(stage="select", default_action=None)
screen.run_keys(ord("j")); screen.run_keys(ord("j"))
screen.run_keys(10)
print("TOOL", screen.state["run"]["stage"], screen.state["review"]["stage"],
      screen.state["message"][:40])
PYEOF
)"

if grep -qF "BENCHMARKS (1)" <<<"$briefs_view" &&
  grep -qF "database (1 benchmark(s))" <<<"$briefs_view" &&
  grep -qF "review · handoff review <branch>" <<<"$briefs_view" &&
  grep -qF "PREVIOUS RUNS (0)" <<<"$briefs_view" &&
  grep -qF "CURSOR 4" <<<"$briefs_view" &&
  grep -qF "ENTER confirm_default try database/migration-backfill" <<<"$briefs_view" &&
  grep -qF "VALIDATE validate database/migration-backfill" <<<"$briefs_view" &&
  grep -qF "TOOL select browse no branch to review" <<<"$briefs_view"; then
  printf 'ok   %s\n' "the Run view folds the shipped briefs and confirms before running one"
  PASS=$((PASS + 1))
else
  printf 'FAIL the Run view folds the shipped briefs and confirms before running one\n'
  printf '%s\n' "$briefs_view" | grep -E '^CURSOR|^ENTER|^VALIDATE|^TOOL' | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

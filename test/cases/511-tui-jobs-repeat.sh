# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the suite confirmation: --jobs and --repeat are the user's to pick ------
# Both counts used to be fixed at 3. Now j walks jobs (1-8) and r walks repeat
# (1-10); the argv the screen shows is rebuilt with them, and `--missing` keeps
# deciding its own repeat count.
jobs_repeat() { # -> ok/FAIL lines
  LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.bench import suite_argv, cycle
from tui.style import plain
from tui.views import bench_flow


def check(name, got, want):
    if got == want:
        print("ok   " + name)
    else:
        print("FAIL %s" % name)
        print("    want %r" % (want,))
        print("    got  %r" % (got,))


check("suite --repeat lands just before --jobs",
      suite_argv("api", ["opencode"], ["m"], 1, repeat=2),
      ["benchmark", "--suite", "api", "--workers", "opencode",
       "--models", "m", "--repeat", "2", "--jobs", "1"])

miss = suite_argv("all", ["w"], ["m"], 3, missing=True, repeat=5)
check("--missing decides its own repeat, so it gets no --repeat",
      ("--repeat" in miss, miss[-3:]), (False, ["--missing", "--jobs", "3"]))

check("a suite with no repeat passes no --repeat",
      "--repeat" in suite_argv("api", ["w"], ["m"], 3), False)

for value, top, want in ((8, 8, 1), (3, 8, 4), (0, 10, 1)):
    check("cycle(%d, %d) is %d" % (value, top, want), cycle(value, top), want)


def render(bench):
    lines = bench_flow({}, {"bench": bench, "rows": 24}, width=120)
    return "\n".join(plain(line) for line in lines)


picked = {"stage": "suite_confirm", "jobs": 2, "repeat": 5,
          "multi": [{"argv": ["benchmark"], "dry": [], "worker": "w",
                     "model": "m"}]}
screen = render(picked)
for want in ("jobs 2", "repeat 5", "j changes jobs"):
    check("the confirmation shows %r" % want, want in screen, True)

needed = {"stage": "suite_confirm", "jobs": 2, "repeat": 5,
          "multi": [{"argv": ["benchmark"], "dry": [], "worker": "w",
                     "model": "m", "missing": True}]}
check("a --missing confirmation says 'repeat as needed'",
      "repeat as needed" in render(needed), True)
PYEOF
}

driver_out="$(jobs_repeat 2>&1)"
driver_code=$?
while IFS= read -r line; do
  case "$line" in
    ok*) PASS=$((PASS + 1)); printf '%s\n' "$line" ;;
    FAIL*) FAIL=$((FAIL + 1)); printf '%s\n' "$line" ;;
    *) printf '%s\n' "$line" ;;
  esac
done <<<"$driver_out"
if [[ "$driver_code" -ne 0 ]]; then
  printf 'FAIL the jobs/repeat driver exited %s\n' "$driver_code"
  FAIL=$((FAIL + 1))
fi

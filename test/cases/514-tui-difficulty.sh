# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the suite confirmation: --difficulty is the user's to pick --------------
# The core already took --difficulty easy|medium|hard; the confirmation only
# knew about it by hand. Now `d` walks all nine choices (none, easy, medium,
# hard, harder, deadly, impossible, deadliest, opus-killer) and every entry's argv is rebuilt with it, `--missing` included: the
# difficulty narrows which fixtures are missing.
difficulty_choices() { # -> ok/FAIL lines
  LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.bench import suite_argv, next_difficulty
from tui.style import plain
from tui.views import bench_flow


def check(name, got, want):
    if got == want:
        print("ok   " + name)
    else:
        print("FAIL %s" % name)
        print("    want %r" % (want,))
        print("    got  %r" % (got,))


check("--difficulty lands just before --jobs",
      suite_argv("api", ["w"], ["m"], 1, repeat=2, difficulty="hard"),
      ["benchmark", "--suite", "api", "--workers", "w", "--models", "m",
       "--repeat", "2", "--difficulty", "hard", "--jobs", "1"])

check("no difficulty passes no --difficulty",
      "--difficulty" in suite_argv("api", ["w"], ["m"], 3, difficulty=""), False)

for value, want in (("", "easy"), ("easy", "medium"), ("hard", "harder"),
                    ("harder", "deadly"), ("deadly", "impossible"), ("impossible", "deadliest"),
                    ("deadliest", "opus-killer"), ("opus-killer", ""),
                    ("bogus", "")):
    check("next_difficulty(%r) is %r" % (value, want),
          next_difficulty(value), want)


def render(bench):
    lines = bench_flow({}, {"bench": bench, "rows": 24}, width=120)
    return "\n".join(plain(line) for line in lines)


picked = {"stage": "suite_confirm", "jobs": 2, "repeat": 5,
          "difficulty": "medium",
          "multi": [{"argv": ["benchmark"], "dry": [], "worker": "w",
                     "model": "m"}]}
screen = render(picked)
for want in ("difficulty medium", "d changes difficulty"):
    check("the confirmation shows %r" % want, want in screen, True)

unset = {"stage": "suite_confirm", "jobs": 2, "repeat": 5,
         "multi": [{"argv": ["benchmark"], "dry": [], "worker": "w",
                    "model": "m"}]}
check("an unset difficulty reads 'difficulty all'",
      "difficulty all" in render(unset), True)
PYEOF
}

driver_out="$(difficulty_choices 2>&1)"
driver_code=$?
while IFS= read -r line; do
  case "$line" in
    ok*) PASS=$((PASS + 1)); printf '%s\n' "$line" ;;
    FAIL*) FAIL=$((FAIL + 1)); printf '%s\n' "$line" ;;
    *) printf '%s\n' "$line" ;;
  esac
done <<<"$driver_out"
if [[ "$driver_code" -ne 0 ]]; then
  printf 'FAIL the difficulty driver exited %s\n' "$driver_code"
  FAIL=$((FAIL + 1))
fi

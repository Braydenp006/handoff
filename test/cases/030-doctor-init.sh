# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch 2: doctor and init -----------------------------------------------
# doctor reads the same config a run does, so the checks are exercised against
# repos the other cases already build.
dir="$(new_repo)"
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF "DOCTOR: OK" "$dir/out.txt" &&
  grep -qF "forbidden paths" "$dir/out.txt"; then
  printf 'ok   %s\n' "doctor ok"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor ok: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# A repo with no config cannot run: say so, and point at init.
dir="$(new_repo)"
rm -f "$dir/.handoff.json"
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 1 ]] &&
  grep -qF "missing; run: handoff init" "$dir/out.txt" &&
  grep -qF "DOCTOR: FAILED" "$dir/out.txt" &&
  ! grep -qF "HANDOFF: FAILED" "$dir/out.txt"; then
  printf 'ok   %s\n' "doctor missing config"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor missing config: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# The hand-written guards are checked once here instead of on every run.
dir="$(new_repo)"
set_config "$dir" '.timeouts.worker = "soon" | .continue.rounds = 12'
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 1 ]] &&
  grep -qF "not a whole number: .timeouts.worker=soon" "$dir/out.txt" &&
  grep -qF "must be 0 to 9 (found 12)" "$dir/out.txt"; then
  printf 'ok   %s\n' "doctor catches bad settings"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor catches bad settings: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# --json is one object, with one entry per check.
dir="$(new_repo)"
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor --json >"$dir/out.json" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '.ok == true and .failed == 0 and (.checks | length) > 5' "$dir/out.json" >/dev/null 2>&1 &&
  jq -e '.checks | all(.status == "ok" or .status == "warn" or .status == "fail")' "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "doctor json"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor json: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.json"
  FAIL=$((FAIL + 1))
fi

# init must produce a config a run actually accepts, not just a file.
dir="$(mktemp -d)"
TMPDIRS+=("$dir")
git -C "$dir" init -q
git -C "$dir" config user.email test@example.com
git -C "$dir" config user.name Test
printf 'hello\n' >"$dir/hello.txt"
git -C "$dir" add .
git -C "$dir" commit -qm init
brief="$(write_brief "test -f hello.txt")"
set +e
(cd "$dir" && "$HANDOFF" init >"$dir/init.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  grep -qF "wrote   .handoff.json" "$dir/init.txt" &&
  grep -qF "wrote   .gitignore ignores .handoff/" "$dir/init.txt" &&
  jq -e '.continue.rounds == 0' "$dir/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "init writes config"
  PASS=$((PASS + 1))
else
  printf 'FAIL init writes config: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/init.txt"
  FAIL=$((FAIL + 1))
fi

# The config init wrote is enough for a real run, end to end.
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/run.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 0 ]] && grep -qF "HANDOFF: OK" "$dir/run.txt"; then
  printf 'ok   %s\n' "init config runs"
  PASS=$((PASS + 1))
else
  printf 'FAIL init config runs: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/run.txt"
  FAIL=$((FAIL + 1))
fi

# init never overwrites the settings you already tuned.
before="$(cat "$dir/.handoff.json")"
set +e
(cd "$dir" && "$HANDOFF" init >"$dir/again.txt" 2>&1)
rc=$?
set -e
after="$(cat "$dir/.handoff.json")"
if [[ "$rc" -eq 0 && "$before" == "$after" ]] &&
  grep -qF "left it alone" "$dir/again.txt"; then
  printf 'ok   %s\n' "init keeps existing"
  PASS=$((PASS + 1))
else
  printf 'FAIL init keeps existing: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/again.txt"
  FAIL=$((FAIL + 1))
fi

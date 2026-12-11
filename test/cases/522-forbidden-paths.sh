# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# A forbidden entry covers that path and everything under it, by whole path
# parts: "secret" covers secret/key but not secretary.txt.
fp_out="$(bash -c '
  source "$1/lib/handoff/common.sh"
  FORBIDDEN=("secret" "src/legacy/" "./.env")
  for f in secret secret/key ./secret/x src/legacy/a.py .env secretary.txt src/legacy_old/b .envrc; do
    if is_forbidden "$f"; then printf "Y %s\n" "$f"; else printf "n %s\n" "$f"; fi
  done' _ "$ROOT")"
fp_want='Y secret
Y secret/key
Y ./secret/x
Y src/legacy/a.py
Y .env
n secretary.txt
n src/legacy_old/b
n .envrc'
if [[ "$fp_out" == "$fp_want" ]]; then
  printf 'ok   %s\n' "forbidden paths match whole path parts, not prefixes"
  PASS=$((PASS + 1))
else
  printf 'FAIL forbidden paths match whole path parts, not prefixes\n'
  printf '%s\n' "$fp_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A run that adds a file whose name only starts like a forbidden folder passes.
fp_repo="$(new_repo)"
fp_brief="$(write_brief 'test -f secretary.txt')"
(cd "$fp_repo" && FAKE_MODE=nearmiss PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$fp_brief" >"$fp_repo/run.txt" 2>&1) || true
if grep -q ',PASS' "$fp_repo/.handoff/usage.csv" 2>/dev/null && ! grep -q 'FORBIDDEN' "$fp_repo/run.txt"; then
  printf 'ok   %s\n' "a file named like a forbidden folder is not forbidden"
  PASS=$((PASS + 1))
else
  printf 'FAIL a file named like a forbidden folder is not forbidden\n'
  sed 's/^/    /' "$fp_repo/run.txt"
  FAIL=$((FAIL + 1))
fi

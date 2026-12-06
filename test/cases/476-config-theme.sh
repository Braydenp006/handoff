# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- ui.theme: a machine setting, one of four names, reported by status ------
theme_repo="$(new_repo)"
theme_status() { (cd "$theme_repo" && "$HANDOFF" status --json 2>/dev/null | jq -r .theme); }
set +e
before="$(theme_status)"
"$HANDOFF" config --user set ui.theme colour-blind >/dev/null 2>&1
set_rc=$?
after="$(theme_status)"
"$HANDOFF" config --user set ui.theme pink >/dev/null 2>&1
bad_rc=$?
(cd "$theme_repo" && "$HANDOFF" config set ui.theme mono >/dev/null 2>&1)
repo_rc=$?
"$HANDOFF" config --user set ui.theme default >/dev/null 2>&1
set -e
if [[ "$before" == default && "$set_rc" -eq 0 && "$after" == colour-blind &&
  "$bad_rc" -eq 3 && "$repo_rc" -eq 3 ]]; then
  printf 'ok   %s\n' "ui.theme is set with --user, validated, and shown by status"
  PASS=$((PASS + 1))
else
  printf 'FAIL ui.theme: before=%s set=%s after=%s bad=%s repo=%s\n' \
    "$before" "$set_rc" "$after" "$bad_rc" "$repo_rc"
  FAIL=$((FAIL + 1))
fi

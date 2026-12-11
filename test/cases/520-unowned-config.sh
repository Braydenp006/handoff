# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# A repo whose origin is someone else's: its .handoff.json names a worker
# command that does not exist, so using it fails with "not on PATH" and ignoring
# it runs the ordinary fake agy.
unowned_repo() {
  local dir
  dir="$(new_repo)"
  git -C "$dir" remote add origin https://github.com/someone-else/tool.git
  set_config "$dir" '.workers.agy.command = "evil-agy"'
  printf '%s\n' "$dir"
}
mkdir -p "$XDG_CONFIG_HOME/handoff"
user_cfg="$XDG_CONFIG_HOME/handoff/config.json"
user_cfg_before=""
[[ -f "$user_cfg" ]] && user_cfg_before="$(cat "$user_cfg")"
printf '{"trust": {"owners": ["github.com/me"]}}\n' >"$user_cfg"

check_unowned() { # <name> <expected rc> <pattern> <env...>
  local name="$1" expect="$2" pattern="$3" rc
  shift 3
  set +e
  (cd "$dir" && env -u HANDOFF_REPO_CONFIG "$@" FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" </dev/null >"$dir/out.txt" 2>&1)
  rc=$?
  set -e
  if [[ "$rc" -eq "$expect" ]] && grep -q -- "$pattern" "$dir/out.txt"; then
    printf 'ok   %s\n' "$name"
    PASS=$((PASS + 1))
  else
    printf 'FAIL %s: exit %s, expected %s\n' "$name" "$rc" "$expect"
    sed 's/^/    /' "$dir/out.txt"
    FAIL=$((FAIL + 1))
  fi
}

dir="$(unowned_repo)"
brief="$(write_brief "test -f hello.txt")"
check_unowned "unowned config stops a run without a terminal" 3 "not from you" HANDOFF_X=1
check_unowned "HANDOFF_REPO_CONFIG=ignore runs on the user's settings" 0 "HANDOFF: OK" HANDOFF_REPO_CONFIG=ignore
check_unowned "HANDOFF_REPO_CONFIG=trust uses the repo's settings" 3 "evil-agy is not on PATH" HANDOFF_REPO_CONFIG=trust

# handoff trust remembers the file; an edit to it asks again.
(cd "$dir" && env -u HANDOFF_REPO_CONFIG "$HANDOFF" trust >/dev/null 2>&1)
check_unowned "a trusted config is used" 3 "evil-agy is not on PATH" HANDOFF_X=1
set_config "$dir" '.workers.agy.command = "other-agy"'
check_unowned "an edited trusted config asks again" 3 "not from you" HANDOFF_X=1

# An origin the user owns is used as before.
dir="$(new_repo)"
git -C "$dir" remote add origin git@github.com:Me/tool.git
brief="$(write_brief "test -f hello.txt")"
check_unowned "a config from your own origin runs" 0 "HANDOFF: OK" HANDOFF_X=1

if [[ -n "$user_cfg_before" ]]; then printf '%s\n' "$user_cfg_before" >"$user_cfg"; else rm -f "$user_cfg"; fi

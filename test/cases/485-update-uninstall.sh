# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: handoff update and uninstall manage a shell install --------------
# A copy of this checkout is committed, pushed to a local bare "remote", cloned
# and installed under a throwaway HOME; nothing outside it is touched.
up_base="$(new_repo)/up"
mkdir -p "$up_base/src" "$up_base/home"
cp -r "$ROOT"/{bin,lib,share,commands,skills,install.sh} "$up_base/src/"
up_git() { git -c user.name=t -c user.email=t@t -c init.defaultBranch=main "$@"; }
(cd "$up_base/src" && up_git init -q && up_git add -A && up_git commit -qm one) >/dev/null
up_git clone -q --bare "$up_base/src" "$up_base/origin.git"
up_git clone -q "$up_base/origin.git" "$up_base/inst"
up_env=(env -u HANDOFF_BIN_DIR -u CLAUDE_COMMANDS_DIR -u CLAUDE_SKILLS_DIR -u CLAUDE_PLUGIN_ROOT
  HOME="$up_base/home" XDG_CONFIG_HOME="$up_base/home/.config"
  XDG_CACHE_HOME="$up_base/home/.cache" XDG_STATE_HOME="$up_base/home/.state")
"${up_env[@]}" bash "$up_base/inst/install.sh" >/dev/null
up_h="$up_base/home/.local/bin/handoff"

set +e
up_same="$(cd "$up_base" && "${up_env[@]}" "$up_h" update 2>&1)"
(cd "$up_base/src" && echo new >NEWFILE && up_git add NEWFILE && up_git commit -qm two &&
  up_git push -q "$up_base/origin.git" HEAD:main) >/dev/null 2>&1
up_new="$(cd "$up_base" && "${up_env[@]}" "$up_h" update 2>&1)"
up_rc=$?
echo dirty >>"$up_base/inst/install.sh"
"${up_env[@]}" "$up_h" update >/dev/null 2>&1
up_dirty=$?
(cd "$up_base/inst" && git checkout -q install.sh)
set -e
if [[ "$up_same" == "handoff is up to date"* && "$up_rc" -eq 0 && "$up_new" == *"(1 commit(s))"* &&
  "$up_new" == *" two"* && -f "$up_base/inst/NEWFILE" && "$up_dirty" -eq 3 ]]; then
  printf 'ok   %s\n' "update fast-forwards a clean checkout and refuses a dirty one"
  PASS=$((PASS + 1))
else
  printf 'FAIL update: rc=%s dirty=%s\n    same: %s\n    new: %s\n' "$up_rc" "$up_dirty" "$up_same" "$up_new"
  FAIL=$((FAIL + 1))
fi

# uninstall: --dry-run removes nothing; then only links into this checkout go,
# a foreign link stays, and --purge takes the machine's config and state.
mkdir -p "$up_base/home/.config/handoff" "$up_base/home/.state/handoff" "$up_base/elsewhere"
echo '{}' >"$up_base/home/.config/handoff/config.json"
ln -sfn "$up_base/elsewhere/handoff-report" "$up_base/home/.local/bin/handoff-report"
set +e
up_dry="$("${up_env[@]}" "$up_h" uninstall --dry-run 2>&1)"
up_dry_kept=0
[[ -L "$up_h" ]] && up_dry_kept=1
up_out="$("${up_env[@]}" "$up_base/inst/bin/handoff" uninstall --purge 2>&1)"
set -e
if [[ "$up_dry_kept" -eq 1 && "$up_dry" == *"would remove $up_h"* && ! -e "$up_h" && ! -L "$up_h" &&
  -L "$up_base/home/.local/bin/handoff-report" && "$up_out" == *"left $up_base/home/.local/bin/handoff-report"* &&
  ! -e "$up_base/home/.claude/skills/handoff-brief" && ! -d "$up_base/home/.config/handoff" &&
  ! -d "$up_base/home/.state/handoff" && -d "$up_base/inst/bin" ]]; then
  printf 'ok   %s\n' "uninstall removes only this install's links, and --purge its data"
  PASS=$((PASS + 1))
else
  printf 'FAIL uninstall\n    dry: %s\n    out: %s\n' "$up_dry" "$up_out"
  FAIL=$((FAIL + 1))
fi

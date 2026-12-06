# update and uninstall: manage the install itself.
#
#   handoff update
#   handoff uninstall [--purge] [--dry-run]
#
# A shell install is a git checkout plus the links install.sh made. update
# fast-forwards the checkout and re-runs install.sh for any new link; uninstall
# removes only those links, and with --purge this machine's config, cache and
# state as well. A plugin install is Claude Code's to manage, so both say how.

# The checkout this handoff runs from: bin/handoff's parent.
install_root() {
  (cd -P "$BIN_DIR/.." && pwd)
}

install_is_plugin() { # $1 root
  [[ "$1" == "$HOME/.claude/plugins/"* ||
    (-n "${CLAUDE_PLUGIN_ROOT:-}" && "$1" == "$(cd -P "$CLAUDE_PLUGIN_ROOT" 2>/dev/null && pwd)") ]]
}

cmd_update() {
  case "${1:-}" in
  "") ;;
  help | --help | -h)
    usage
    return 0
    ;;
  *)
    printf 'error: unknown option: %s\n' "$1" >&2
    return 3
    ;;
  esac
  local root
  root="$(install_root)"
  if install_is_plugin "$root"; then
    printf 'handoff is installed as a Claude Code plugin: update it with /plugin update handoff\n'
    return 0
  fi
  if [[ "$(git -C "$root" rev-parse --show-toplevel 2>/dev/null)" != "$root" ]]; then
    printf 'error: %s is not a git checkout; reinstall from https://github.com/Braydenp006/handoff\n' "$root" >&2
    return 3
  fi
  # A pull would mix upstream work into local edits; the person decides.
  if [[ -n "$(git -C "$root" status --porcelain --untracked-files=no)" ]]; then
    printf 'error: %s has local changes; commit or stash them, then update\n' "$root" >&2
    return 3
  fi
  if ! git -C "$root" rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1; then
    printf 'error: the branch in %s tracks no remote branch\n' "$root" >&2
    return 3
  fi
  local out
  if ! out="$(git -C "$root" fetch --quiet 2>&1)"; then
    printf 'error: fetch failed:\n%s\n' "$out" >&2
    return 1
  fi
  local before after
  before="$(git -C "$root" rev-parse --short HEAD)"
  if [[ "$(git -C "$root" rev-parse HEAD)" == "$(git -C "$root" rev-parse '@{u}')" ]]; then
    printf 'handoff is up to date (%s)\n' "$before"
    return 0
  fi
  if ! out="$(git -C "$root" merge --ff-only --quiet '@{u}' 2>&1)"; then
    printf 'error: %s has commits the remote does not; it cannot be fast-forwarded:\n%s\n' \
      "$root" "$out" >&2
    return 1
  fi
  after="$(git -C "$root" rev-parse --short HEAD)"
  # New commands or skills need their links; install.sh only adds and refreshes.
  if [[ -x "$root/install.sh" || -f "$root/install.sh" ]]; then
    bash "$root/install.sh" >/dev/null || printf 'warning: install.sh failed; run it by hand\n' >&2
  fi
  printf 'updated handoff %s -> %s (%s commit(s)):\n' "$before" "$after" \
    "$(git -C "$root" rev-list --count "$before..$after")"
  git -C "$root" log --format='  %h %s' "$before..$after" | head -15
  return 0
}

cmd_uninstall() {
  local purge=0 dry=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --purge) purge=1 ;;
    --dry-run) dry=1 ;;
    help | --help | -h)
      usage
      return 0
      ;;
    *)
      printf 'error: unknown option: %s\n' "$1" >&2
      return 3
      ;;
    esac
    shift
  done
  local root
  root="$(install_root)"
  local verb="removed"
  [[ "$dry" -eq 1 ]] && verb="would remove"
  # The same places install.sh writes, honouring the same overrides.
  local bin_dir="${HANDOFF_BIN_DIR:-$HOME/.local/bin}"
  local cmd_dir="${CLAUDE_COMMANDS_DIR:-$HOME/.claude/commands}"
  local skill_dir="${CLAUDE_SKILLS_DIR:-$HOME/.claude/skills}"
  local path target found=0
  for path in "$bin_dir/handoff" "$bin_dir/handoff-report" "$bin_dir/handoff-tui" \
    "$cmd_dir/handoff.md" "$skill_dir/handoff-brief" "$skill_dir/handoff-tests"; do
    [[ -L "$path" ]] || continue
    # Only a link into this checkout is ours: another copy's links are left.
    target="$(readlink -f "$path" 2>/dev/null || true)"
    if [[ "$target" != "$root/"* ]]; then
      printf 'left %s: it points at %s, not this install\n' "$path" "${target:-nothing}"
      continue
    fi
    found=1
    [[ "$dry" -eq 1 ]] || rm -f "$path"
    printf '%s %s\n' "$verb" "$path"
  done
  [[ "$found" -eq 1 ]] || printf 'no install links found\n'
  if [[ "$purge" -eq 1 ]]; then
    local dir
    for dir in "${XDG_CONFIG_HOME:-$HOME/.config}/handoff" \
      "${XDG_CACHE_HOME:-$HOME/.cache}/handoff" \
      "${XDG_STATE_HOME:-$HOME/.local/state}/handoff"; do
      [[ -d "$dir" ]] || continue
      [[ "$dry" -eq 1 ]] || rm -rf -- "$dir"
      printf '%s %s\n' "$verb" "$dir"
    done
  fi
  if install_is_plugin "$root"; then
    printf 'the plugin itself: /plugin uninstall handoff\n'
  else
    printf 'kept: the checkout %s (delete it yourself)\n' "$root"
  fi
  printf 'kept: each repo'"'"'s .handoff/ and .handoff.json'
  [[ "$purge" -eq 1 ]] || printf '; your config, cache and run history (--purge removes them)'
  printf '\n'
  return 0
}

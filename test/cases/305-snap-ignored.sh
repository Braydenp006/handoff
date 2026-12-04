# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- a tracked file under an ignored path is not a change --------------------
# The run's "after" snapshot must keep tracked files that .gitignore covers;
# a fresh index dropped them, so every run reported them deleted (and outside
# Scope). A real deletion of such a file must still show.
dir="$(new_repo)"
mkdir -p "$dir/docs"
printf 'notes\n' >"$dir/docs/kept.md"
printf 'docs/\n' >>"$dir/.gitignore"
git -C "$dir" add -f docs/kept.md .gitignore
git -C "$dir" -c user.email=t@e.c -c user.name=T commit -qm "tracked file under an ignored dir"
brief="$(write_brief "test -f hello.txt" "hello.txt")"
set +e
(cd "$dir" && FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" "$HANDOFF" --json "$brief" >"$dir/out.json" 2>"$dir/err.txt")
rc=$?
set -e
if [[ "$rc" -eq 0 ]] &&
  jq -e '[.files[].path] == ["hello.txt"] and .diffstat.files == 1
    and ([.warnings[] | select(startswith("changed outside Scope"))] | length) == 0' \
    "$dir/out.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a tracked file under an ignored path is not reported as changed"
  PASS=$((PASS + 1))
else
  printf 'FAIL a tracked file under an ignored path is not reported as changed: exit %s\n' "$rc"
  jq -c '{files, diffstat, warnings}' "$dir/out.json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

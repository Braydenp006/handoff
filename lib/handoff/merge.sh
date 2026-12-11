# merge: land a run's diff in the main tree.
#
#   handoff merge <branch> [--mark clean|fixed [note...]] [--force]
#
# A run works in its own worktree and leaves the work uncommitted there (unless
# it was run with --commit). This applies that work to the tree you are standing
# in, copies the files git does not track yet, and re-runs the acceptance the run
# recorded, so what lands here is what the run proved. Nothing is committed: the
# result is a normal dirty tree you can read, fix, or git checkout.

cmd_merge() {
  local branch="" verdict="" force=0
  local note=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --force) force=1 ;;
    --mark)
      shift
      if [[ $# -gt 0 ]]; then
        verdict="$1"
        shift
      fi
      while [[ $# -gt 0 && "$1" != -* ]]; do
        note+=("$1")
        shift
      done
      continue
      ;;
    help | --help | -h)
      usage
      return 0
      ;;
    -*)
      printf 'error: unknown option: %s\n' "$1" >&2
      return 3
      ;;
    *)
      if [[ -n "$branch" ]]; then
        printf 'error: unexpected argument: %s\n' "$1" >&2
        return 3
      fi
      branch="$1"
      ;;
    esac
    shift
  done
  if [[ -z "$branch" ]]; then
    printf 'error: merge needs a branch\n' >&2
    return 3
  fi

  local root bkey wt rundir
  root="$(git rev-parse --show-toplevel)"
  bkey="${branch//\//_}" # the branch with / as _, as the run named its artifacts
  wt="$root/.handoff/worktrees/$bkey"
  rundir="$root/.handoff/runs/$bkey"
  if [[ ! -d "$wt" ]]; then
    printf 'error: no worktree for branch: %s\n' "$branch" >&2
    return 3
  fi

  # The gate is the run's own verdict, read from its newest usage row. Columns
  # move as the ledger grows, so the acceptance column is found by name.
  local csv="$root/.handoff/usage.csv" value=""
  if [[ -f "$csv" ]]; then
    value="$(awk -F, -v b="$branch" '
      NR == 1 {
        for (i = 1; i <= NF; i++) {
          if ($i == "branch") c = i
          if ($i == "acceptance") a = i
        }
        next
      }
      c && a && $c == b { v = $a }
      END { if (v != "") print v }
    ' "$csv")"
  fi
  if [[ "$value" != PASS* ]]; then
    if [[ "$force" -eq 0 ]]; then
      printf 'error: %s did not pass its acceptance (%s); --force merges it anyway\n' \
        "$branch" "${value:-no usage row}" >&2
      return 3
    fi
  fi

  # The run's verdict is only a record, so the forbidden paths are checked again
  # here, against this repo's own list and what the worktree holds now: a PASS
  # from an older handoff, or an edit made after the run, must not slip through.
  local FORBIDDEN=() touched=() fpath
  if [[ -f "$root/.handoff.json" ]]; then
    mapfile -t FORBIDDEN < <(jq -r '.forbidden[]? // empty' "$root/.handoff.json" 2>/dev/null || true)
  fi
  if [[ ${#FORBIDDEN[@]} -gt 0 ]]; then
    local mbase
    mbase="$(cat "$rundir/base" 2>/dev/null)"
    [[ -n "$mbase" ]] || mbase=HEAD
    while IFS= read -r fpath; do
      if [[ -n "$fpath" ]] && is_forbidden "$fpath"; then touched+=("$fpath"); fi
    done < <(git -C "$wt" diff --name-only "$mbase" 2>/dev/null
      git -C "$wt" ls-files --others --exclude-standard)
  fi
  if [[ ${#touched[@]} -gt 0 ]]; then
    if [[ "$force" -eq 0 ]]; then
      printf 'error: %s changed forbidden paths (%s); read the diff, and --force merges it anyway\n' \
        "$branch" "${touched[*]:0:5}" >&2
      return 3
    fi
    printf 'warning: merging forbidden paths on --force: %s\n' "${touched[*]:0:5}" >&2
  fi

  # The files git does not track are the ones a patch cannot carry. A path that
  # is already here with other content would be overwritten, so every one of
  # them is checked before anything is applied.
  local untracked=() path
  while IFS= read -r path; do
    [[ -n "$path" ]] && untracked+=("$path")
  done < <(git -C "$wt" ls-files --others --exclude-standard)
  for path in "${untracked[@]+"${untracked[@]}"}"; do
    [[ -e "$root/$path" ]] || continue
    cmp -s "$wt/$path" "$root/$path" && continue
    printf 'error: %s exists in the main tree\n' "$path" >&2
    return 1
  done

  # Against the run's base, not the worktree's HEAD: a run made with --commit
  # has its work in commits there, and HEAD would show nothing.
  local base out
  base="$(cat "$rundir/base" 2>/dev/null)"
  [[ -n "$base" ]] || base=HEAD
  # A run that only added files has no tracked diff: git apply rejects an empty
  # patch, so apply only when there is one. A temp file, not $(...), keeps a
  # binary patch's trailing bytes.
  local patch
  patch="$(mktemp)"
  git -C "$wt" diff --binary "$base" >"$patch"
  if [[ -s "$patch" ]]; then
    if ! out="$(git -C "$root" apply -3 <"$patch" 2>&1)"; then
      rm -f "$patch"
      printf '%s\n' "$out" >&2
      return 1
    fi
  elif [[ "${#untracked[@]}" -eq 0 ]]; then
    rm -f "$patch"
    printf 'error: %s changed no files, nothing to merge\n' "$branch" >&2
    return 1
  fi
  rm -f "$patch"
  for path in "${untracked[@]+"${untracked[@]}"}"; do
    mkdir -p "$(dirname "$root/$path")"
    cp "$wt/$path" "$root/$path"
  done

  # The acceptance is re-run here, not trusted: the diff landed on a different
  # tree, so passing there is evidence, not proof.
  local accepted="PASS"
  if [[ -s "$rundir/accept.cmd" ]]; then
    local log rc=0
    log="$(mktemp)"
    (cd "$root" && bash -o pipefail -c "$(cat "$rundir/accept.cmd")") >"$log" 2>&1 || rc=$?
    if [[ "$rc" -ne 0 ]]; then
      tail -15 "$log"
      rm -f "$log"
      printf 'error: acceptance failed; the change stays applied; fix it or git checkout the files\n' >&2
      return 2
    fi
    rm -f "$log"
  else
    accepted="not recorded"
    printf 'note: no acceptance recorded for this run\n' >&2
  fi

  local files=0 added=0 removed=0 a b _
  while read -r a b _; do
    [[ -n "${a:-}" ]] || continue
    [[ "$a" == "-" ]] && a=0
    [[ "$b" == "-" ]] && b=0
    files=$((files + 1))
    added=$((added + a))
    removed=$((removed + b))
  done < <(git -C "$wt" diff --numstat "$base")

  # The reviewer greps by hand for the tests that cover a merge, so name them
  # here: every changed path that is not itself a test is searched for by
  # basename under test/ and tests/, and a hit that is also in this merge is
  # dropped because it already ran as the acceptance.
  local changed=() mention_hits=() covering=() cpath name hit
  while IFS= read -r cpath; do
    [[ -n "$cpath" ]] && changed+=("$cpath")
  done < <(git -C "$wt" diff --name-only "$base"
    printf '%s\n' "${untracked[@]+"${untracked[@]}"}")
  for cpath in "${changed[@]+"${changed[@]}"}"; do
    case "$cpath" in
    test/* | tests/*) continue ;;
    esac
    name="$(basename "$cpath")"
    while IFS= read -r hit; do
      [[ -n "$hit" ]] && mention_hits+=("$hit")
    done < <(git -C "$root" grep -lF -e "$name" -- test tests ':!test/benchmarks' || true)
  done
  while IFS= read -r hit; do
    [[ -n "$hit" ]] && covering+=("$hit")
  done < <(printf '%s\n' "${mention_hits[@]+"${mention_hits[@]}"}" | sed '/^$/d' |
    LC_ALL=C sort -u | grep -vxF -f <(printf '%s\n' "${changed[@]+"${changed[@]}"}") || true)

  local marked=""
  if [[ -n "$verdict" ]]; then
    # cmd_mark is the one writer of marks.csv, so its own line is dropped to
    # keep this command's report to a single line.
    cmd_mark "$branch" "$verdict" "${note[@]+"${note[@]}"}" >/dev/null || return $?
    marked=", marked $verdict"
  fi

  printf 'merged %s: %s file(s) +%s -%s, %s new, acceptance %s%s\n' \
    "$branch" "$files" "$added" "$removed" "${#untracked[@]}" "$accepted" "$marked"

  if [[ "${#covering[@]}" -gt 0 ]]; then
    local shown="" shown_n=0 extra
    for hit in "${covering[@]}"; do
      [[ "$shown_n" -ge 15 ]] && break
      shown="${shown:+$shown }$hit"
      shown_n=$((shown_n + 1))
    done
    extra=$((${#covering[@]} - shown_n))
    if [[ "$extra" -gt 0 ]]; then
      printf 'tests that mention these files: %s # +%d more\n' "$shown" "$extra"
    else
      printf 'tests that mention these files: %s\n' "$shown"
    fi
  fi
  return 0
}

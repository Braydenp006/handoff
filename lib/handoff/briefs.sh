# briefs: every brief this install can run without you writing one.
#
# Two kinds, and the difference is what you get back:
#
#   benchmark  a task with its own repo, its own brief and its own check. The
#              check decides pass or fail from the code alone, so two workers are
#              comparable. `handoff benchmark try <id>` runs one, and
#              `handoff benchmark validate <id>` proves the check itself is
#              honest without spending anything.
#   tool       a brief that ships with handoff and answers with findings rather
#              than code. `handoff review` reads a branch's diff with several
#              workers and reports what they agree on; it needs a branch, which
#              is why it is not a benchmark.
#
# One list, two kinds: the Run tab's `default briefs` and the CLI read the same
# thing, so a fixture that is added to test/benchmarks/ appears in both.
briefs_tools() {
  # Kept as JSON so the two kinds share one shape. A tool brief names the
  # command that runs it and what it needs first, because neither can be guessed
  # from a repo path.
  jq -nc '[
    {kind: "tool", id: "review", name: "review", category: null,
     difficulty: null, brief: null, check: null, repo: null,
     command: "handoff review <branch>",
     needs: "a branch with a diff",
     why: "multi-worker review: several workers read the same diff and only the findings they agree on are reported"}
  ]'
}

briefs_benchmarks() {
  local suites f
  suites="$(bench_suites_dir)"
  for f in "$suites"/*/*/meta.json; do
    [[ -f "$f" ]] || continue
    jq -c --arg dir "$(dirname "$f")" 'if .category and .name then
        {kind: "benchmark", id: (.category + "/" + .name),
         category: .category, name: .name,
         difficulty: (.difficulty // null),
         brief: ($dir + "/brief.md"), check: ($dir + "/check.sh"),
         repo: ($dir + "/repo"),
         command: ("handoff benchmark try " + .category + "/" + .name),
         needs: "nothing: the fixture brings its own repo",
         why: (.why // "a task with a check that decides pass or fail from the code alone")}
      else empty end' "$f" 2>/dev/null
  done | jq -sc 'sort_by([.kind, (.category // ""), (.name // "")])'
}

briefs_json() {
  local benches tools
  benches="$(briefs_benchmarks)"
  tools="$(briefs_tools)"
  jq -nc --argjson b "$benches" --argjson t "$tools" \
    '{briefs: ($b + $t)}'
}

briefs_text() {
  briefs_json | jq -r '
    "default briefs   (nothing costs anything until you run one)",
    "",
    "benchmarks: a task and a check, so two workers are comparable",
    (.briefs[] | select(.kind == "benchmark")
      | "  " + ((.id + (" " * 30))[0:30]) + (.difficulty // "")),
    "",
    "tools: findings, not code",
    (.briefs[] | select(.kind == "tool")
      | "  " + ((.id + (" " * 30))[0:30]) + .command + "   needs " + .needs)'
}

# briefs: the index of shipped briefs.
#
#   handoff briefs [--json]
#
# Exit 0 with an empty list when this install ships no fixtures, so a caller can
# print the list without checking first.
cmd_briefs() {
  local json=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --json) json=1 ;;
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
  command -v jq >/dev/null || {
    printf 'error: jq is required\n' >&2
    return 3
  }
  if [[ "$json" -eq 1 ]]; then
    briefs_json
    return 0
  fi
  briefs_text
  return 0
}

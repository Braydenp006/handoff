# Next steps: other orchestrators, and handing off more

Written 2026-12-05, from what the Claude sessions of that day did by hand.

## 1. Codex and agy as orchestrators

Today Claude Code is the only orchestrator: it plans, writes briefs, runs
`handoff`, reviews each diff and merges. What it relies on, and what codex and
agy would need to match it:

| Claude has | How | agy | codex |
| --- | --- | --- | --- |
| the `handoff-brief` and `handoff-tests` skills | the plugin | `agy plugin install` converts the Claude plugin (validated 2026-12-05: "converts it, but it doesn't load as is"); check that both skills load | check whether codex loads skills; otherwise inline both into `AGENTS.md` |
| the session hint: plan and delegate by default | the plugin's SessionStart hook | check whether the conversion keeps the hook; otherwise a `GEMINI.md`/`AGENTS.md` rule | an `AGENTS.md` rule |
| the working rules: mark every merge, parallel batches of 3, vibe slim, deepseek-flash default | Claude's own memory files | copy into the rules file | copy into `AGENTS.md` |
| background runs and a notice when one ends | the harness's background tasks | find agy's equivalent, or `handoff wait` (below) | same |
| reviewing the diff, not the summary | the skill text | same skill text | same |

Two traps: an agy orchestrator must not hand work to the agy worker (both
spend the same Google AI Pro quota), and the "saved vs claude" figures assume
Claude is the expensive side, which a subscription orchestrator changes.

**Measure it, don't assume it.** Give each orchestrator the same planning
request (one recorded in this repo's history) and compare: first-try pass rate
of the briefs it writes, the steps and tokens of the runs it spawns, how many
merges needed a fix (`handoff mark`), and its own usage. A benchmark category
`orchestration` would hold the requests.

## 2. Hand off more, to save time and Claude's usage

What the 2026-12-05 sessions still did in Claude's own context, by cost:

1. **Merging.** Every merge was the same steps: `git diff | git apply -3` from
   the worktree, copy the untracked test files, run the new tests plus the ones
   covering the touched files, `handoff mark`. That needs no model at all: a
   `handoff merge <branch>` command would do it and print one line.
2. **Waiting.** Claude polled run outputs with shell loops. `handoff wait
   [branch…]` that blocks until the runs end and prints one verdict line each
   would replace the loops.
3. **Scouting a brief.** Most of the tokens before a brief were spent finding
   the functions and line numbers for `Where to look:`. A cheap `research`
   worker could return exactly that line for a named change.
4. **First-pass review.** `handoff review <branch>` before Claude reads the
   diff, so Claude checks only the flagged hunks of a long diff.
5. **Research over docs.** The Planned list itself was built by a worker
   reading docs/ (one run hit its turn cap: split by file set).
6. **Test-failure triage.** When the full suite fails, a worker reads the
   failing case's log and reports cause and fix; Claude decides.

Track each one's effect the same way as everything else: the run log, and the
tokens Claude did not spend.

## 3. Repo reconnaissance: use graphify, don't build a map

The reconnaissance idea in automation.md §3.1 splits in two:

- **Structure** (layout, languages, what defines and calls what): graphify
  already builds this from the code alone, with no model and no tokens, and
  `graphify --watch` keeps it current the same way. `graphify query "<question>"
  --budget 1500` answers "where is X / what calls Y" inside a token cap, which is
  the expensive part of writing a brief's `Where to look:`. Only its docs and
  papers pass costs tokens (Gemini with an API key, else the host agent), so run
  it on code.
- **What changes by the minute** (git state, open runs, verdicts, briefs not yet
  run): `handoff digest`, shown at session start per repo.

So handoff builds no map of its own. Left to do: when `graphify-out/graph.json`
exists, the brief skill says to query it before reading files, and the digest
says the graph is there and how fresh it is. Check first whether graphify keeps
line numbers per node: a brief needs them.
